import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api_service.dart';

// Travel allowance + expense claims (SRV-52, SRV-53) and incentive (SRV-54).
// Engineer: own claims, add claim with receipt photo, monthly incentive.
// Manager (isAdmin): approve / reject / mark paid.
class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key, required this.isAdmin});

  final bool isAdmin;

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  static const Color navy = Color(0xFF172B4D);
  static const Color teal = Color(0xFF16B8A6);
  static const Color muted = Color(0xFF8491A5);

  List<Map<String, dynamic>> _claims = [];
  Map<String, dynamic> _totals = {};
  List<String> _types = const ['Travel', 'Food', 'Parking', 'Spare purchase', 'Other'];
  String _status = '';
  String _month = '';
  Map<String, dynamic> _incentive = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    _status = widget.isAdmin ? 'Pending' : '';
    _load();
  }

  void _message(String text, {Color color = Colors.orange}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: color, behavior: SnackBarBehavior.floating),
    );
  }

  String _err(Object e) => e.toString().replaceFirst('Exception: ', '');

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final query = [
        if (_status.isNotEmpty) 'status=$_status',
        if (!widget.isAdmin) 'month=$_month',
      ].join('&');
      final response = await ApiService.get('expenses${query.isEmpty ? '' : '&$query'}');
      final incentive = widget.isAdmin ? null : await ApiService.get('incentives&month=$_month');
      final data = response['data'];
      if (!mounted) return;

      setState(() {
        final list = data is Map ? data['expenses'] : null;
        _claims = list is List
            ? list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : [];
        _totals = data is Map && data['totals'] is Map ? Map<String, dynamic>.from(data['totals']) : {};
        if (data is Map && data['types'] is List) {
          _types = List<String>.from((data['types'] as List).map((e) => '$e'));
        }
        final engineers = incentive?['data']?['engineers'];
        _incentive = engineers is List && engineers.isNotEmpty && engineers.first is Map
            ? Map<String, dynamic>.from(engineers.first)
            : {};
      });
    } catch (e) {
      _message(_err(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addClaim() async {
    final amount = TextEditingController();
    final description = TextEditingController();
    var type = 'Food';
    XFile? receipt;

    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('New expense claim'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Type'),
                  items: _types
                      .where((t) => t != 'Travel')
                      .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                      .toList(),
                  onChanged: (value) => setDialogState(() => type = value ?? type),
                ),
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Amount (Rs)'),
                ),
                TextField(
                  controller: description,
                  maxLength: 500,
                  decoration: const InputDecoration(labelText: 'What for? (ticket code if any)'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await ImagePicker().pickImage(
                      source: ImageSource.camera,
                      imageQuality: 70,
                    );
                    if (picked != null) setDialogState(() => receipt = picked);
                  },
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: Text(receipt == null ? 'Photo of bill (optional)' : 'Bill photo added'),
                ),
                const Text(
                  'Travel allowance is added automatically from your journey km.',
                  style: TextStyle(color: muted, fontSize: 11),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Submit')),
          ],
        ),
      ),
    );

    final body = {
      'claim_type': type,
      'amount': double.tryParse(amount.text.trim()) ?? 0,
      'description': description.text.trim(),
    };
    amount.dispose();
    description.dispose();

    if (save != true || !mounted) return;

    try {
      final response = await ApiService.post('expenses', body: body);
      final id = response['data']?['expense']?['id'];
      final file = receipt;

      if (id != null && file != null) {
        await ApiService.uploadFile('expenses/$id/receipt', filePath: file.path, fieldName: 'receipt');
      }

      _message('Claim submitted.', color: const Color(0xFF20A46B));
      await _load();
    } catch (e) {
      _message(_err(e));
    }
  }

  Future<void> _decide(Map<String, dynamic> claim, String action) async {
    try {
      await ApiService.post('expenses/${claim['id']}/$action');
      _message('Done.', color: const Color(0xFF20A46B));
      await _load();
    } catch (e) {
      _message(_err(e));
    }
  }

  Color _statusColor(String status) => switch (status) {
    'Pending' => Colors.orange,
    'Approved' => teal,
    'Paid' => const Color(0xFF20A46B),
    'Rejected' => Colors.redAccent,
    _ => muted,
  };

  @override
  Widget build(BuildContext context) {
    final statuses = ['', 'Pending', 'Approved', 'Paid', 'Rejected'];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: navy,
        foregroundColor: Colors.white,
        title: Text(widget.isAdmin ? 'Expense Approvals' : 'My Expenses & Incentive'),
      ),
      floatingActionButton: widget.isAdmin
          ? null
          : FloatingActionButton.extended(
        backgroundColor: teal,
        foregroundColor: Colors.white,
        onPressed: _addClaim,
        icon: const Icon(Icons.add),
        label: const Text('Add Claim'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
          children: [
            if (!widget.isAdmin && _incentive.isNotEmpty)
              Card(
                color: const Color(0xFFEAF8F0),
                child: ListTile(
                  leading: const Icon(Icons.emoji_events_outlined, color: Color(0xFF20A46B)),
                  title: Text('Incentive $_month: Rs ${_incentive['incentive']}'),
                  subtitle: Text(
                    '${_incentive['jobs']} jobs · ${_incentive['five_star']} five-star · '
                        '${_incentive['within_sla']} within SLA · ${_incentive['reopened']} reopened',
                  ),
                ),
              ),
            if (_totals.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _totals.entries
                    .map((e) => Chip(
                  label: Text('${e.key}: Rs ${e.value}'),
                  backgroundColor: _statusColor(e.key).withValues(alpha: 0.12),
                ))
                    .toList(),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: statuses
                  .map((s) => ChoiceChip(
                label: Text(s.isEmpty ? 'All' : s),
                selected: _status == s,
                onSelected: (_) {
                  setState(() => _status = s);
                  _load();
                },
              ))
                  .toList(),
            ),
            if (_loading) const LinearProgressIndicator(),
            if (!_loading && _claims.isEmpty)
              const Padding(
                padding: EdgeInsets.all(30),
                child: Center(child: Text('No claims.')),
              ),
            ..._claims.map((c) {
              final status = '${c['status']}';
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${c['claim_type']} · Rs ${c['amount']}',
                              style: const TextStyle(color: navy, fontWeight: FontWeight.w800),
                            ),
                          ),
                          Text(status, style: TextStyle(color: _statusColor(status), fontWeight: FontWeight.w800)),
                        ],
                      ),
                      if (widget.isAdmin) Text('${c['user_name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text('${c['description']}', style: const TextStyle(fontSize: 12)),
                      Text(
                        '${c['created_at']}${c['ticket_code'] != null ? ' · ${c['ticket_code']}' : ''}${c['is_auto'] == true ? ' · auto' : ''}',
                        style: const TextStyle(color: muted, fontSize: 11),
                      ),
                      if ('${c['decision_note'] ?? ''}'.isNotEmpty)
                        Text('Note: ${c['decision_note']}', style: const TextStyle(fontSize: 12)),
                      Wrap(
                        spacing: 8,
                        children: [
                          if ('${c['receipt_url'] ?? ''}'.isNotEmpty)
                            TextButton.icon(
                              onPressed: () => launchUrl(
                                Uri.parse('${c['receipt_url']}'),
                                mode: LaunchMode.externalApplication,
                              ),
                              icon: const Icon(Icons.receipt_outlined, size: 16),
                              label: const Text('Receipt'),
                            ),
                          if (widget.isAdmin && status == 'Pending') ...[
                            TextButton(onPressed: () => _decide(c, 'approve'), child: const Text('Approve')),
                            TextButton(
                              onPressed: () => _decide(c, 'reject'),
                              child: const Text('Reject', style: TextStyle(color: Colors.redAccent)),
                            ),
                          ],
                          if (widget.isAdmin && status == 'Approved')
                            TextButton(onPressed: () => _decide(c, 'pay'), child: const Text('Mark Paid')),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
