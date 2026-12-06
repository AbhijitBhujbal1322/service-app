import 'package:flutter/material.dart';

import '../services/api_service.dart';

// Spares (SRV-38/39/40), paid estimate (SRV-41) and product replacement (SRV-42)
// shown on the ticket details screen. Each section loads its own data.

const Color _navy = Color(0xFF172B4D);
const Color _teal = Color(0xFF16B8A6);
const Color _muted = Color(0xFF8491A5);
const Color _border = Color(0xFFE7ECF3);
const Color _green = Color(0xFF20A46B);

String _err(Object e) => e.toString().replaceFirst('Exception: ', '');

void _snack(BuildContext context, String message, {Color color = Colors.orange}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: color,
      behavior: SnackBarBehavior.floating,
    ),
  );
}

Widget _card({required Widget child}) {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: _border),
    ),
    child: child,
  );
}

Widget _statusChip(String status) {
  final color = switch (status) {
    'Requested' || 'Pending' => Colors.orange,
    'Approved' => _teal,
    'Consumed' || 'Completed' => _green,
    'Rejected' => Colors.redAccent,
    _ => _muted,
  };

  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      status,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
    ),
  );
}

Widget _smallButton(String label, IconData icon, VoidCallback? onPressed, {Color color = _teal}) {
  return OutlinedButton.icon(
    onPressed: onPressed,
    icon: Icon(icon, size: 16),
    label: Text(label),
    style: OutlinedButton.styleFrom(
      foregroundColor: color,
      side: BorderSide(color: color.withValues(alpha: 0.5)),
      visualDensity: VisualDensity.compact,
    ),
  );
}

/// Asks for one line of text. Returns null when cancelled.
Future<String?> _askText(
    BuildContext context, {
      required String title,
      required String label,
      String hint = '',
      int minLength = 0,
      TextInputType keyboard = TextInputType.text,
      String initial = '',
      String confirm = 'OK',
    }) async {
  final controller = TextEditingController(text: initial);

  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: keyboard,
        maxLines: keyboard == TextInputType.number ? 1 : 3,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            final text = controller.text.trim();
            if (text.length < minLength) return;
            Navigator.of(dialogContext).pop(text);
          },
          child: Text(confirm),
        ),
      ],
    ),
  );

  controller.dispose();
  return result;
}

// ============================================================
// SPARES
// ============================================================

class SparesSection extends StatefulWidget {
  const SparesSection({
    super.key,
    required this.ticketId,
    required this.isAdmin,
    required this.editable,
  });

  final int ticketId;
  final bool isAdmin;

  // Engineer at the site can request / use spares.
  final bool editable;

  @override
  State<SparesSection> createState() => _SparesSectionState();
}

