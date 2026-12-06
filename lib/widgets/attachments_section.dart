import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api_service.dart';

// Videos and PDF documents on a ticket (SRV-35).
// The engineer can record a short video, pick one from the gallery, or add a PDF
// (e.g. invoice, customer letter) with the file_picker package.
class AttachmentsSection extends StatefulWidget {
  const AttachmentsSection({
    super.key,
    required this.ticketId,
    required this.canUpload,
  });

  final int ticketId;
  final bool canUpload;

  @override
  State<AttachmentsSection> createState() => _AttachmentsSectionState();
}

class _AttachmentsSectionState extends State<AttachmentsSection> {
  static const Color navy = Color(0xFF172B4D);
  static const Color teal = Color(0xFF16B8A6);
  static const Color muted = Color(0xFF8491A5);

  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _uploading = false;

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
    try {
      final response = await ApiService.get('tickets/${widget.ticketId}/attachments');
      final list = response['data']?['attachments'];
      if (!mounted) return;
      setState(() {
        _items = list is List
            ? list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : [];
      });
    } catch (e) {
      debugPrint('ATTACHMENTS LOAD ERROR: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addVideo(ImageSource source) async {
    final video = await ImagePicker().pickVideo(
      source: source,
      maxDuration: const Duration(seconds: 60),
    );

    if (video == null || !mounted) return;

    setState(() => _uploading = true);

    try {
      await ApiService.uploadFile(
        'tickets/${widget.ticketId}/attachments',
        filePath: video.path,
        fieldName: 'file',
      );
      _message('Video uploaded.', color: const Color(0xFF20A46B));
      await _load();
    } catch (e) {
      _message('Video upload failed: ${e.toString().replaceFirst('Exception: ', '')}');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _addPdf() async {
    // file_picker 12+: pickFiles() is static and returns a list
    // (empty when the user cancels).
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );

    if (files.isEmpty || !mounted) return;

    setState(() => _uploading = true);

    try {
      // Read the bytes (works on Android and iOS, no file path needed).
      final file = files.first;
      final bytes = await file.readAsBytes();

      await ApiService.uploadBytes(
        'tickets/${widget.ticketId}/attachments',
        bytes: bytes,
        fileName: file.name,
        fieldName: 'file',
      );
      _message('PDF uploaded.', color: const Color(0xFF20A46B));
      await _load();
    } catch (e) {
      _message('PDF upload failed: ${e.toString().replaceFirst('Exception: ', '')}');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  String _size(Object? bytes) {
    final b = (bytes as num?)?.toDouble() ?? 0;
    if (b >= 1048576) return '${(b / 1048576).toStringAsFixed(1)} MB';
    return '${(b / 1024).toStringAsFixed(0)} KB';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE7ECF3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loading)
            const LinearProgressIndicator()
          else if (_items.isEmpty)
            const Text('No videos or documents.', style: TextStyle(color: muted)),
          ..._items.map((item) {
            final video = item['kind'] == 'video';
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                video ? Icons.play_circle_outline_rounded : Icons.picture_as_pdf_outlined,
                color: video ? teal : Colors.redAccent,
                size: 32,
              ),
              title: Text(
                '${item['file_name'] ?? (video ? 'Video' : 'Document')}',
                style: const TextStyle(color: navy, fontWeight: FontWeight.w700),
              ),
              subtitle: Text('${_size(item['size_bytes'])} · ${item['uploaded_by'] ?? ''}'),
              onTap: () => launchUrl(
                Uri.parse('${item['url']}'),
                mode: LaunchMode.externalApplication,
              ),
            );
          }),
          if (_uploading) const LinearProgressIndicator(),
          if (widget.canUpload)
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _uploading ? null : () => _addVideo(ImageSource.camera),
                  icon: const Icon(Icons.videocam_outlined),
                  label: const Text('Record Video'),
                ),
                OutlinedButton.icon(
                  onPressed: _uploading ? null : () => _addVideo(ImageSource.gallery),
                  icon: const Icon(Icons.video_library_outlined),
                  label: const Text('From Gallery'),
                ),
                OutlinedButton.icon(
                  onPressed: _uploading ? null : _addPdf,
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('Add PDF'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}