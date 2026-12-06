import 'package:flutter/material.dart';

import '../services/api_service.dart';

// Installation checklist (SRV-31) or product inspection checklist (SRV-32).
// The backend decides which list applies from the ticket type.
// Every item must be answered before the visit can be completed.
class ChecklistSection extends StatefulWidget {
  const ChecklistSection({
    super.key,
    required this.ticketId,
    required this.editable,
  });

  final int ticketId;

  // Only the assigned engineer at the site can change answers.
  final bool editable;

  @override
  State<ChecklistSection> createState() => _ChecklistSectionState();
}

class _ChecklistItem {
  _ChecklistItem({
    required this.key,
    required this.label,
    required this.answer,
    required String remark,
  }) : remarkController = TextEditingController(text: remark);

  final String key;
  final String label;
  String answer; // '' = not answered, 'ok', 'not_ok', 'na'
  final TextEditingController remarkController;
}

class _ChecklistSectionState extends State<ChecklistSection> {
  static const Color navy = Color(0xFF172B4D);
  static const Color teal = Color(0xFF16B8A6);
  static const Color muted = Color(0xFF8491A5);
  static const Color border = Color(0xFFE7ECF3);

  static const Map<String, String> _answerLabels = {
    'ok': 'OK',
    'not_ok': 'Not OK',
    'na': 'N/A',
  };

  List<_ChecklistItem> _items = [];
  bool _loading = true;
  bool _saving = false;
  bool _changed = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final item in _items) {
      item.remarkController.dispose();
    }
    super.dispose();
  }

  void _apply(dynamic checklist) {
    final list = checklist is Map ? checklist['items'] : null;
    if (list is! List) return;

    for (final item in _items) {
      item.remarkController.dispose();
    }

    _items = list.whereType<Map>().map((raw) {
      return _ChecklistItem(
        key: '${raw['key']}',
        label: '${raw['label']}',
        answer: '${raw['answer'] ?? ''}',
        remark: '${raw['remark'] ?? ''}',
      );
    }).toList();
    _changed = false;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = '';
    });

    try {
      final response = await ApiService.get(
        'tickets/${widget.ticketId}/checklist',
      );

      if (!mounted) return;
      setState(() => _apply(response['data']?['checklist']));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    final answered = _items.where((item) => item.answer.isNotEmpty).toList();

    if (answered.isEmpty) {
      _snack('Answer at least one item.');
      return;
    }

    for (final item in answered) {
      if (item.answer == 'not_ok' &&
          item.remarkController.text.trim().length < 3) {
        _snack('Write a remark for "${item.label}" (marked Not OK).');
        return;
      }
    }

    setState(() => _saving = true);

    try {
      final response = await ApiService.post(
        'tickets/${widget.ticketId}/checklist',
        body: {
          'items': answered
              .map((item) => {
            'key': item.key,
            'answer': item.answer,
            'remark': item.remarkController.text.trim(),
          })
              .toList(),
        },
      );

      if (!mounted) return;

      setState(() => _apply(response['data']?['checklist']));
      _snack('Checklist saved.', color: const Color(0xFF20A46B));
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
    final done = _items.where((item) => item.answer.isNotEmpty).length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: _loading
          ? const Center(
        child: Padding(
          padding: EdgeInsets.all(12),
          child: CircularProgressIndicator(),
        ),
      )
          : _error.isNotEmpty
          ? Row(
        children: [
          Expanded(child: Text(_error)),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ],
      )
          : Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.editable
                      ? 'Check each item at the site'
                      : 'Checklist (read only)',
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
              ),
              Text(
                '$done / ${_items.length} done',
                style: TextStyle(
                  color: done == _items.length ? teal : navy,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: _items.isEmpty ? 0 : done / _items.length,
            color: teal,
            backgroundColor: border,
          ),
          const SizedBox(height: 10),
          ..._items.map(_buildItem),
          if (widget.editable) ...[
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                onPressed: (_saving || !_changed) ? null : _save,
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
                label: Text(_changed ? 'Save Checklist' : 'Checklist saved'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: teal,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildItem(_ChecklistItem item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F7FB),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(
          color: item.answer == 'not_ok'
              ? Colors.orange.withValues(alpha: 0.5)
              : border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.label,
            style: const TextStyle(
              color: navy,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: _answerLabels.entries.map((entry) {
              return ChoiceChip(
                label: Text(entry.value),
                selected: item.answer == entry.key,
                selectedColor: entry.key == 'not_ok'
                    ? Colors.orange.withValues(alpha: 0.25)
                    : teal.withValues(alpha: 0.22),
                onSelected: widget.editable && !_saving
                    ? (_) => setState(() {
                  item.answer = entry.key;
                  _changed = true;
                })
                    : null,
              );
            }).toList(),
          ),
          if (item.answer == 'not_ok' ||
              item.remarkController.text.isNotEmpty) ...[
            const SizedBox(height: 8),
            TextField(
              controller: item.remarkController,
              enabled: widget.editable && !_saving,
              maxLength: 500,
              onChanged: (_) {
                if (!_changed) setState(() => _changed = true);
              },
              decoration: InputDecoration(
                isDense: true,
                labelText: item.answer == 'not_ok'
                    ? 'Remark (required)'
                    : 'Remark',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