class _SparesSectionState extends State<SparesSection> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _apply(dynamic list) {
    _rows = list is List
        ? list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : [];
  }

  Future<void> _load() async {
    try {
      final response = await ApiService.get('tickets/${widget.ticketId}/spares');
      if (!mounted) return;
      setState(() => _apply(response['data']?['spares']));
    } catch (e) {
      debugPrint('SPARES LOAD ERROR: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _post(String route, Map<String, dynamic> body, String done) async {
    setState(() => _busy = true);

    try {
      final response = await ApiService.post(route, body: body);
      if (!mounted) return;
      setState(() => _apply(response['data']?['spares']));
      _snack(context, done, color: _green);
    } catch (e) {
      if (mounted) _snack(context, _err(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _request() async {
    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _SparePickerDialog(),
    );

    if (picked == null || !mounted) return;

    await _post(
      'tickets/${widget.ticketId}/spares',
      picked,
      'Spare requested. The admin will approve it.',
    );
  }

  Future<void> _approve(Map<String, dynamic> row) async {
    final qty = await _askText(
      context,
      title: 'Approve ${row['part_name']}',
      label: 'Quantity to give',
      keyboard: TextInputType.number,
      initial: '${row['quantity']}',
      minLength: 1,
      confirm: 'Approve',
    );

    if (qty == null || !mounted) return;

    await _post(
      'tickets/${widget.ticketId}/spares/${row['id']}/approve',
      {'approved_qty': int.tryParse(qty) ?? 0},
      'Spare approved and taken from stock.',
    );
  }

  Future<void> _reject(Map<String, dynamic> row) async {
    final note = await _askText(
      context,
      title: 'Reject ${row['part_name']}',
      label: 'Reason (optional)',
      confirm: 'Reject',
    );

    if (note == null || !mounted) return;

    await _post(
      'tickets/${widget.ticketId}/spares/${row['id']}/reject',
      {'note': note},
      'Spare request rejected.',
    );
  }

  Future<void> _consume(Map<String, dynamic> row) async {
    final qty = await _askText(
      context,
      title: 'Used ${row['part_name']}',
      label: 'How many did you use? (0 = return all)',
      keyboard: TextInputType.number,
      initial: '${row['approved_qty']}',
      minLength: 1,
      confirm: 'Save',
    );

    if (qty == null || !mounted) return;

    await _post(
      'tickets/${widget.ticketId}/spares/${row['id']}/consume',
      {'consumed_qty': int.tryParse(qty) ?? -1},
      'Saved. Unused quantity goes back to stock.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loading)
            const LinearProgressIndicator()
          else if (_rows.isEmpty)
            const Text('No spares requested.', style: TextStyle(color: _muted)),
          ..._rows.map(_buildRow),
          if (widget.editable) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: _smallButton(
                'Request Spare',
                Icons.add_shopping_cart_rounded,
                _busy ? null : _request,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRow(Map<String, dynamic> row) {
    final status = '${row['status']}';
    final qtyText = switch (status) {
      'Approved' => '${row['approved_qty']} approved',
      'Consumed' => '${row['consumed_qty']} used',
      _ => '${row['quantity']} requested',
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F7FB),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${row['part_name']}',
                  style: const TextStyle(color: _navy, fontWeight: FontWeight.w700),
                ),
              ),
              _statusChip(status),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${row['part_code']} · $qtyText · Rs ${row['unit_price']} each',
            style: const TextStyle(color: _muted, fontSize: 12),
          ),
          if ('${row['request_note'] ?? ''}'.isNotEmpty)
            Text('Note: ${row['request_note']}', style: const TextStyle(fontSize: 12)),
          if ('${row['decision_note'] ?? ''}'.isNotEmpty)
            Text('Admin: ${row['decision_note']}', style: const TextStyle(fontSize: 12)),
          Wrap(
            spacing: 8,
            children: [
              if (widget.isAdmin && status == 'Requested') ...[
                _smallButton('Approve', Icons.check_rounded, _busy ? null : () => _approve(row)),
                _smallButton('Reject', Icons.close_rounded, _busy ? null : () => _reject(row), color: Colors.redAccent),
              ],
              if (widget.editable && status == 'Requested')
                _smallButton(
                  'Cancel',
                  Icons.close_rounded,
                  _busy
                      ? null
                      : () => _post(
                    'tickets/${widget.ticketId}/spares/${row['id']}/cancel',
                    {},
                    'Spare request cancelled.',
                  ),
                  color: Colors.redAccent,
                ),
              if (widget.editable && status == 'Approved')
                _smallButton('Mark Used', Icons.build_circle_outlined, _busy ? null : () => _consume(row)),
            ],
          ),
        ],
      ),
    );
  }
}

// Search the spare catalogue and choose quantity.
// Returns {'spare_id': .., 'quantity': .., 'note': ..} or null.
class _SparePickerDialog extends StatefulWidget {
  const _SparePickerDialog();

  @override
  State<_SparePickerDialog> createState() => _SparePickerDialogState();
}

class _SparePickerDialogState extends State<_SparePickerDialog> {
  final TextEditingController _search = TextEditingController();
  final TextEditingController _qty = TextEditingController(text: '1');
  final TextEditingController _note = TextEditingController();

  List<Map<String, dynamic>> _parts = [];
  Map<String, dynamic>? _selected;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _find();
  }

  @override
  void dispose() {
    _search.dispose();
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _find() async {
    setState(() => _loading = true);

    try {
      final text = Uri.encodeQueryComponent(_search.text.trim());
      final response = await ApiService.get('spares&search=$text');
      final list = response['data']?['spares'];

      if (!mounted) return;
      setState(() {
        _parts = list is List
            ? list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : [];
      });
    } catch (e) {
      if (mounted) _snack(context, _err(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;

    return AlertDialog(
      title: const Text('Request spare'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _find(),
                decoration: InputDecoration(
                  labelText: 'Search part',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    onPressed: _find,
                    icon: const Icon(Icons.search_rounded),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (_loading) const LinearProgressIndicator(),
              if (!_loading && _parts.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('No spare found. Ask the admin to add it.'),
                ),
              ..._parts.map((part) {
                final isSelected = selected?['id'] == part['id'];
                return ListTile(
                  dense: true,
                  selected: isSelected,
                  selectedTileColor: _teal.withValues(alpha: 0.1),
                  title: Text('${part['name']}'),
                  subtitle: Text('${part['part_code']} · Rs ${part['unit_price']} · Stock ${part['stock_qty']}'),
                  trailing: isSelected ? const Icon(Icons.check_circle, color: _teal) : null,
                  onTap: () => setState(() => _selected = part),
                );
              }),
              if (selected != null) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _qty,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Quantity',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _note,
                  maxLength: 500,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: selected == null
              ? null
              : () {
            final qty = int.tryParse(_qty.text.trim()) ?? 0;
            if (qty < 1) return;
            Navigator.of(context).pop(<String, dynamic>{
              'spare_id': selected['id'],
              'quantity': qty,
              if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
            });
          },
          child: const Text('Request'),
        ),
      ],
    );
  }
}

// ============================================================
// ESTIMATE
// ============================================================

class EstimateSection extends StatefulWidget {
  const EstimateSection({
    super.key,
    required this.ticketId,
    required this.isAdmin,
    required this.editable,
  });

  final int ticketId;
  final bool isAdmin;
  final bool editable;

  @override
  State<EstimateSection> createState() => _EstimateSectionState();
}

class _EstimateSectionState extends State<EstimateSection> {
  Map<String, dynamic>? _estimate;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final response = await ApiService.get('tickets/${widget.ticketId}/estimate');
      final estimate = response['data']?['estimate'];
      if (!mounted) return;
      setState(() => _estimate = estimate is Map ? Map<String, dynamic>.from(estimate) : null);
    } catch (e) {
      debugPrint('ESTIMATE LOAD ERROR: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _create() async {
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => const _EstimateDialog(),
    );

    if (body == null || !mounted) return;

    setState(() => _busy = true);

    try {
      final response = await ApiService.post('tickets/${widget.ticketId}/estimate', body: body);
      final estimate = response['data']?['estimate'];
      if (!mounted) return;
      setState(() => _estimate = estimate is Map ? Map<String, dynamic>.from(estimate) : null);
      _snack(context, 'Estimate sent to the customer for approval.', color: _green);
    } catch (e) {
      if (mounted) _snack(context, _err(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decide(String decision) async {
    final note = await _askText(
      context,
      title: decision == 'approve' ? 'Customer approved?' : 'Customer rejected?',
      label: 'Note (optional)',
      hint: 'e.g. Customer agreed on phone',
      confirm: decision == 'approve' ? 'Approved' : 'Rejected',
    );

    if (note == null || !mounted) return;

    setState(() => _busy = true);

    try {
      final response = await ApiService.post(
        'tickets/${widget.ticketId}/estimate/$decision',
        body: {'note': note},
      );
      final estimate = response['data']?['estimate'];
      if (!mounted) return;
      setState(() => _estimate = estimate is Map ? Map<String, dynamic>.from(estimate) : null);
    } catch (e) {
      if (mounted) _snack(context, _err(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final estimate = _estimate;
    final pending = estimate?['status'] == 'Pending';

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loading)
            const LinearProgressIndicator()
          else if (estimate == null)
            const Text(
              'No estimate. Create one when the customer has to pay (out of warranty).',
              style: TextStyle(color: _muted),
            )
          else ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Total Rs ${estimate['total']}',
                      style: const TextStyle(color: _navy, fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ),
                  _statusChip('${estimate['status']}'),
                ],
              ),
              const SizedBox(height: 6),
              for (final item in (estimate['items'] as List? ?? const []))
                if (item is Map)
                  Text(
                    '${item['description']}: ${item['quantity']} x Rs ${item['unit_price']} = Rs ${item['amount']}',
                    style: const TextStyle(fontSize: 12),
                  ),
              Text('Labour: Rs ${estimate['labour_charge']}', style: const TextStyle(fontSize: 12)),
              if ('${estimate['decided_via'] ?? ''}'.isNotEmpty)
                Text(
                  'Decision by ${estimate['decided_via']}',
                  style: const TextStyle(color: _muted, fontSize: 11),
                ),
              if (pending && (widget.editable || widget.isAdmin))
                Wrap(
                  spacing: 8,
                  children: [
                    _smallButton('Customer Approved', Icons.check_rounded, _busy ? null : () => _decide('approve')),
                    _smallButton('Customer Rejected', Icons.close_rounded, _busy ? null : () => _decide('reject'), color: Colors.redAccent),
                  ],
                ),
            ],
          if (widget.editable) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: _smallButton(
                estimate == null ? 'Create Estimate' : 'New Estimate',
                Icons.request_quote_outlined,
                _busy ? null : _create,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EstimateLine {
  final TextEditingController description = TextEditingController();
  final TextEditingController quantity = TextEditingController(text: '1');
  final TextEditingController price = TextEditingController();

  void dispose() {
    description.dispose();
    quantity.dispose();
    price.dispose();
  }
}

class _EstimateDialog extends StatefulWidget {
  const _EstimateDialog();

  @override
  State<_EstimateDialog> createState() => _EstimateDialogState();
}

class _EstimateDialogState extends State<_EstimateDialog> {
  final List<_EstimateLine> _lines = [_EstimateLine()];
  final TextEditingController _labour = TextEditingController(text: '0');
  final TextEditingController _note = TextEditingController();
  String _error = '';

  @override
  void dispose() {
    for (final line in _lines) {
      line.dispose();
    }
    _labour.dispose();
    _note.dispose();
    super.dispose();
  }

  double get _total {
    var total = double.tryParse(_labour.text.trim()) ?? 0;
    for (final line in _lines) {
      total += (int.tryParse(line.quantity.text.trim()) ?? 0) *
          (double.tryParse(line.price.text.trim()) ?? 0);
    }
    return total;
  }

  void _submit() {
    final items = <Map<String, dynamic>>[];

    for (final line in _lines) {
      final description = line.description.text.trim();
      if (description.isEmpty && line.price.text.trim().isEmpty) continue;

      final qty = int.tryParse(line.quantity.text.trim());
      final price = double.tryParse(line.price.text.trim());

      if (description.isEmpty || qty == null || qty < 1 || price == null || price < 0) {
        setState(() => _error = 'Fill description, quantity and price for each line.');
        return;
      }

      items.add({'description': description, 'quantity': qty, 'unit_price': price});
    }

    final labour = double.tryParse(_labour.text.trim()) ?? -1;

    if (labour < 0) {
      setState(() => _error = 'Enter a valid labour charge.');
      return;
    }

    if (_total <= 0) {
      setState(() => _error = 'The total must be more than zero.');
      return;
    }

    Navigator.of(context).pop(<String, dynamic>{
      'items': items,
      'labour_charge': labour,
      if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Paid service estimate'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < _lines.length; i++) ...[
                TextField(
                  controller: _lines[i].description,
                  decoration: InputDecoration(
                    labelText: 'Item ${i + 1}',
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _lines[i].quantity,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Qty',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _lines[i].price,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Price (Rs)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _lines.length >= 20
                      ? null
                      : () => setState(() => _lines.add(_EstimateLine())),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add item'),
                ),
              ),
              TextField(
                controller: _labour,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Labour charge (Rs)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _note,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'Note for the customer (optional)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'Total Rs ${_total.toStringAsFixed(2)}',
                  style: const TextStyle(color: _navy, fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
              if (_error.isNotEmpty)
                Text(_error, style: const TextStyle(color: Colors.red, fontSize: 12)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(onPressed: _submit, child: const Text('Send to Customer')),
      ],
    );
  }
}

// ============================================================
// REPLACEMENT
// ============================================================

class ReplacementSection extends StatefulWidget {
  const ReplacementSection({
    super.key,
    required this.ticketId,
    required this.isAdmin,
    required this.editable,
    this.onSerialChanged,
  });

  final int ticketId;
  final bool isAdmin;
  final bool editable;
  final ValueChanged<String>? onSerialChanged;

  @override
  State<ReplacementSection> createState() => _ReplacementSectionState();
}

class _ReplacementSectionState extends State<ReplacementSection> {
  Map<String, dynamic>? _replacement;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final response = await ApiService.get('tickets/${widget.ticketId}/replacement');
      final row = response['data']?['replacement'];
      if (!mounted) return;
      setState(() => _replacement = row is Map ? Map<String, dynamic>.from(row) : null);
    } catch (e) {
      debugPrint('REPLACEMENT LOAD ERROR: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _post(String action, Map<String, dynamic> body, String done) async {
    setState(() => _busy = true);

    try {
      final response = await ApiService.post(
        'tickets/${widget.ticketId}/replacement${action.isEmpty ? '' : '/$action'}',
        body: body,
      );
      final row = response['data']?['replacement'];
      if (!mounted) return;
      setState(() => _replacement = row is Map ? Map<String, dynamic>.from(row) : null);

      final newSerial = '${_replacement?['new_serial_number'] ?? ''}';
      if (action == 'complete' && newSerial.isNotEmpty) {
        widget.onSerialChanged?.call(newSerial);
      }

      _snack(context, done, color: _green);
    } catch (e) {
      if (mounted) _snack(context, _err(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _request() async {
    final reason = await _askText(
      context,
      title: 'Request product replacement',
      label: 'Reason',
      hint: 'e.g. PCB dead, cannot be repaired',
      minLength: 5,
      confirm: 'Request',
    );
    if (reason == null || !mounted) return;
    await _post('', {'reason': reason}, 'Replacement requested. The admin will approve it.');
  }

  Future<void> _decide(String decision) async {
    final note = await _askText(
      context,
      title: decision == 'approve' ? 'Approve replacement' : 'Reject replacement',
      label: 'Note (optional)',
      confirm: decision == 'approve' ? 'Approve' : 'Reject',
    );
    if (note == null || !mounted) return;
    await _post(decision, {'note': note}, decision == 'approve' ? 'Replacement approved.' : 'Replacement rejected.');
  }

  Future<void> _complete() async {
    final serial = await _askText(
      context,
      title: 'New product installed',
      label: 'New serial number',
      minLength: 4,
      confirm: 'Save',
    );
    if (serial == null || !mounted) return;
    await _post('complete', {'new_serial_number': serial.toUpperCase()}, 'Replacement completed. Warranty moved to the new product.');
  }

  @override
  Widget build(BuildContext context) {
    final row = _replacement;
    final status = '${row?['status'] ?? ''}';
    final open = status == 'Requested' || status == 'Approved';

    return _card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loading)
            const LinearProgressIndicator()
          else if (row == null)
            const Text('No replacement requested.', style: TextStyle(color: _muted))
          else ...[
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Product replacement',
                      style: TextStyle(color: _navy, fontWeight: FontWeight.w800),
                    ),
                  ),
                  _statusChip(status),
                ],
              ),
              const SizedBox(height: 4),
              Text('Reason: ${row['reason']}', style: const TextStyle(fontSize: 12)),
              if ('${row['old_serial_number'] ?? ''}'.isNotEmpty)
                Text('Old serial: ${row['old_serial_number']}', style: const TextStyle(fontSize: 12)),
              if ('${row['new_serial_number'] ?? ''}'.isNotEmpty)
                Text('New serial: ${row['new_serial_number']}', style: const TextStyle(fontSize: 12)),
              if ('${row['decision_note'] ?? ''}'.isNotEmpty)
                Text('Admin: ${row['decision_note']}', style: const TextStyle(fontSize: 12)),
              Wrap(
                spacing: 8,
                children: [
                  if (widget.isAdmin && status == 'Requested') ...[
                    _smallButton('Approve', Icons.check_rounded, _busy ? null : () => _decide('approve')),
                    _smallButton('Reject', Icons.close_rounded, _busy ? null : () => _decide('reject'), color: Colors.redAccent),
                  ],
                  if (widget.editable && status == 'Approved')
                    _smallButton('Enter New Serial', Icons.qr_code_2_rounded, _busy ? null : _complete),
                ],
              ),
            ],
          if (widget.editable && !open) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: _smallButton(
                'Request Replacement',
                Icons.swap_horiz_rounded,
                _busy ? null : _request,
                color: Colors.deepOrange,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
