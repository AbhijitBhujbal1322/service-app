import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api_service.dart';

// Offline support (SRV-57).
// 1. The last job list is saved on the phone, so it can be shown without internet.
// 2. Changes made without internet wait in a queue and are sent in the same
//    order when the internet is back: work notes / diagnosis, photos, and GPS
//    points of the journey (with the time they were recorded).
class OfflineStore {
  static const String _ticketsKey = 'offline_tickets_json';
  static const String _ticketsTimeKey = 'offline_tickets_time';
  static const String _queueKey = 'offline_queue_json';

  // Most GPS points kept on the phone (oldest are dropped first).
  static const int _maxLocationPoints = 500;

  static bool _flushing = false;

  // True when the error means "no internet / server not reachable".
  static bool isNetworkError(Object error) {
    return error is SocketException ||
        error is http.ClientException ||
        error is TimeoutException ||
        error is HandshakeException;
  }

  // ---------------- Job list cache ----------------

  static Future<void> saveTickets(List<dynamic> rawTickets) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_ticketsKey, jsonEncode(rawTickets));
    await prefs.setString(_ticketsTimeKey, DateTime.now().toIso8601String());
  }

  static Future<List<Map<String, dynamic>>> loadTickets() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_ticketsKey);
    if (raw == null) return [];

    try {
      final list = jsonDecode(raw);
      return list is List
          ? list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : [];
    } catch (_) {
      return [];
    }
  }

  static Future<String> savedAt() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getString(_ticketsTimeKey);
    final time = value == null ? null : DateTime.tryParse(value);
    if (time == null) return '';
    return '${time.day.toString().padLeft(2, '0')}-${time.month.toString().padLeft(2, '0')} '
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  // ---------------- Queue ----------------

  static Future<List<Map<String, dynamic>>> _readQueue() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_queueKey);
    if (raw == null) return [];

    try {
      final list = jsonDecode(raw);
      return list is List
          ? list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : [];
    } catch (_) {
      return [];
    }
  }

  static Future<void> _writeQueue(List<Map<String, dynamic>> queue) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_queueKey, jsonEncode(queue));
  }

  static Future<int> pendingCount() async => (await _readQueue()).length;

  // GPS point recorded without internet. Sent later with its own time and the
  // ticket status at that moment, so the travelled km stays correct.
  static Future<void> enqueueLocation(Map<String, dynamic> body, String ticketStatus) async {
    final queue = await _readQueue();

    queue.add({
      'method': 'POST',
      'route': 'technician-location/update',
      'silent': true,
      'body': {
        ...body,
        'recorded_at': DateTime.now().toUtc().toIso8601String(),
        'ticket_status': ticketStatus,
      },
    });

    // Keep the queue small: drop the oldest GPS points first.
    var points = queue.where((item) => item['route'] == 'technician-location/update').length;
    while (points > _maxLocationPoints) {
      queue.removeAt(queue.indexWhere((item) => item['route'] == 'technician-location/update'));
      points--;
    }

    await _writeQueue(queue);
  }

  // Photo taken without internet: uploaded later.
  static Future<void> enqueueUpload(String route, String filePath, Map<String, String> fields) async {
    final queue = await _readQueue();

    if (queue.any((item) => item['method'] == 'UPLOAD' && item['file'] == filePath)) {
      return;
    }

    queue.add({
      'method': 'UPLOAD',
      'route': route,
      'file': filePath,
      'fields': fields,
      'queued_at': DateTime.now().toIso8601String(),
    });

    await _writeQueue(queue);
  }

  // True when this photo is already waiting in the queue (do not upload it twice).
  static Future<bool> isQueuedFile(String filePath) async {
    final queue = await _readQueue();
    return queue.any((item) => item['method'] == 'UPLOAD' && item['file'] == filePath);
  }

  // Adds a PATCH / POST to send later. A newer PATCH of the same route
  // replaces the older one (only the latest notes matter).
  static Future<void> enqueue(
      String method,
      String route,
      Map<String, dynamic> body,
      ) async {
    final queue = await _readQueue();

    if (method == 'PATCH') {
      queue.removeWhere((item) => item['method'] == 'PATCH' && item['route'] == route);
    }

    queue.add({
      'method': method,
      'route': route,
      'body': body,
      'queued_at': DateTime.now().toIso8601String(),
    });

    await _writeQueue(queue);
  }

  // Sends waiting changes. Stops at the first network error (still offline).
  // A change the server refuses (e.g. ticket already closed) is dropped and
  // its message is returned, so the user can be told.
  static Future<List<String>> flush() async {
    if (_flushing) return [];
    _flushing = true;
    final refused = <String>[];

    try {
      final queue = await _readQueue();

      while (queue.isNotEmpty) {
        final item = queue.first;
        final route = '${item['route']}';
        final body = Map<String, dynamic>.from(item['body'] as Map? ?? {});

        try {
          if (item['method'] == 'PATCH') {
            await ApiService.patch(route, body: body);
          } else if (item['method'] == 'UPLOAD') {
            final path = '${item['file']}';

            if (await File(path).exists()) {
              await ApiService.uploadPhoto(
                route,
                filePath: path,
                fields: Map<String, String>.from(item['fields'] as Map? ?? {}),
              );
            } else {
              refused.add('A photo saved offline was deleted from the phone.');
            }
          } else {
            await ApiService.post(route, body: body);
          }
        } catch (e) {
          if (isNetworkError(e)) break;
          if (item['silent'] != true) {
            refused.add(e.toString().replaceFirst('Exception: ', ''));
          }
        }

        queue.removeAt(0);
        await _writeQueue(queue);
      }
    } catch (e) {
      debugPrint('OFFLINE FLUSH ERROR: $e');
    } finally {
      _flushing = false;
    }

    return refused;
  }
}
