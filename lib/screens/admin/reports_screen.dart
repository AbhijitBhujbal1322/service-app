import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/api_service.dart';

// Service reports (SRV-55) and monthly incentives of engineers (SRV-54).
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  static const Color navy = Color(0xFF172B4D);
  static const Color teal = Color(0xFF16B8A6);

  late DateTimeRange _range;
  Map<String, dynamic> _summary = {};
  List<Map<String, dynamic>> _incentives = [];
  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _range = DateTimeRange(start: DateTime(now.year, now.month, 1), end: now);
    _load();
  }

  String _d(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String get _query => 'from=${_d(_range.start)}&to=${_d(_range.end)}';

  void _message(String text, {Color color = Colors.orange}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: color, behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final summary = await ApiService.get('reports/summary&$_query');
      final month = '${_range.end.year}-${_range.end.month.toString().padLeft(2, '0')}';
      final incentives = await ApiService.get('incentives&month=$month');
      if (!mounted) return;
      setState(() {
        final data = summary['data'];
        _summary = data is Map ? Map<String, dynamic>.from(data) : {};
        final list = incentives['data']?['engineers'];
        _incentives = list is List
            ? list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : [];
      });
    } catch (e) {
      _message(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
      initialDateRange: _range,
    );
    if (picked == null || !mounted) return;
    setState(() => _range = picked);
    await _load();
  }

  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      final response = await ApiService.post('reports/export&$_query');
      final url = '${response['data']?['url'] ?? ''}';
      if (url.isEmpty) throw Exception('Export link not received.');
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      _message(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _tile(String label, Object? value, IconData icon, {String suffix = ''}) {
    return Container(
      width: 160,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE7ECF3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: teal, size: 20),
          const SizedBox(height: 6),
          Text(
            value == null ? '-' : '$value$suffix',
            style: const TextStyle(color: navy, fontSize: 20, fontWeight: FontWeight.w800),
          ),
          Text(label, style: const TextStyle(color: Color(0xFF8491A5), fontSize: 12)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    final techs = (s['technicians'] as List?)?.whereType<Map>().toList() ?? const [];

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: AppBar(
        backgroundColor: navy,
        foregroundColor: Colors.white,
        title: const Text('Reports'),
        actions: [
          IconButton(
            tooltip: 'Export tickets (CSV / Excel)',
            onPressed: _exporting ? null : _export,
            icon: const Icon(Icons.download_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            OutlinedButton.icon(
              onPressed: _pickRange,
              icon: const Icon(Icons.date_range_rounded),
              label: Text('${_d(_range.start)}  to  ${_d(_range.end)}'),
            ),
            if (_loading) const LinearProgressIndicator(),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _tile('Tickets created', s['created'], Icons.add_task_rounded),
                _tile('Installations', s['installations_created'], Icons.inventory_2_outlined),
                _tile('Resolved', s['resolved'], Icons.task_alt_rounded),
                _tile('Avg hours to resolve', s['avg_resolution_hours'], Icons.timer_outlined),
                _tile('Within SLA', s['sla_compliance_percent'], Icons.verified_outlined, suffix: '%'),
                _tile('First-time fix', s['first_time_fix_percent'], Icons.bolt_rounded, suffix: '%'),
                _tile('OTP confirmed', s['otp_verified_percent'], Icons.password_rounded, suffix: '%'),
                _tile('Avg rating', s['avg_rating'], Icons.star_outline_rounded),
                _tile('Spares used (Rs)', s['spares_value'], Icons.handyman_outlined),
                _tile('Paid estimates (Rs)', s['estimate_revenue'], Icons.currency_rupee_rounded),
              ],
            ),
            const SizedBox(height: 18),
            const Text('Engineers', style: TextStyle(color: navy, fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 36,
                columns: const [
                  DataColumn(label: Text('Engineer')),
                  DataColumn(label: Text('Jobs'), numeric: true),
                  DataColumn(label: Text('Rating'), numeric: true),
                  DataColumn(label: Text('In SLA'), numeric: true),
                  DataColumn(label: Text('Reopened'), numeric: true),
                  DataColumn(label: Text('Km'), numeric: true),
                ],
                rows: techs
                    .map((t) => DataRow(cells: [
                  DataCell(Text('${t['name']}')),
                  DataCell(Text('${t['jobs']}')),
                  DataCell(Text('${t['avg_rating'] ?? '-'}')),
                  DataCell(Text('${t['within_sla']}')),
                  DataCell(Text('${t['reopened']}')),
                  DataCell(Text('${t['km']}')),
                ]))
                    .toList(),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Incentives ${_range.end.year}-${_range.end.month.toString().padLeft(2, '0')}',
              style: const TextStyle(color: navy, fontWeight: FontWeight.w800, fontSize: 16),
            ),
            ..._incentives.map((e) => ListTile(
              dense: true,
              title: Text('${e['name']}'),
              subtitle: Text('${e['jobs']} jobs · ${e['five_star']} five-star · '
                  '${e['within_sla']} in SLA · ${e['reopened']} reopened'),
              trailing: Text(
                'Rs ${e['incentive']}',
                style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF20A46B)),
              ),
            )),
          ],
        ),
      ),
    );
  }
}
