import 'package:flutter/material.dart';

import '../../services/api_service.dart';

// Spare parts catalogue: price and stock (SRV-38 to SRV-40).
class SparesScreen extends StatefulWidget {
  const SparesScreen({super.key});

  @override
  State<SparesScreen> createState() => _SparesScreenState();
}

class _SparesScreenState extends State<SparesScreen> {
  static const Color navy = Color(0xFF172B4D);
  static const Color teal = Color(0xFF16B8A6);

  final _search = TextEditingController();
  List<Map<String, dynamic>> _parts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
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
      final q = Uri.encodeQueryComponent(_search.text.trim());
      final response = await ApiService.get('spares&search=$q');
      final list = response['data']?['spares'];
      if (!mounted) return;
      setState(() {
        _parts = list is List
            ? list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : [];
      });
    } catch (e) {
      _message(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // Add (part == null) or edit a spare.
  Future<void> _edit([Map<String, dynamic>? part]) async {
    final code = TextEditingController(text: '${part?['part_code'] ?? ''}');
    final name = TextEditingController(text: '${part?['name'] ?? ''}');
    final price = TextEditingController(text: '${part?['unit_price'] ?? ''}');
    final stock = TextEditingController(text: part == null ? '0' : '');
    var active = part?['is_active'] != false;

    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(part == null ? 'Add spare' : 'Edit ${part['part_code']}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (part == null)
                  TextField(controller: code, decoration: const InputDecoration(labelText: 'Part code')),
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
                TextField(
                  controller: price,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Unit price (Rs)'),
                ),
                TextField(
                  controller: stock,
                  keyboardType: const TextInputType.numberWithOptions(signed: true),
                  decoration: InputDecoration(
                    labelText: part == null ? 'Opening stock' : 'Add to stock (+ / -)',
                    helperText: part == null ? null : 'Now in stock: ${part['stock_qty']}',
                  ),
                ),
                if (part != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Active'),
                    value: active,
                    onChanged: (value) => setDialogState(() => active = value),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Save')),
          ],
        ),
      ),
    );

    final body = <String, dynamic>{
      if (part == null) 'part_code': code.text.trim(),
      'name': name.text.trim(),
      'unit_price': double.tryParse(price.text.trim()) ?? 0,
      if (part == null) 'stock_qty': int.tryParse(stock.text.trim()) ?? 0,
      if (part != null && stock.text.trim().isNotEmpty) 'add_stock': int.tryParse(stock.text.trim()) ?? 0,
      if (part != null) 'is_active': active,
    };

    for (final c in [code, name, price, stock]) {
      c.dispose();
    }

    if (save != true || !mounted) return;

    try {
      if (part == null) {
        await ApiService.post('spares', body: body);
      } else {
        await ApiService.patch('spares/${part['id']}', body: body);
      }
      _message('Saved.', color: const Color(0xFF20A46B));
      await _load();
    } catch (e) {
      _message(e.toString().replaceFirst('Exception: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: navy,
        foregroundColor: Colors.white,
        title: const Text('Spares Catalogue'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: teal,
        foregroundColor: Colors.white,
        onPressed: () => _edit(),
        icon: const Icon(Icons.add),
        label: const Text('Add Spare'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _search,
              onSubmitted: (_) => _load(),
              decoration: InputDecoration(
                hintText: 'Search part name or code',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
              ),
            ),
          ),
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 90),
                itemCount: _parts.length,
                itemBuilder: (context, index) {
                  final part = _parts[index];
                  final stock = (part['stock_qty'] as num?)?.toInt() ?? 0;
                  return ListTile(
                    onTap: () => _edit(part),
                    leading: CircleAvatar(
                      backgroundColor: (stock > 0 ? teal : Colors.redAccent).withValues(alpha: 0.15),
                      child: Text('$stock', style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    title: Text('${part['name']}'),
                    subtitle: Text('${part['part_code']} · Rs ${part['unit_price']}'
                        '${part['is_active'] == false ? ' · inactive' : ''}'),
                    trailing: const Icon(Icons.edit_outlined),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
