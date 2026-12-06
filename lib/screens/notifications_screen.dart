import 'package:flutter/material.dart';

import '../services/api_service.dart';

// In-app notifications for engineers and admins (SRV-56).
// Tapping a notification marks it as read. If it belongs to a ticket,
// the screen closes and returns the ticket database ID, so the home page
// can open that ticket.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  static const Color navy = Color(0xFF172B4D);
  static const Color teal = Color(0xFF16B8A6);
  static const Color background = Color(0xFFF4F7FB);
  static const Color muted = Color(0xFF8491A5);

  List<Map<String, dynamic>> _items = [];
  int _unread = 0;
  bool _loading = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });

    try {
      final response = await ApiService.get('notifications&limit=100');
      final data = response['data'];
      final list = data is Map ? data['notifications'] : null;

      if (!mounted) return;

      setState(() {
        _items = list is List
            ? list.whereType<Map>().map((item) {
          return Map<String, dynamic>.from(item);
        }).toList()
            : [];
        _unread = int.tryParse('${data is Map ? data['unread_count'] : 0}') ?? 0;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _markAllRead() async {
    try {
      await ApiService.post('notifications/read-all');
      if (!mounted) return;

      setState(() {
        for (final item in _items) {
          item['is_read'] = true;
        }
        _unread = 0;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to update notifications: $e')),
      );
    }
  }

  Future<void> _open(Map<String, dynamic> item) async {
    final id = item['id'];

    if (item['is_read'] != true && id != null) {
      try {
        await ApiService.patch('notifications/$id/read');
        if (!mounted) return;

        setState(() {
          item['is_read'] = true;
          if (_unread > 0) _unread--;
        });
      } catch (e) {
        debugPrint('MARK NOTIFICATION READ ERROR: $e');
      }
    }

    final ticketId = int.tryParse('${item['ticket_id'] ?? ''}');

    if (ticketId != null && mounted) {
      Navigator.of(context).pop(ticketId);
    }
  }

  String _timeAgo(String value) {
    final time = DateTime.tryParse('${value.replaceFirst(' ', 'T')}Z');
    if (time == null) return value;

    final diff = DateTime.now().toUtc().difference(time);

    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} h ago';
    if (diff.inDays < 7) return '${diff.inDays} d ago';

    final local = time.toLocal();
    return '${local.day.toString().padLeft(2, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-${local.year}';
  }

  IconData _icon(String title) {
    final text = title.toLowerCase();
    if (text.contains('assigned')) return Icons.assignment_ind_outlined;
    if (text.contains('schedul')) return Icons.event_outlined;
    if (text.contains('paused')) return Icons.pause_circle_outline;
    if (text.contains('reject')) return Icons.thumb_down_alt_outlined;
    if (text.contains('otp')) return Icons.verified_user_outlined;
    return Icons.notifications_none_rounded;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: navy,
        foregroundColor: Colors.white,
        title: Text(_unread > 0 ? 'Notifications ($_unread)' : 'Notifications'),
        actions: [
          if (_unread > 0)
            TextButton(
              onPressed: _markAllRead,
              child: const Text(
                'Mark all read',
                style: TextStyle(color: Colors.white),
              ),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error.isNotEmpty && _items.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 120),
          const Icon(Icons.cloud_off_rounded, size: 48, color: muted),
          const SizedBox(height: 12),
          Center(child: Text(_error, textAlign: TextAlign.center)),
          const SizedBox(height: 12),
          Center(
            child: TextButton(onPressed: _load, child: const Text('Try again')),
          ),
        ],
      );
    }

    if (_items.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 120),
          Icon(Icons.notifications_off_outlined, size: 48, color: muted),
          SizedBox(height: 12),
          Center(
            child: Text(
              'No notifications yet',
              style: TextStyle(color: muted, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      itemCount: _items.length,
      separatorBuilder: (context, index) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = _items[index];
        final unread = item['is_read'] != true;
        final title = '${item['title'] ?? ''}';

        return Material(
          color: unread ? Colors.white : const Color(0xFFF9FBFD),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _open(item),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: unread
                      ? teal.withValues(alpha: 0.45)
                      : const Color(0xFFE7ECF3),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: teal.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(_icon(title), color: teal, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: navy,
                            fontWeight:
                            unread ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${item['body'] ?? ''}',
                          style: const TextStyle(
                            color: Color(0xFF26354D),
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _timeAgo('${item['created_at'] ?? ''}'),
                          style: const TextStyle(color: muted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  if (unread)
                    Container(
                      width: 9,
                      height: 9,
                      margin: const EdgeInsets.only(top: 4, left: 6),
                      decoration: const BoxDecoration(
                        color: teal,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
