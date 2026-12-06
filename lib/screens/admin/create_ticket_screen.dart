import 'package:flutter/material.dart';

import '../../services/api_service.dart';

// Admin creates a repair ticket or an installation ticket with a slot
// (SRV-12, SRV-13, SRV-15). Returns true when a ticket was created.
class CreateTicketScreen extends StatefulWidget {
  const CreateTicketScreen({super.key});

  @override
  State<CreateTicketScreen> createState() => _CreateTicketScreenState();
}

class _CreateTicketScreenState extends State<CreateTicketScreen> {
  static const Color navy = Color(0xFF172B4D);
  static const Color teal = Color(0xFF16B8A6);
  static const Color background = Color(0xFFF4F7FB);

  final _formKey = GlobalKey<FormState>();

  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _property = TextEditingController();
  final _pincode = TextEditingController();
  final _issue = TextEditingController();
  final _description = TextEditingController();
  final _product = TextEditingController();
  final _model = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _orderRef = TextEditingController();

  bool _installation = false;
  String _priority = 'Medium';
  DateTime? _slotDate;
  String? _slotWindow;
  List<Map<String, dynamic>> _slots = [];
  bool _loadingSlots = false;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [
      _name, _phone, _email, _property, _pincode, _issue,
      _description, _product, _model, _quantity, _orderRef,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _dateText(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _slotDate ?? now.add(const Duration(days: 1)),
      firstDate: now.add(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 30)),
    );

    if (picked == null || !mounted) return;

    setState(() {
      _slotDate = picked;
      _slotWindow = null;
      _slots = [];
      _loadingSlots = true;
    });

    try {
      final response = await ApiService.get(
        'installation-slots&date=${_dateText(picked)}',
      );
      final list = response['data']?['slots'];
      if (!mounted) return;
      setState(() {
        _slots = list is List
            ? list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : [];
      });
    } catch (e) {
      _message(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loadingSlots = false);
    }
  }

  void _message(String text, {Color color = Colors.orange}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: color, behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    if (_installation && (_slotDate == null || _slotWindow == null)) {
      _message('Choose the installation date and slot.');
      return;
    }

    setState(() => _saving = true);

    final common = <String, dynamic>{
      'customer_name': _name.text.trim(),
      'customer_phone': _phone.text.trim(),
      if (_email.text.trim().isNotEmpty) 'customer_email': _email.text.trim(),
      'property': _property.text.trim(),
      if (_pincode.text.trim().isNotEmpty) 'pincode': _pincode.text.trim(),
    };

    try {
      if (_installation) {
        await ApiService.post('installations', body: {
          ...common,
          'product_name': _product.text.trim(),
          if (_model.text.trim().isNotEmpty) 'product_model': _model.text.trim(),
          'quantity': int.tryParse(_quantity.text.trim()) ?? 1,
          if (_orderRef.text.trim().isNotEmpty) 'order_ref': _orderRef.text.trim(),
          'slot_date': _dateText(_slotDate!),
          'slot_window': _slotWindow,
          if (_description.text.trim().isNotEmpty) 'notes': _description.text.trim(),
        });
      } else {
        await ApiService.post('tickets', body: {
          ...common,
          'issue': _issue.text.trim(),
          'description': _description.text.trim(),
          'priority': _priority,
        });
      }

      if (!mounted) return;
      _message('Ticket created.', color: const Color(0xFF20A46B));
      Navigator.of(context).pop(true);
    } catch (e) {
      _message(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _input(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
    );
  }

  String? _required(String? value) =>
      (value == null || value.trim().isEmpty) ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: navy,
        foregroundColor: Colors.white,
        title: const Text('New Ticket'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Repair'), icon: Icon(Icons.build_outlined)),
                ButtonSegment(value: true, label: Text('Installation'), icon: Icon(Icons.inventory_2_outlined)),
              ],
              selected: {_installation},
              onSelectionChanged: (value) => setState(() => _installation = value.first),
            ),
            const SizedBox(height: 16),
            TextFormField(controller: _name, decoration: _input('Customer name', Icons.person_outline), validator: _required),
            const SizedBox(height: 10),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: _input('Customer phone', Icons.phone_outlined),
              validator: _installation ? _required : null,
            ),
            const SizedBox(height: 10),
            TextFormField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: _input('Email (optional)', Icons.email_outlined)),
            const SizedBox(height: 10),
            TextFormField(controller: _property, maxLines: 2, decoration: _input('Address / property', Icons.home_outlined), validator: _required),
            const SizedBox(height: 10),
            TextFormField(
              controller: _pincode,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: _input('PIN code (finds the area)', Icons.pin_drop_outlined),
            ),
            if (!_installation) ...[
              TextFormField(controller: _issue, decoration: _input('Issue', Icons.report_problem_outlined), validator: _required),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _priority,
                decoration: _input('Priority', Icons.flag_outlined),
                items: const ['Low', 'Medium', 'High', 'Urgent']
                    .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                    .toList(),
                onChanged: (value) => setState(() => _priority = value ?? 'Medium'),
              ),
            ] else ...[
              TextFormField(controller: _product, decoration: _input('Product', Icons.lock_outline), validator: _required),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: TextFormField(controller: _model, decoration: _input('Model', Icons.category_outlined))),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 110,
                    child: TextFormField(
                      controller: _quantity,
                      keyboardType: TextInputType.number,
                      decoration: _input('Qty', Icons.numbers),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextFormField(controller: _orderRef, decoration: _input('Order ref (optional)', Icons.receipt_long_outlined)),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.event_outlined),
                label: Text(_slotDate == null ? 'Choose installation date' : _dateText(_slotDate!)),
              ),
              if (_loadingSlots) const LinearProgressIndicator(),
              if (_slots.isNotEmpty)
                Wrap(
                  spacing: 8,
                  children: _slots.map((slot) {
                    final free = (slot['available'] as num?)?.toInt() ?? 0;
                    final window = '${slot['window']}';
                    return ChoiceChip(
                      label: Text('$window ($free free)'),
                      selected: _slotWindow == window,
                      selectedColor: teal.withValues(alpha: 0.22),
                      onSelected: free > 0 ? (_) => setState(() => _slotWindow = window) : null,
                    );
                  }).toList(),
                ),
            ],
            const SizedBox(height: 10),
            TextFormField(controller: _description, maxLines: 3, decoration: _input('Description / notes', Icons.notes_outlined)),
            const SizedBox(height: 18),
            SizedBox(
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _saving ? null : _submit,
                icon: _saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.add_task_rounded),
                label: Text(_installation ? 'Create Installation' : 'Create Ticket'),
                style: ElevatedButton.styleFrom(backgroundColor: teal, foregroundColor: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
