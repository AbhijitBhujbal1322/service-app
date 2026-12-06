import 'package:flutter/material.dart';

import '../services/api_service.dart';

// Serial number registration (SRV-36) and warranty status (SRV-37).
// Installation ticket: saving the serial registers the product and starts
// the warranty. Repair ticket: saving the serial shows its warranty.
class SerialWarrantySection extends StatefulWidget {
  const SerialWarrantySection({
    super.key,
    required this.ticketId,
    required this.isInstallation,
    required this.initialSerial,
    required this.productModel,
    required this.editable,
    this.onSaved,
  });

  final int ticketId;
  final bool isInstallation;
  final String initialSerial;
  final String productModel;
  final bool editable;
  final ValueChanged<String>? onSaved;

  @override
  State<SerialWarrantySection> createState() => _SerialWarrantySectionState();
}

class _SerialWarrantySectionState extends State<SerialWarrantySection> {
  static const Color navy = Color(0xFF172B4D);
  static const Color teal = Color(0xFF16B8A6);
  static const Color muted = Color(0xFF8491A5);
  static const Color border = Color(0xFFE7ECF3);

  late final TextEditingController _serialController;
  late final TextEditingController _modelController;

  Map<String, dynamic>? _warranty;
  String _savedSerial = '';
  bool _loading = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _serialController = TextEditingController(text: widget.initialSerial);
    _modelController = TextEditingController(text: widget.productModel);
    _savedSerial = widget.initialSerial;

    if (widget.initialSerial.isNotEmpty) {
      _loadWarranty();
    }
  }

  @override
  void dispose() {
    _serialController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  Future<void> _loadWarranty() async {
    setState(() => _loading = true);

    try {
      final response = await ApiService.get(
        'tickets/${widget.ticketId}/warranty',
      );
      final warranty = response['data']?['warranty'];

      if (!mounted) return;
      setState(() {
        _warranty = warranty is Map ? Map<String, dynamic>.from(warranty) : null;
      });
    } catch (e) {
      debugPrint('WARRANTY LOAD ERROR: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final serial = _serialController.text.trim().toUpperCase();

    if (serial.length < 4) {
      _snack('Enter the serial number printed on the product.');
      return;
    }

    setState(() => _saving = true);

    try {
      final response = await ApiService.post(
        'tickets/${widget.ticketId}/serial',
        body: {
          'serial_number': serial,
          if (_modelController.text.trim().isNotEmpty)
            'product_model': _modelController.text.trim(),
        },
      );

      if (!mounted) return;

      final data = response['data'];
      final warranty = data is Map ? data['warranty'] : null;
      final saved = data is Map ? '${data['serial_number'] ?? serial}' : serial;

      setState(() {
        _savedSerial = saved;
        _serialController.text = saved;
        _warranty = warranty is Map ? Map<String, dynamic>.from(warranty) : null;
      });

      widget.onSaved?.call(saved);
      _snack(
        data is Map ? '${data['message'] ?? 'Serial number saved.'}' : 'Serial number saved.',
        color: const Color(0xFF20A46B),
      );
    } catch (e) {
      _snack(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _snack(String message, {Color color = Colors.orange}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.isInstallation
                ? 'Register the serial number of the installed product. '
                'The warranty starts today.'
                : 'Enter the serial number to check the warranty.',
            style: const TextStyle(color: muted, fontSize: 12, height: 1.35),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _serialController,
            enabled: widget.editable && !_saving,
            textCapitalization: TextCapitalization.characters,
            maxLength: 80,
            decoration: const InputDecoration(
              labelText: 'Serial Number',
              prefixIcon: Icon(Icons.qr_code_2_rounded),
              border: OutlineInputBorder(),
            ),
          ),
          if (widget.isInstallation)
            TextField(
              controller: _modelController,
              enabled: widget.editable && !_saving,
              maxLength: 80,
              decoration: const InputDecoration(
                labelText: 'Model',
                prefixIcon: Icon(Icons.category_outlined),
                border: OutlineInputBorder(),
              ),
            ),
          if (widget.editable)
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
                    : const Icon(Icons.save_outlined, size: 20),
                label: Text(
                  widget.isInstallation ? 'Register Product' : 'Save & Check Warranty',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: teal,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
              ),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: LinearProgressIndicator(),
            )
          else if (_savedSerial.isNotEmpty)
            _warrantyCard(),
        ],
      ),
    );
  }

  Widget _warrantyCard() {
    final warranty = _warranty;

    final Color color;
    final IconData icon;
    final String title;
    String detail = '';

    if (warranty == null) {
      color = muted;
      icon = Icons.help_outline_rounded;
      title = 'No warranty record';
      detail = 'This serial number is not registered.';
    } else if (warranty['in_warranty'] == true) {
      color = const Color(0xFF20A46B);
      icon = Icons.verified_rounded;
      title = 'In warranty';
      detail = 'Valid until ${warranty['warranty_until']} '
          '(${warranty['warranty_days_left']} days left)';
    } else {
      color = Colors.redAccent;
      icon = Icons.gpp_bad_outlined;
      title = 'Out of warranty';
      detail = 'Warranty ended on ${warranty['warranty_until'] ?? '-'}';
    }

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$title · $_savedSerial',
                  style: TextStyle(color: color, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 3),
                Text(detail, style: const TextStyle(color: navy, fontSize: 12)),
                if (warranty != null && '${warranty['installed_at'] ?? ''}'.isNotEmpty)
                  Text(
                    'Installed on ${warranty['installed_at']}',
                    style: const TextStyle(color: muted, fontSize: 11),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
