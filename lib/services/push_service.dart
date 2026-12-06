import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';
import 'api_service.dart';

// Push notifications with Firebase Cloud Messaging (SRV-56).
// - start(): after login. Asks permission, sends this phone's token to the
//   backend (devices route) and listens for messages.
// - stop(): at logout. Removes this phone from the backend so the next user
//   does not get the previous user's notifications.
// firebase_options.dart is made by the command `flutterfire configure`.
class PushService {
  static bool _started = false;
  static String _token = '';

  static Future<void> start({
    // App is open: show the message inside the app.
    required void Function(String title, String body) onMessage,
    // User tapped a push: ticket ID (or null) to open.
    required void Function(int? ticketId) onOpen,
  }) async {
    if (_started) return;
    _started = true;

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }

      final messaging = FirebaseMessaging.instance;

      await messaging.requestPermission(alert: true, badge: true, sound: true);

      await _register(await messaging.getToken());
      messaging.onTokenRefresh.listen(_register);

      FirebaseMessaging.onMessage.listen((message) {
        onMessage(
          message.notification?.title ?? 'Notification',
          message.notification?.body ?? '',
        );
      });

      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        onOpen(int.tryParse('${message.data['ticket_id'] ?? ''}'));
      });

      // App was closed and opened by tapping a push.
      final initial = await messaging.getInitialMessage();
      if (initial != null) {
        onOpen(int.tryParse('${initial.data['ticket_id'] ?? ''}'));
      }
    } catch (e) {
      // Push is optional: the in-app notification list still works.
      debugPrint('PUSH START ERROR: $e');
      _started = false;
    }
  }

  static Future<void> _register(String? token) async {
    if (token == null || token.isEmpty) return;
    _token = token;

    try {
      await ApiService.post(
        'devices',
        body: {'token': token, 'platform': Platform.isIOS ? 'ios' : 'android'},
      );
    } catch (e) {
      debugPrint('PUSH REGISTER ERROR: $e');
    }
  }

  static Future<void> stop() async {
    final token = _token;
    _token = '';
    _started = false;

    if (token.isEmpty) return;

    try {
      await ApiService.post('devices/remove', body: {'token': token});
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('PUSH STOP ERROR: $e');
    }
  }
}
