import 'package:flutter/material.dart';

import '../../services/api_service.dart';

// Tickets past their SLA or close to it, and escalations (SRV-50, SRV-51).
// Tapping a ticket closes the screen and returns its database ID.
class SlaScreen extends StatefulWidget {
  const SlaScreen({super.key});

  @override
  State<SlaScreen> createState() => _SlaScreenState();
}

class _SlaScreenState extends State<SlaScreen> {
  static const Color navy = Color(0xFF172B4D);

  Map<String, dynamic> _data = {};
  bool _loading = true;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _message(String text, {Color color = Colors.orange}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: color, behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final response = await ApiService.get('sla/summary');
      final data = response['data'];
      if (!mounted) return;
      setState(() => _data = data is Map ? Map<String, dynamic>.from(data) : {});
    } catch (e) {
      _message(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _runCheck() async {
    setState(() => _checking = true);
    try {
      final response = await ApiService.post('sla/check');
      final data = response['data'];
      _message(
        'Checked ${data?['checked'] ?? 0} tickets, escalated ${data?['escalated'] ?? 0}.',
        color: const Color(0xFF20A46B),
      );
      await _load();
    } catch (e) {
      _message(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Widget _count(String label, Object? value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Text('${value ?? 0}', style: TextStyle(color: color, fontSize: 24, fontWeight: FontWeight.w800)),
            Text(label, style: TextStyle(color: color)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tickets = (_data['tickets'] as List?)?.whereType<Map>().toList() ?? const [];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: navy,
        foregroundColor: Colors.white,
        title: const Text('SLA & Escalations'),
        actions: [
          IconButton(
            tooltip: 'Run SLA check now',
            onPressed: _checking ? null : _runCheck,
            icon: const Icon(Icons.update_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Row(
              children: [
                _count('Breached', _data['breached'], Colors.redAccent),
                const SizedBox(width: 10),
                _count('Due in 4 h', _data['at_risk'], Colors.orange),
              ],
            ),
            const SizedBox(height: 14),
            if (_loading) const LinearProgressIndicator(),
            if (!_loading && tickets.isEmpty)
              const Padding(
                padding: EdgeInsets.all(30),
                child: Center(child: Text('All tickets are within SLA.')),
              ),
            ...tickets.map((t) {
              final breached = t['state'] == 'breached';
              final level = (t['escalation_level'] as num?)?.toInt() ?? 0;
              return Card(
                child: ListTile(
                  onTap: () => Navigator.of(context).pop((t['id'] as num?)?.toInt()),
                  leading: Icon(
                    breached ? Icons.error_outline_rounded : Icons.schedule_rounded,
                    color: breached ? Colors.redAccent : Colors.orange,
                  ),
                  title: Text('${t['ticket_code']} · ${t['issue']}'),
                  subtitle: Text(
                    '${t['customer_name']} · ${t['priority']} · ${t['status']}\n'
                        'SLA due ${t['sla_due_at']} UTC${level > 0 ? ' · Escalation L$level' : ''}',
                  ),
                  isThreeLine: true,
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
