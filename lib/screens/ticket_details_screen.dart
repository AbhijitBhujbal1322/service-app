import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/technician_store.dart';
import '../models/repair_ticket.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/offline_store.dart';
import '../widgets/attachments_section.dart';
import '../widgets/checklist_section.dart';
import '../widgets/serial_warranty_section.dart';
import '../widgets/work_items_section.dart';

class TicketDetailsScreen extends StatefulWidget {
  const TicketDetailsScreen({
    super.key,
    required this.ticket,
    required this.role,
    required this.technicianNames,
    required this.technicianName,
    required this.onSave,
  });

  final RepairTicket ticket;
  final String role;
  final List<String> technicianNames;
  final String technicianName;
  final ValueChanged<RepairTicket> onSave;

  @override
  State<TicketDetailsScreen> createState() => _TicketDetailsScreenState();
}

class _TicketDetailsScreenState extends State<TicketDetailsScreen> {
  // Premium Navy + Teal theme
  static const Color navy = Color(0xFF172B4D);
  static const Color navyDark = Color(0xFF10213D);
  static const Color teal = Color(0xFF16B8A6);
  static const Color background = Color(0xFFF4F7FB);
  static const Color textColor = Color(0xFF26354D);
  static const Color muted = Color(0xFF8491A5);
  static const Color borderColor = Color(0xFFE7ECF3);

  // Problem types for the diagnosis (SRV-33)
  static const List<String> _diagnosisCategories = [
    'Battery / power',
    'Mechanical jam',
    'Electronics / PCB',
    'Connectivity / app',
    'Installation issue',
    'Physical damage',
    'User training',
    'Other',
  ];

  // Pause reasons (SRV-30). Must match PAUSE_REASONS in the backend tickets.php.
  static const List<String> _pauseReasons = [
    'Waiting for spare part',
    'Customer not available',
    'Customer approval needed',
    'Break',
    'Continue next day',
    'Other',
  ];

  final _formKey = GlobalKey<FormState>();
  final ImagePicker _imagePicker = ImagePicker();

  late final TextEditingController _notesController;
  late final TextEditingController _resolutionController;

  late String _status;
  late String _assignedTo;
  late List<String> _photoPaths;

  // Photo path/URL -> 'before' / 'after' / 'other' (SRV-34)
  late Map<String, String> _photoTypes;

  // Diagnosis (SRV-33)
  late final TextEditingController _rootCauseController;
  String _diagnosisCategory = '';

  bool _saving = false;
  bool _completeDialogOpen = false;
  bool _scheduling = false;
  bool _accepting = false;
  bool _pausing = false;
  bool _closing = false;
  bool _openingReport = false;
  bool _visitAction = false;
  bool _autoAssigning = false;

  StreamSubscription<Position>? _positionSubscription;
  Position? _technicianPosition;

  List<LatLng> _routePoints = [];
  bool _routeLoading = false;

  double? _remainingDistanceKm;
  double? _remainingDurationMinutes;

  LatLng? _pendingRoutePoint;

  // Route the engineer actually travelled (shown to Admin, SRV-27)
  List<LatLng> _travelledRoute = [];

  bool get isAdmin => widget.role.toLowerCase() == 'admin';

  // Checklist and serial can be changed only by the engineer at the site.
  bool get _canEditSiteWork =>
      !isAdmin &&
          const ['On Site', 'In Progress', 'On Hold'].contains(widget.ticket.status);

  @override
  void initState() {
    super.initState();

    _notesController = TextEditingController(text: widget.ticket.notes);
    _resolutionController =
        TextEditingController(text: widget.ticket.resolution);

    _status = widget.ticket.status;
    _assignedTo = widget.ticket.assignedTo;
    _photoPaths = List<String>.from(widget.ticket.photoPaths);
    _photoTypes = Map<String, String>.from(widget.ticket.photoTypes);
    _rootCauseController =
        TextEditingController(text: widget.ticket.rootCause);
    _diagnosisCategory = widget.ticket.diagnosisCategory;

    debugPrint('IS ADMIN: $isAdmin');
    debugPrint('TICKET STATUS: ${widget.ticket.status}');

    // Live GPS runs from journey start until the work is finished.
    if (!isAdmin &&
        const ['On The Way', 'On Site', 'In Progress']
            .contains(widget.ticket.status)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          debugPrint('STARTING TECHNICIAN LIVE TRACKING...');
          _startTechnicianLiveTracking();
        }
      });
    }

    // Admin sees the route the engineer actually travelled (SRV-27).
    if (isAdmin && widget.ticket.journeyStartedAt.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadTravelledRoute();
      });
    }
  }

  @override
  void dispose() {
    debugPrint('STOPPING TECHNICIAN GPS TRACKING');

    _positionSubscription?.cancel();
    _notesController.dispose();
    _resolutionController.dispose();
    _rootCauseController.dispose();

    super.dispose();
  }

  // ============================================================
  // COMMON UI HELPERS
  // ============================================================

  void _showMessage(
      String message, {
        Color backgroundColor = Colors.red,
      }) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: backgroundColor,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        margin: const EdgeInsets.all(14),
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String label,
    String? hint,
    IconData? icon,
    bool alignLabelWithHint = false,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: icon == null
          ? null
          : Icon(icon, color: muted, size: 21),
      alignLabelWithHint: alignLabelWithHint,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 16,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: borderColor),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: borderColor),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: teal, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.redAccent, width: 1.5),
      ),
    );
  }

  Widget _sectionTitle(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 12),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: teal.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: teal, size: 20),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                color: navy,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(16),
    EdgeInsets margin = EdgeInsets.zero,
  }) {
    return Container(
      width: double.infinity,
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor),
        boxShadow: [
          BoxShadow(
            color: navy.withValues(alpha: 0.035),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _primaryButton({
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
    bool loading = false,
    Color color = navy,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: loading
            ? const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Colors.white,
          ),
        )
            : Icon(icon, size: 20),
        label: Text(
          loading ? 'Please wait...' : label,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 14,
          ),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          disabledBackgroundColor: color.withValues(alpha: 0.55),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
        ),
      ),
    );
  }

  Widget _outlinedButton({
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 49,
      child: OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 19),
        label: Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: navy,
          side: const BorderSide(color: borderColor),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }

  // ============================================================
  // PHOTO SELECTION
  // ============================================================

  // type: 'before' or 'after' (SRV-34)
  Future<void> _pickPhotos(String type) async {
    if (_saving || _scheduling) return;

    try {
      final selectedPhotos = await _imagePicker.pickMultiImage();

      if (!mounted || selectedPhotos.isEmpty) return;

      setState(() {
        for (final photo in selectedPhotos) {
          _photoPaths.add(photo.path);
          _photoTypes[photo.path] = type;
        }
      });
    } catch (e) {
      _showMessage('Unable to select photos: $e');
    }
  }

  void _removePhoto(int index) {
    if (_saving || _scheduling) return;
    if (index < 0 || index >= _photoPaths.length) return;

    setState(() {
      _photoTypes.remove(_photoPaths[index]);
      _photoPaths.removeAt(index);
    });

    widget.ticket.photoPaths = List<String>.from(_photoPaths);
  }

  Future<void> _uploadPendingPhotos() async {
    if (widget.ticket.backendId <= 0) {
      throw Exception('Invalid ticket database ID.');
    }

    final pendingPhotos = _photoPaths
        .where(
          (path) =>
      !path.startsWith('http://') &&
          !path.startsWith('https://'),
    )
        .toList();

    if (pendingPhotos.isEmpty) {
      debugPrint('No pending photos to upload.');
      return;
    }

    debugPrint('========== PHOTO UPLOAD START ==========');
    debugPrint('Ticket DB ID: ${widget.ticket.backendId}');
    debugPrint('Pending photos: ${pendingPhotos.length}');

    for (final path in pendingPhotos) {
      if (!mounted) return;

      // Already waiting in the offline queue: it will be sent from there (SRV-57).
      if (await OfflineStore.isQueuedFile(path)) continue;

      final file = File(path);

      if (!await file.exists()) {
        throw Exception('Selected photo not found: $path');
      }

      debugPrint('Uploading photo: $path');

      final response = await ApiService.uploadPhoto(
        'tickets/${widget.ticket.backendId}/photos',
        filePath: path,
        fields: {'type': _photoTypes[path] ?? 'other'},
      );

      debugPrint('PHOTO UPLOAD RESPONSE: $response');

      if (response['success'] != true) {
        throw Exception(
          response['message'] ?? 'Photo upload failed.',
        );
      }

      final data = response['data'];
      final photos = data is Map ? data['photos'] : null;

      if (photos is! List || photos.isEmpty) {
        throw Exception(
          'Photo uploaded but server returned no photo URLs.',
        );
      }

      final uploadedUrl = photos.last.toString().trim();

      if (uploadedUrl.isEmpty) {
        throw Exception('Server returned an empty photo URL.');
      }

      if (!mounted) return;

      final index = _photoPaths.indexOf(path);

      if (index != -1) {
        setState(() {
          _photoPaths[index] = uploadedUrl;
          _photoTypes[uploadedUrl] = _photoTypes.remove(path) ?? 'other';
        });
      }

      widget.ticket.photoPaths = List<String>.from(_photoPaths);
      widget.ticket.photoTypes = Map<String, String>.from(_photoTypes);

      debugPrint('PHOTO UPLOAD SUCCESS: $uploadedUrl');
    }

    debugPrint('========== PHOTO UPLOAD COMPLETED ==========');
  }

  // ============================================================
  // TECHNICIAN ASSIGNMENT
  // ============================================================

  Future<void> _assignTechnician() async {
    if (_assignedTo == widget.ticket.assignedTo) return;

    if (_assignedTo == 'Unassigned' || _assignedTo.isEmpty) {
      throw Exception(
        'Unassign is not supported by the current backend API.',
      );
    }

    final selectedTechnician = technicianStore.firstWhere(
          (technician) => technician['name'] == _assignedTo,
      orElse: () => <String, String>{},
    );

    final technicianId = selectedTechnician['id'];
    final isActive = selectedTechnician['is_active'];

    debugPrint('SELECTED TECHNICIAN: $selectedTechnician');

    if (technicianId == null || technicianId.isEmpty) {
      throw Exception('Technician ID not found. Reload technicians.');
    }

    if (isActive != 'true' && isActive != '1') {
      throw Exception('Selected technician is inactive.');
    }

    if (widget.ticket.backendId <= 0) {
      throw Exception('Invalid ticket database ID.');
    }

    debugPrint('========== ASSIGNMENT API START ==========');
    debugPrint('Ticket DB ID: ${widget.ticket.backendId}');
    debugPrint('Ticket Code: ${widget.ticket.id}');
    debugPrint('Technician ID: $technicianId');
    debugPrint('Technician Name: $_assignedTo');

    final response = await ApiService.post(
      'tickets/${widget.ticket.backendId}/assign',
      body: {
        'technician_id': int.parse(technicianId),
      },
    );

    debugPrint('ASSIGNMENT API RESPONSE: $response');

    if (response['success'] != true) {
      throw Exception(
        response['message'] ?? 'Technician assignment failed.',
      );
    }

    widget.ticket
      ..assignedTo = _assignedTo
      ..status = 'Assigned';

    _status = 'Assigned';

    debugPrint('========== ASSIGNMENT API SUCCESS ==========');
  }

  // ============================================================
  // SAVE WORK
  // ============================================================

  Future<void> _saveWork() async {
    if (_saving || _scheduling) return;

    if (!_formKey.currentState!.validate()) return;

    if (isAdmin &&
        widget.ticket.status != 'Open' &&
        widget.ticket.status != 'Assigned' &&
        _status != widget.ticket.status) {
      _showMessage(
        'Only the assigned technician can change an active or resolved ticket status.',
      );
      return;
    }

    if (isAdmin &&
        (_status == 'In Progress' || _status == 'Resolved')) {
      _showMessage(
        'Technician must update In Progress and Resolved statuses through the service visit workflow.',
      );
      return;
    }

    if (_status == 'Resolved' &&
        _resolutionController.text.trim().isEmpty) {
      _showMessage(
        'Enter the resolution before resolving this ticket.',
      );
      return;
    }

    if (isAdmin &&
        _assignedTo == 'Unassigned' &&
        widget.ticket.assignedTo != 'Unassigned' &&
        widget.ticket.assignedTo.isNotEmpty) {
      _showMessage(
        'Unassign is not supported by the current backend API.',
      );
      return;
    }

    setState(() => _saving = true);

    try {
      if (isAdmin && _assignedTo != widget.ticket.assignedTo) {
        await _assignTechnician();
      }

      debugPrint('SAVE WORK: Starting photo upload');

      // No internet: notes and diagnosis wait on the phone (SRV-57).
      var offline = false;

      try {
        await _uploadPendingPhotos();
      } catch (e) {
        if (!OfflineStore.isNetworkError(e)) rethrow;
        offline = true;

        // Photos not uploaded yet wait on the phone and go when internet is back.
        for (final path in List<String>.from(_photoPaths)) {
          if (path.startsWith('http://') || path.startsWith('https://')) continue;
          await OfflineStore.enqueueUpload(
            'tickets/${widget.ticket.backendId}/photos',
            path,
            {'type': _photoTypes[path] ?? 'other'},
          );
        }
      }

      if (!mounted) return;

      debugPrint('SAVE WORK: Photo upload completed');

      // Engineer: save notes and diagnosis on the server (SRV-33).
      if (!isAdmin &&
          !widget.ticket.isCompleted &&
          widget.ticket.status != 'Cancelled') {
        final route = 'tickets/${widget.ticket.backendId}';
        final body = <String, dynamic>{
          'work_notes': _notesController.text.trim(),
          'root_cause': _rootCauseController.text.trim(),
          if (_diagnosisCategory.isNotEmpty)
            'diagnosis_category': _diagnosisCategory,
        };

        if (offline) {
          await OfflineStore.enqueue('PATCH', route, body);
        } else {
          try {
            final response = await ApiService.patch(route, body: body);

            if (response['success'] != true) {
              throw Exception(response['message'] ?? 'Unable to save diagnosis.');
            }
          } catch (e) {
            if (!OfflineStore.isNetworkError(e)) rethrow;
            offline = true;
            await OfflineStore.enqueue('PATCH', route, body);
          }
        }
      }

      if (!mounted) return;

      if (offline) {
        _showMessage(
          'No internet. Notes and photos are saved on the phone and will be '
              'sent automatically when the internet is back.',
          backgroundColor: Colors.orange,
        );
      }

      _applyCurrentFields();

      widget.onSave(widget.ticket);

      debugPrint('SAVE WORK: Ticket details updated in parent.');
    } catch (e) {
      debugPrint('SAVE TICKET ERROR: $e');

      _showMessage('Unable to save: $e');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  void _applyCurrentFields() {
    widget.ticket
      ..status = _status
      ..assignedTo = _assignedTo
      ..notes = _notesController.text.trim()
      ..resolution = _resolutionController.text.trim()
      ..photoPaths = List<String>.from(_photoPaths)
      ..photoTypes = Map<String, String>.from(_photoTypes)
      ..diagnosisCategory = _diagnosisCategory
      ..rootCause = _rootCauseController.text.trim();
  }

  // ============================================================
  // SCHEDULE VISIT
  // ============================================================

  Future<void> _scheduleVisit() async {
    if (!isAdmin || _saving || _scheduling) return;

    if (widget.ticket.assignedTo == 'Unassigned' ||
        widget.ticket.assignedTo.isEmpty) {
      _showMessage(
        'Please assign a technician before scheduling a visit.',
        backgroundColor: Colors.orange,
      );
      return;
    }

    if (widget.ticket.backendId <= 0) {
      _showMessage('Invalid ticket database ID.');
      return;
    }

    setState(() => _scheduling = true);

    try {
      final now = DateTime.now();

      final date = await showDatePicker(
        context: context,
        initialDate: now,
        firstDate: DateTime(now.year, now.month, now.day),
        lastDate: now.add(const Duration(days: 365)),
      );

      if (!mounted || date == null) return;

      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.now(),
      );

      if (!mounted || time == null) return;

      final scheduledDateTime = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );

      final formattedDateTime =
          '${scheduledDateTime.year}-'
          '${scheduledDateTime.month.toString().padLeft(2, '0')}-'
          '${scheduledDateTime.day.toString().padLeft(2, '0')} '
          '${scheduledDateTime.hour.toString().padLeft(2, '0')}:'
          '${scheduledDateTime.minute.toString().padLeft(2, '0')}:00';

      if (!mounted) return;

      setState(() => _saving = true);

      debugPrint('========== SCHEDULE VISIT API START ==========');
      debugPrint('Ticket DB ID: ${widget.ticket.backendId}');
      debugPrint('Scheduled At: $formattedDateTime');

      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/schedule',
        body: {
          'scheduled_at': formattedDateTime,
          'schedule_notes': 'Service visit scheduled by Admin',
        },
      );

      debugPrint('SCHEDULE VISIT API RESPONSE: $response');

      if (response['success'] != true) {
        throw Exception(
          response['message'] ?? 'Unable to schedule service visit.',
        );
      }

      if (!mounted) return;

      widget.ticket.scheduledVisit = formattedDateTime;
      _applyCurrentFields();

      debugPrint('========== SCHEDULE VISIT API SUCCESS ==========');

      widget.onSave(widget.ticket);
    } catch (e) {
      debugPrint('SCHEDULE VISIT API ERROR: $e');

      _showMessage('Unable to schedule visit: $e');
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _scheduling = false;
        });
      }
    }
  }

  // ============================================================
  // START VISIT
  // ============================================================

  Future<void> _startVisit() async {
    if (isAdmin || _saving || _scheduling) return;

    if (widget.ticket.isCompleted ||
        widget.ticket.status == 'Cancelled') {
      return;
    }

    setState(() => _saving = true);

    try {
      final currentTechnicianId = await AuthService.getUserId();

      if (!mounted) return;

      debugPrint('========== START VISIT VALIDATION ==========');
      debugPrint('Ticket Code: ${widget.ticket.id}');
      debugPrint('Assigned Technician ID: ${widget.ticket.assignedTo}');
      debugPrint('Logged In Technician ID: $currentTechnicianId');

      if (widget.ticket.assignedTo.trim() !=
          currentTechnicianId.trim()) {
        debugPrint('START VISIT BLOCKED: Technician ID mismatch');

        _showMessage('You can only start a visit assigned to you.');
        return;
      }

      if (widget.ticket.status == 'In Progress' ||
          widget.ticket.visitStartedAt.isNotEmpty) {
        _showMessage('This service visit has already started.');
        return;
      }

      if (widget.ticket.assignedTo == 'Unassigned' ||
          widget.ticket.assignedTo.isEmpty) {
        _showMessage('Assign a technician before starting the visit.');
        return;
      }

      if (widget.ticket.scheduledVisit.isEmpty) {
        _showMessage('Please schedule the visit first.');
        return;
      }

      if (widget.ticket.acceptedAt.isEmpty) {
        _showMessage('Accept the job before starting the visit.');
        return;
      }

      if (widget.ticket.status != 'On Site') {
        _showMessage('Check in at the customer site before starting work.');
        return;
      }

      if (widget.ticket.backendId <= 0) {
        _showMessage('Invalid ticket database ID.');
        return;
      }

      debugPrint('START VISIT VALIDATION SUCCESS');
      debugPrint('========== START VISIT API START ==========');
      debugPrint('Ticket DB ID: ${widget.ticket.backendId}');
      debugPrint('Ticket Code: ${widget.ticket.id}');
      debugPrint('Technician ID: $currentTechnicianId');

      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/visit/start',
      );

      debugPrint('START VISIT API RESPONSE: $response');

      if (response['success'] != true) {
        throw Exception(
          response['message'] ?? 'Unable to start service visit.',
        );
      }

      if (!mounted) return;

      final ticketData = response['data']?['ticket'];

      widget.ticket
        ..notes = _notesController.text.trim()
        ..resolution = _resolutionController.text.trim()
        ..photoPaths = List<String>.from(_photoPaths)
        ..visitStartedAt =
            ticketData?['visit_started_at']?.toString() ??
                DateTime.now().toString()
        ..status = ticketData?['status']?.toString() ?? 'In Progress';

      _status = widget.ticket.status;

      debugPrint('========== START VISIT API SUCCESS ==========');
      debugPrint('Updated Status: ${widget.ticket.status}');
      debugPrint('Visit Started At: ${widget.ticket.visitStartedAt}');

      await _startTechnicianLiveTracking();

      widget.onSave(widget.ticket);
    } catch (e) {
      debugPrint('START VISIT API ERROR: $e');

      _showMessage('Unable to start visit: $e');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  // ============================================================
  // TRAVELLED ROUTE (SRV-27)
  // ============================================================

  Future<void> _loadTravelledRoute() async {
    if (widget.ticket.backendId <= 0) return;

    try {
      final response = await ApiService.get(
        'tickets/${widget.ticket.backendId}/route',
      );

      final points = response['data']?['points'];
      if (points is! List || !mounted) return;

      setState(() {
        _travelledRoute = points
            .whereType<Map>()
            .map((point) => LatLng(
          (point['latitude'] as num).toDouble(),
          (point['longitude'] as num).toDouble(),
        ))
            .toList();
      });
    } catch (e) {
      debugPrint('TRAVELLED ROUTE ERROR: $e');
    }
  }

  // ============================================================
  // JOURNEY START + SITE CHECK-IN (SRV-26, SRV-28)
  // ============================================================

  // Current GPS position, or null (with a message) if GPS/permission is not available.
  Future<Position?> _currentPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      _showMessage('Please turn on GPS on your phone.');
      return null;
    }

    var permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      _showMessage('Location permission is required.');
      return null;
    }

    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
      ),
    );
  }

  String _errorText(Object e) {
    return e.toString().replaceFirst('Exception: ', '');
  }

  Future<void> _startJourney() async {
    if (isAdmin || _saving) return;

    if (widget.ticket.acceptedAt.isEmpty) {
      _showMessage('Accept the job before starting the journey.');
      return;
    }

    if (widget.ticket.scheduledVisit.isEmpty) {
      _showMessage('Please schedule the visit first.');
      return;
    }

    setState(() => _saving = true);

    try {
      final position = await _currentPosition();
      if (position == null || !mounted) return;

      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/journey/start',
        body: {
          'latitude': position.latitude,
          'longitude': position.longitude,
        },
      );

      if (response['success'] != true) {
        throw Exception(response['message'] ?? 'Unable to start journey.');
      }

      if (!mounted) return;

      final ticketData = response['data']?['ticket'];

      widget.ticket
        ..status = ticketData?['status']?.toString() ?? 'On The Way'
        ..journeyStartedAt = ticketData?['journey_started_at']?.toString() ??
            DateTime.now().toString();
      _status = widget.ticket.status;

      await _startTechnicianLiveTracking();

      _showMessage(
        'Journey started. The customer can see that you are on the way.',
        backgroundColor: const Color(0xFF20A46B),
      );

      widget.onSave(widget.ticket);
    } catch (e) {
      _showMessage('Unable to start journey: ${_errorText(e)}');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _checkIn() async {
    if (isAdmin || _saving) return;

    if (widget.ticket.status != 'On The Way') {
      _showMessage('Start the journey before checking in.');
      return;
    }

    // Send GPS points saved offline first, so the journey km is complete (SRV-57).
    await OfflineStore.flush();
    if (!mounted) return;

    setState(() => _saving = true);

    try {
      final position = await _currentPosition();
      if (position == null || !mounted) return;

      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/checkin',
        body: {
          'latitude': position.latitude,
          'longitude': position.longitude,
        },
      );

      if (response['success'] != true) {
        throw Exception(response['message'] ?? 'Unable to check in.');
      }

      if (!mounted) return;

      final ticketData = response['data']?['ticket'];

      widget.ticket
        ..status = ticketData?['status']?.toString() ?? 'On Site'
        ..checkedInAt = ticketData?['checked_in_at']?.toString() ??
            DateTime.now().toString();
      _status = widget.ticket.status;

      _showMessage(
        'Checked in at the site. You can start work now.',
        backgroundColor: const Color(0xFF20A46B),
      );

      widget.onSave(widget.ticket);
    } catch (e) {
      // e.g. "You are 850 m away from the customer location..."
      _showMessage(_errorText(e), backgroundColor: Colors.orange);
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  // ============================================================
  // CUSTOMER CONTACT (SRV-21)
  // ============================================================

  String _customerPhoneDigits() {
    return widget.ticket.customerPhone.replaceAll(RegExp(r'[^0-9]'), '');
  }

  Future<void> _callCustomer() async {
    final digits = _customerPhoneDigits();

    if (digits.isEmpty) {
      _showMessage('Customer phone number is not available.');
      return;
    }

    try {
      final opened = await launchUrl(Uri(scheme: 'tel', path: digits));

      if (!opened) {
        _showMessage('Unable to open the phone dialer.');
        return;
      }

      _logCustomerContact('call');
    } catch (e) {
      _showMessage('Unable to open the phone dialer: $e');
    }
  }

  Future<void> _whatsAppCustomer() async {
    var digits = _customerPhoneDigits();

    if (digits.isEmpty) {
      _showMessage('Customer phone number is not available.');
      return;
    }

    // Indian numbers: 10 digits (or 0 + 10 digits) get country code 91.
    if (digits.length == 11 && digits.startsWith('0')) {
      digits = digits.substring(1);
    }
    if (digits.length == 10) {
      digits = '91$digits';
    }

    try {
      final opened = await launchUrl(
        Uri.parse('https://wa.me/$digits'),
        mode: LaunchMode.externalApplication,
      );

      if (!opened) {
        _showMessage('Unable to open WhatsApp.');
        return;
      }

      _logCustomerContact('whatsapp');
    } catch (e) {
      _showMessage('Unable to open WhatsApp: $e');
    }
  }

  // Saves the contact in the ticket history. A failure here must not block the call.
  Future<void> _logCustomerContact(String channel) async {
    if (widget.ticket.backendId <= 0) return;

    try {
      await ApiService.post(
        'tickets/${widget.ticket.backendId}/contact',
        body: {'channel': channel},
      );
    } catch (e) {
      debugPrint('CONTACT LOG ERROR: $e');
    }
  }

  // ============================================================
  // ACCEPT / REJECT JOB (SRV-20)
  // ============================================================

  Future<void> _acceptTicket() async {
    if (isAdmin || _saving || _accepting) return;

    if (widget.ticket.backendId <= 0) {
      _showMessage('Invalid ticket database ID.');
      return;
    }

    setState(() => _accepting = true);

    try {
      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/accept',
      );

      if (response['success'] != true) {
        throw Exception(response['message'] ?? 'Unable to accept job.');
      }

      if (!mounted) return;

      final ticketData = response['data']?['ticket'];

      setState(() {
        widget.ticket
          ..status = ticketData?['status']?.toString() ?? 'Accepted'
          ..acceptedAt = ticketData?['accepted_at']?.toString() ??
              DateTime.now().toString();
        _status = widget.ticket.status;
      });

      _showMessage(
        'Job accepted. The customer has been informed.',
        backgroundColor: const Color(0xFF20A46B),
      );

      // onSave closes this sheet and reloads the job list.
      widget.onSave(widget.ticket);
    } catch (e) {
      _showMessage('Unable to accept job: $e');
    } finally {
      if (mounted) {
        setState(() => _accepting = false);
      }
    }
  }

  Future<void> _rejectTicket() async {
    if (isAdmin || _saving || _accepting) return;

    final reasonController = TextEditingController();

    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Reject this job?'),
          content: TextField(
            controller: reasonController,
            autofocus: true,
            maxLines: 3,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Reason',
              hintText: 'e.g. Not in my area today',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final text = reasonController.text.trim();
                if (text.length < 3) return;
                Navigator.of(dialogContext).pop(text);
              },
              child: const Text('Reject'),
            ),
          ],
        );
      },
    );

    reasonController.dispose();

    if (reason == null || !mounted) return;

    setState(() => _accepting = true);

    try {
      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/reject',
        body: {'reason': reason},
      );

      if (response['success'] != true) {
        throw Exception(response['message'] ?? 'Unable to reject job.');
      }

      if (!mounted) return;

      // The job goes back to the Service admin, so it leaves the job list of this engineer.
      widget.ticket
        ..status = 'Received'
        ..assignedTo = 'Unassigned'
        ..acceptedAt = '';

      _showMessage(
        'Job rejected. The admin will reassign it.',
        backgroundColor: navy,
      );

      // onSave closes this sheet and reloads the job list.
      widget.onSave(widget.ticket);
    } catch (e) {
      _showMessage('Unable to reject job: $e');
    } finally {
      if (mounted) {
        setState(() => _accepting = false);
      }
    }
  }

  // ============================================================
  // COMPLETION OTP, CLOSURE AND SERVICE REPORT (SRV-43 to SRV-47)
  // ============================================================

  String _lastOtpError = '';

  // Sends the OTP. Returns the server data, or null (with a message) on error.
  Future<Map<String, dynamic>?> _sendCompletionOtp(
      Map<String, dynamic> fields, {
        bool quiet = false,
      }) async {
    try {
      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/otp/send',
        body: fields,
      );

      if (response['success'] != true) {
        throw Exception(response['message'] ?? 'Unable to send the OTP.');
      }

      final data = response['data'];
      return data is Map<String, dynamic> ? data : <String, dynamic>{};
    } catch (e) {
      _lastOtpError = _errorText(e);
      if (!quiet) {
        _showMessage(_lastOtpError, backgroundColor: Colors.orange);
      }
      return null;
    }
  }

  Future<void> _openServiceReport() async {
    if (_openingReport) return;

    setState(() => _openingReport = true);

    try {
      final response = await ApiService.get(
        'tickets/${widget.ticket.backendId}/report',
      );

      final url = response['data']?['report_url']?.toString() ?? '';

      if (url.isEmpty) {
        throw Exception('Report link not received.');
      }

      widget.ticket.reportUrl = url;

      final opened = await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      );

      if (!opened) {
        _showMessage('Unable to open the report.');
      }
    } catch (e) {
      _showMessage('Unable to open the report: ${_errorText(e)}');
    } finally {
      if (mounted) {
        setState(() => _openingReport = false);
      }
    }
  }

  Future<void> _closeTicket() async {
    if (!isAdmin || _closing || widget.ticket.status != 'Resolved') return;

    final notesController = TextEditingController();

    final notes = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Close this ticket?'),
          content: TextField(
            controller: notesController,
            maxLines: 3,
            maxLength: 1000,
            decoration: const InputDecoration(
              labelText: 'Closure notes (optional)',
              hintText: 'e.g. Checked with customer, all fine',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(notesController.text.trim()),
              child: const Text('Close Ticket'),
            ),
          ],
        );
      },
    );

    notesController.dispose();

    if (notes == null || !mounted) return;

    setState(() => _closing = true);

    try {
      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/close',
        body: {if (notes.isNotEmpty) 'closure_notes': notes},
      );

      if (response['success'] != true) {
        throw Exception(response['message'] ?? 'Unable to close the ticket.');
      }

      if (!mounted) return;

      final ticketData = response['data']?['ticket'];

      setState(() {
        widget.ticket
          ..status = ticketData?['status']?.toString() ?? 'Closed'
          ..closedAt = ticketData?['closed_at']?.toString() ??
              DateTime.now().toString()
          ..closureNotes = notes;
        _status = widget.ticket.status;
      });

      _showMessage(
        'Ticket closed. The customer has been informed.',
        backgroundColor: const Color(0xFF20A46B),
      );

      widget.onSave(widget.ticket);
    } catch (e) {
      _showMessage('Unable to close the ticket: ${_errorText(e)}');
    } finally {
      if (mounted) {
        setState(() => _closing = false);
      }
    }
  }

  // ============================================================
  // REVISIT (SRV-49), REOPEN (SRV-48), FEEDBACK (SRV-46)
  // ============================================================

  Future<String?> _askReason(String title, String hint, String confirm) async {
    final controller = TextEditingController();

    final text = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          maxLength: 500,
          decoration: InputDecoration(
            labelText: 'Reason',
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
              final value = controller.text.trim();
              if (value.length < 5) return;
              Navigator.of(dialogContext).pop(value);
            },
            child: Text(confirm),
          ),
        ],
      ),
    );

    controller.dispose();
    return text;
  }

  Future<void> _requestRevisit() async {
    if (isAdmin || _visitAction) return;

    final reason = await _askReason(
      'Need another visit?',
      'e.g. Special part must be ordered',
      'Next',
    );
    if (reason == null || !mounted) return;

    // Optional suggested date for the next visit.
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 60)),
      helpText: 'Suggest next visit date (optional)',
    );
    if (!mounted) return;

    setState(() => _visitAction = true);

    try {
      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/revisit',
        body: {
          'reason': reason,
          if (date != null)
            'suggested_date':
            '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')} 10:00:00',
        },
      );

      if (response['success'] != true) {
        throw Exception(response['message'] ?? 'Unable to request a revisit.');
      }

      await _positionSubscription?.cancel();
      _positionSubscription = null;

      if (!mounted) return;

      setState(() {
        widget.ticket
          ..status = 'Revisit'
          ..acceptedAt = ''
          ..journeyStartedAt = ''
          ..checkedInAt = ''
          ..journeyDistanceKm = ''
          ..visitStartedAt = ''
          ..pausedAt = ''
          ..pauseReason = ''
          ..pausedMinutes = 0
          ..scheduledVisit = ''
          ..visitCount = widget.ticket.visitCount + 1;
        _status = widget.ticket.status;
      });

      _showMessage(
        'Revisit requested. The admin will schedule the next visit.',
        backgroundColor: navy,
      );

      widget.onSave(widget.ticket);
    } catch (e) {
      _showMessage('Unable to request a revisit: ${_errorText(e)}');
    } finally {
      if (mounted) setState(() => _visitAction = false);
    }
  }

  Future<void> _reopenTicket() async {
    if (!isAdmin || _visitAction) return;

    final reason = await _askReason(
      'Reopen this ticket?',
      'e.g. Customer called, lock jams again',
      'Reopen',
    );
    if (reason == null || !mounted) return;

    setState(() => _visitAction = true);

    try {
      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/reopen',
        body: {'reason': reason},
      );

      if (response['success'] != true) {
        throw Exception(response['message'] ?? 'Unable to reopen.');
      }

      if (!mounted) return;

      widget.ticket
        ..status = response['data']?['ticket']?['status']?.toString() ?? 'Assigned'
        ..reopenCount = widget.ticket.reopenCount + 1;
      _status = widget.ticket.status;

      _showMessage(
        'Ticket reopened. Schedule the next visit.',
        backgroundColor: navy,
      );

      widget.onSave(widget.ticket);
    } catch (e) {
      _showMessage('Unable to reopen: ${_errorText(e)}');
    } finally {
      if (mounted) setState(() => _visitAction = false);
    }
  }

  // ============================================================
  // AUTO ASSIGN (SRV-17, SRV-19) AND ESCALATION (SRV-50)
  // ============================================================

  Future<void> _autoAssign() async {
    if (!isAdmin || _autoAssigning) return;

    setState(() => _autoAssigning = true);

    try {
      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/auto-assign',
      );
      final data = response['data'];
      if (!mounted) return;

      final chosen = data?['assigned_to'];
      widget.ticket
        ..assignedTo = '${data?['ticket']?['assigned_to'] ?? widget.ticket.assignedTo}'
        ..status = data?['ticket']?['status']?.toString() ?? 'Assigned';
      _status = widget.ticket.status;

      _showMessage(
        'Assigned to ${chosen?['name'] ?? 'engineer'} (${chosen?['reason'] ?? ''}).',
        backgroundColor: const Color(0xFF20A46B),
      );

      widget.onSave(widget.ticket);
    } catch (e) {
      _showMessage(_errorText(e), backgroundColor: Colors.orange);
    } finally {
      if (mounted) setState(() => _autoAssigning = false);
    }
  }

  Future<void> _escalate() async {
    if (_visitAction) return;

    final note = await _askReason(
      'Escalate this ticket?',
      'e.g. Customer waiting for 2 days',
      'Escalate',
    );
    if (note == null || !mounted) return;

    setState(() => _visitAction = true);

    try {
      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/escalate',
        body: {'note': note},
      );
      if (!mounted) return;

      setState(() {
        widget.ticket.escalationLevel = int.tryParse(
          '${response['data']?['ticket']?['escalation_level']}',
        ) ??
            widget.ticket.escalationLevel + 1;
      });

      _showMessage('Escalated. Your seniors have been informed.', backgroundColor: navy);
    } catch (e) {
      _showMessage('Unable to escalate: ${_errorText(e)}');
    } finally {
      if (mounted) setState(() => _visitAction = false);
    }
  }

  // Admin records feedback taken on a phone call.
  Future<void> _recordFeedback() async {
    if (!isAdmin || _visitAction) return;

    final commentController = TextEditingController();
    var rating = 0;

    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Customer feedback'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(5, (index) {
                  return IconButton(
                    onPressed: () => setDialogState(() => rating = index + 1),
                    icon: Icon(
                      index < rating ? Icons.star_rounded : Icons.star_border_rounded,
                      color: Colors.amber,
                      size: 32,
                    ),
                  );
                }),
              ),
              TextField(
                controller: commentController,
                maxLines: 2,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'Comment (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: rating == 0
                  ? null
                  : () => Navigator.of(dialogContext).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    final comment = commentController.text.trim();
    commentController.dispose();

    if (result != true || !mounted) return;

    setState(() => _visitAction = true);

    try {
      await ApiService.post(
        'tickets/${widget.ticket.backendId}/feedback',
        body: {'rating': rating, if (comment.isNotEmpty) 'comment': comment},
      );

      if (!mounted) return;

      setState(() {
        widget.ticket
          ..feedbackRating = rating
          ..feedbackComment = comment;
      });

      _showMessage('Feedback saved.', backgroundColor: const Color(0xFF20A46B));
    } catch (e) {
      _showMessage('Unable to save feedback: ${_errorText(e)}');
    } finally {
      if (mounted) setState(() => _visitAction = false);
    }
  }

  // ============================================================
  // PAUSE / RESUME WORK (SRV-30)
  // ============================================================

  Future<void> _pauseWork() async {
    if (isAdmin || _saving || _pausing) return;

    if (widget.ticket.status != 'In Progress') {
      _showMessage('Only work that is in progress can be paused.');
      return;
    }

    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => const _PauseWorkDialog(reasons: _pauseReasons),
    );

    if (result == null || !mounted) return;

    setState(() => _pausing = true);

    try {
      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/pause',
        body: result,
      );

      if (response['success'] != true) {
        throw Exception(response['message'] ?? 'Unable to pause work.');
      }

      if (!mounted) return;

      final ticketData = response['data']?['ticket'];

      // GPS is not tracked while the work is paused.
      await _positionSubscription?.cancel();
      _positionSubscription = null;

      if (!mounted) return;

      setState(() {
        widget.ticket
          ..status = ticketData?['status']?.toString() ?? 'On Hold'
          ..pausedAt = ticketData?['paused_at']?.toString() ??
              DateTime.now().toString()
          ..pauseReason = result['reason'] ?? '';
        _status = widget.ticket.status;
      });

      _showMessage(
        'Work paused. The customer and admin have been informed.',
        backgroundColor: navy,
      );

      widget.onSave(widget.ticket);
    } catch (e) {
      _showMessage('Unable to pause work: ${_errorText(e)}');
    } finally {
      if (mounted) {
        setState(() => _pausing = false);
      }
    }
  }

  Future<void> _resumeWork() async {
    if (isAdmin || _saving || _pausing) return;

    if (widget.ticket.status != 'On Hold') {
      _showMessage('Work is not paused.');
      return;
    }

    setState(() => _pausing = true);

    try {
      final response = await ApiService.post(
        'tickets/${widget.ticket.backendId}/resume',
      );

      if (response['success'] != true) {
        throw Exception(response['message'] ?? 'Unable to resume work.');
      }

      if (!mounted) return;

      final ticketData = response['data']?['ticket'];

      setState(() {
        widget.ticket
          ..status = ticketData?['status']?.toString() ?? 'In Progress'
          ..pausedAt = ''
          ..pauseReason = ''
          ..pausedMinutes = int.tryParse(
              (ticketData?['paused_minutes'] ?? '').toString()) ??
              widget.ticket.pausedMinutes;
        _status = widget.ticket.status;
      });

      await _startTechnicianLiveTracking();

      _showMessage(
        'Work resumed.',
        backgroundColor: const Color(0xFF20A46B),
      );

      widget.onSave(widget.ticket);
    } catch (e) {
      _showMessage('Unable to resume work: ${_errorText(e)}');
    } finally {
      if (mounted) {
        setState(() => _pausing = false);
      }
    }
  }

  String _formatMinutes(int minutes) {
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0 ? '$hours h' : '$hours h $rest min';
  }

  // ============================================================
  // COMPLETE VISIT
  // ============================================================

  Future<void> _completeVisit() async {
    if (isAdmin || _saving || _scheduling || _completeDialogOpen) {
      return;
    }

    setState(() => _completeDialogOpen = true);

    try {
      final currentTechnicianId = await AuthService.getUserId();

      if (!mounted) return;

      debugPrint('========== COMPLETE VISIT VALIDATION ==========');
      debugPrint('Ticket Code: ${widget.ticket.id}');
      debugPrint('Assigned Technician ID: ${widget.ticket.assignedTo}');
      debugPrint('Logged In Technician ID: $currentTechnicianId');

      if (widget.ticket.assignedTo.trim() !=
          currentTechnicianId.trim()) {
        _showMessage(
          'Only the assigned technician can complete this visit.',
        );
        return;
      }

      if (widget.ticket.isCompleted) {
        _showMessage('This ticket is already resolved.');
        return;
      }

      if (widget.ticket.visitStartedAt.isEmpty) {
        _showMessage('Start the visit before completing it.');
        return;
      }

      if (widget.ticket.backendId <= 0) {
        _showMessage('Invalid ticket database ID.');
        return;
      }

      if (widget.ticket.status == 'On Hold') {
        _showMessage('Work is paused. Resume work before completing the visit.');
        return;
      }

      // Diagnosis and before/after photos are required (SRV-33, SRV-34).
      if (_diagnosisCategory.isEmpty) {
        _showMessage(
          'Select the diagnosis (problem type) before completing the visit.',
        );
        return;
      }

      if (!_photoTypes.values.contains('before') ||
          !_photoTypes.values.contains('after')) {
        _showMessage(
          'Add at least one Before photo and one After photo before completing the visit.',
        );
        return;
      }

      final resolution = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return _CompleteVisitDialog(
            initialResolution: widget.ticket.resolution,
          );
        },
      );

      if (!mounted) return;

      if (resolution == null) return;

      if (widget.ticket.visitStartedAt.isEmpty) {
        _showMessage('Start the visit before completing it.');
        return;
      }

      setState(() {
        _completeDialogOpen = false;
        _saving = true;
      });

      debugPrint('========== COMPLETE VISIT API START ==========');
      debugPrint('Ticket DB ID: ${widget.ticket.backendId}');
      debugPrint('Ticket Code: ${widget.ticket.id}');
      debugPrint('Technician ID: $currentTechnicianId');
      debugPrint('Resolution: $resolution');
      debugPrint('COMPLETE VISIT: Starting photo upload');

      await _uploadPendingPhotos();

      if (!mounted) return;

      debugPrint('COMPLETE VISIT: Photo upload completed');

      final completionFields = <String, dynamic>{
        'work_notes': _notesController.text.trim(),
        'resolution': resolution,
        'diagnosis_category': _diagnosisCategory,
        'root_cause': _rootCauseController.text.trim(),
      };

      // Photos / notes saved offline must reach the server before completion (SRV-57).
      await OfflineStore.flush();
      if (!mounted) return;

      // 1. Send the completion OTP to the customer (SRV-43).
      final otpInfo = await _sendCompletionOtp(completionFields);
      if (otpInfo == null || !mounted) return;

      // 2. Engineer enters the OTP from the customer (SRV-44).
      //    A wrong or expired OTP opens the dialog again.
      Map<String, dynamic>? response;

      while (response == null) {
        if (!mounted) return;

        final otpResult = await showDialog<Map<String, String>>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => _CompletionOtpDialog(
            channels: List<String>.from(
              (otpInfo['channels'] as List?) ?? const [],
            ),
            maskedPhone: (otpInfo['customer_phone_masked'] ?? '').toString(),
            expiresInMinutes:
            int.tryParse('${otpInfo['expires_in_minutes']}') ?? 10,
            onResend: () async {
              final again = await _sendCompletionOtp(
                completionFields,
                quiet: true,
              );
              return again == null
                  ? _lastOtpError
                  : 'A new OTP has been sent to the customer.';
            },
          ),
        );

        if (otpResult == null || !mounted) return;

        try {
          final attempt = await ApiService.post(
            'tickets/${widget.ticket.backendId}/visit/complete',
            body: {...completionFields, ...otpResult},
          );

          if (attempt['success'] != true) {
            throw Exception(
              attempt['message'] ?? 'Unable to complete service visit.',
            );
          }

          response = attempt;
        } catch (e) {
          final message = _errorText(e);

          // Wrong / expired OTP: let the engineer try again.
          if (message.contains('OTP') && mounted) {
            _showMessage(message, backgroundColor: Colors.orange);
            continue;
          }

          rethrow;
        }
      }

      debugPrint('COMPLETE VISIT API RESPONSE: $response');

      if (!mounted) return;

      final ticketData = response['data']?['ticket'];

      widget.ticket
        ..notes = _notesController.text.trim()
        ..resolution =
            ticketData?['resolution']?.toString() ?? resolution
        ..photoPaths = List<String>.from(_photoPaths)
        ..photoTypes = Map<String, String>.from(_photoTypes)
        ..diagnosisCategory = _diagnosisCategory
        ..rootCause = _rootCauseController.text.trim()
        ..visitCompletedAt =
            ticketData?['visit_completed_at']?.toString() ??
                DateTime.now().toString()
        ..otpVerified = ticketData?['otp_verified']?.toString() ?? ''
        ..otpSkipReason = ticketData?['otp_skip_reason']?.toString() ?? ''
        ..reportUrl = ticketData?['report_path']?.toString() ?? ''
        ..status = ticketData?['status']?.toString() ?? 'Resolved';

      _resolutionController.text = resolution;
      _status = widget.ticket.status;

      debugPrint('========== COMPLETE VISIT API SUCCESS ==========');
      debugPrint('Updated Status: ${widget.ticket.status}');
      debugPrint('Resolution: ${widget.ticket.resolution}');
      debugPrint('Visit Completed At: ${widget.ticket.visitCompletedAt}');

      widget.onSave(widget.ticket);
    } catch (e) {
      debugPrint('COMPLETE VISIT API ERROR: $e');

      _showMessage('Unable to complete visit: $e');
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _completeDialogOpen = false;
        });
      }
    }
  }

  // ============================================================
  // STATUS COLORS
  // ============================================================

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'resolved':
        return const Color(0xFF20A46B);
      case 'closed':
        return const Color(0xFF475569);
      case 'installation':
        return const Color(0xFF7C5CD6);
      case 'revisit':
        return const Color(0xFFB45309);
      case 'in progress':
        return const Color(0xFFE99A36);
      case 'assigned':
        return const Color(0xFF3976C8);
      case 'accepted':
        return const Color(0xFF16B8A6);
      case 'scheduled':
        return const Color(0xFF8066C8);
      case 'on the way':
        return const Color(0xFF2B8FD6);
      case 'on site':
        return const Color(0xFF0E9F8E);
      case 'on hold':
        return const Color(0xFFC2410C);
      case 'open':
        return const Color(0xFFE05252);
      default:
        return const Color(0xFF718096);
    }
  }

  Widget _badge(String text) {
    final color = _statusColor(text);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 8,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(
          color: color.withValues(alpha: 0.35),
        ),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontSize: 12,
        ),
      ),
    );
  }

  // ============================================================
  // READ ONLY FIELD
  // ============================================================

  Widget _readOnlyField(
      String label,
      String value,
      IconData icon,
      ) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: teal.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: teal, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  value.isEmpty ? 'Not provided' : value,
                  style: const TextStyle(
                    color: textColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // SERVICE VISIT SECTION
  // ============================================================

  Widget _serviceVisitSection() {
    final ticket = widget.ticket;
    final isResolved = ticket.isCompleted;
    final hasStarted = ticket.visitStartedAt.isNotEmpty;
    final isAccepted = ticket.acceptedAt.isNotEmpty;

    return _sectionCard(
      margin: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.calendar_month_rounded, color: teal),
              SizedBox(width: 10),
              Text(
                'Service Visit',
                style: TextStyle(
                  color: navy,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (ticket.isInstallation) ...[
            _readOnlyField(
              'Product',
              [
                ticket.productName,
                if (ticket.productModel.isNotEmpty) 'Model ${ticket.productModel}',
                if (ticket.quantity > 1) 'Qty ${ticket.quantity}',
              ].join(' · '),
              Icons.inventory_2_outlined,
            ),
            if (ticket.slotDate.isNotEmpty)
              _readOnlyField(
                'Customer Slot',
                '${ticket.slotDate}  ${ticket.slotWindow}',
                Icons.access_time_rounded,
              ),
            if (ticket.orderRef.isNotEmpty)
              _readOnlyField(
                'Order Ref',
                ticket.orderRef,
                Icons.receipt_long_outlined,
              ),
          ],
          _readOnlyField(
            'Scheduled Visit',
            ticket.scheduledVisit,
            Icons.event_outlined,
          ),
          if (ticket.journeyStartedAt.isNotEmpty)
            _readOnlyField(
              'Journey Started',
              ticket.journeyStartedAt,
              Icons.directions_car_outlined,
            ),
          if (ticket.checkedInAt.isNotEmpty)
            _readOnlyField(
              'Checked In At Site',
              ticket.checkedInAt,
              Icons.where_to_vote_outlined,
            ),
          if (ticket.journeyDistanceKm.isNotEmpty)
            _readOnlyField(
              'Journey Distance',
              '${ticket.journeyDistanceKm} km',
              Icons.route_outlined,
            ),
          if (ticket.visitStartedAt.isNotEmpty)
            _readOnlyField(
              'Work Started',
              ticket.visitStartedAt,
              Icons.play_circle_outline,
            ),
          if (ticket.status == 'On Hold' && ticket.pausedAt.isNotEmpty)
            _readOnlyField(
              'Paused Since',
              ticket.pausedAt,
              Icons.pause_circle_outline,
            ),
          if (ticket.pausedMinutes > 0)
            _readOnlyField(
              'Total Paused Time',
              _formatMinutes(ticket.pausedMinutes),
              Icons.timer_outlined,
            ),
          if (ticket.visitCompletedAt.isNotEmpty)
            _readOnlyField(
              'Visit Completed',
              ticket.visitCompletedAt,
              Icons.task_alt,
            ),
          if (ticket.isCompleted && ticket.otpVerified.isNotEmpty)
            _readOnlyField(
              'Customer Confirmation',
              ticket.otpVerified == '1'
                  ? 'Confirmed with completion OTP'
                  : 'Without OTP: ${ticket.otpSkipReason}',
              Icons.verified_user_outlined,
            ),
          if (ticket.closedAt.isNotEmpty)
            _readOnlyField(
              'Closed On',
              ticket.closureNotes.isEmpty
                  ? ticket.closedAt
                  : '${ticket.closedAt}\n${ticket.closureNotes}',
              Icons.lock_outline,
            ),
          if (ticket.visitCount > 1 || ticket.reopenCount > 0)
            _readOnlyField(
              'Visit',
              'Visit ${ticket.visitCount}'
                  '${ticket.reopenCount > 0 ? ' · reopened ${ticket.reopenCount} time(s)' : ''}',
              Icons.repeat_rounded,
            ),
          if (ticket.feedbackRating > 0)
            _readOnlyField(
              'Customer Feedback',
              '${'★' * ticket.feedbackRating}${'☆' * (5 - ticket.feedbackRating)}'
                  '${ticket.feedbackComment.isEmpty ? '' : '\n${ticket.feedbackComment}'}',
              Icons.star_outline_rounded,
            ),
          // No rescheduling once the engineer has left for the site.
          if (isAdmin &&
              !isResolved &&
              !const ['On The Way', 'On Site', 'In Progress', 'On Hold']
                  .contains(ticket.status))
            _outlinedButton(
              label: ticket.scheduledVisit.isEmpty
                  ? 'Schedule Visit'
                  : 'Reschedule Visit',
              icon: Icons.calendar_month_rounded,
              onPressed: (_saving || _scheduling) ? null : _scheduleVisit,
            ),
          // Engineer must accept or reject a newly assigned job (SRV-20).
          if (ticket.status == 'Revisit')
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF4E5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                isAdmin
                    ? 'Another visit is needed. Schedule it below.'
                    : 'Another visit is needed. Waiting for the admin to schedule it.',
                style: const TextStyle(
                  color: Color(0xFFB45309),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (!isAdmin &&
              !isResolved &&
              !hasStarted &&
              !isAccepted &&
              ticket.status != 'Revisit') ...[
            _primaryButton(
              label: 'Accept Job',
              icon: Icons.thumb_up_alt_outlined,
              onPressed:
              (_saving || _accepting) ? null : _acceptTicket,
              loading: _accepting,
              color: teal,
            ),
            const SizedBox(height: 10),
            _outlinedButton(
              label: 'Reject Job',
              icon: Icons.thumb_down_alt_outlined,
              onPressed:
              (_saving || _accepting) ? null : _rejectTicket,
            ),
          ],
          // Accepted -> Start Journey -> Check In -> Start Work (SRV-26, SRV-28)
          if (!isAdmin &&
              !isResolved &&
              !hasStarted &&
              isAccepted &&
              (ticket.status == 'Accepted' || ticket.status == 'Scheduled'))
            _primaryButton(
              label: 'Start Journey',
              icon: Icons.directions_car_rounded,
              onPressed: _saving ? null : _startJourney,
              loading: _saving,
              color: teal,
            ),
          if (!isAdmin && !isResolved && ticket.status == 'On The Way')
            _primaryButton(
              label: 'Check In at Site',
              icon: Icons.where_to_vote_rounded,
              onPressed: _saving ? null : _checkIn,
              loading: _saving,
              color: teal,
            ),
          if (!isAdmin && !isResolved && !hasStarted && ticket.status == 'On Site')
            _primaryButton(
              label: 'Start Work',
              icon: Icons.play_arrow_rounded,
              onPressed: _saving ? null : _startVisit,
              loading: _saving,
              color: teal,
            ),
          // Engineer cannot finish today: ask for another visit (SRV-49).
          if (!isAdmin &&
              const ['On Site', 'In Progress', 'On Hold'].contains(ticket.status)) ...[
            _outlinedButton(
              label: 'Need Another Visit',
              icon: Icons.event_repeat_rounded,
              onPressed: (_saving || _pausing || _visitAction)
                  ? null
                  : _requestRevisit,
            ),
            const SizedBox(height: 10),
          ],
          // Paused work: show the reason and a Resume button (SRV-30).
          if (ticket.status == 'On Hold') ...[
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF4E5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.pause_circle_filled, color: Color(0xFFC2410C)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      ticket.pauseReason.isEmpty
                          ? 'Work paused'
                          : 'Work paused: ${ticket.pauseReason}',
                      style: const TextStyle(
                        color: Color(0xFFC2410C),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (!isAdmin)
              _primaryButton(
                label: 'Resume Work',
                icon: Icons.play_arrow_rounded,
                onPressed: (_saving || _pausing) ? null : _resumeWork,
                loading: _pausing,
                color: teal,
              ),
          ],
          if (!isAdmin && !isResolved && hasStarted && ticket.status != 'On Hold') ...[
            _outlinedButton(
              label: 'Pause Work',
              icon: Icons.pause_rounded,
              onPressed: (_saving || _pausing || _completeDialogOpen)
                  ? null
                  : _pauseWork,
            ),
            const SizedBox(height: 10),
            _primaryButton(
              label: 'Complete Visit',
              icon: Icons.check_circle_outline_rounded,
              onPressed: (_saving || _pausing || _completeDialogOpen)
                  ? null
                  : _completeVisit,
              loading: _saving,
              color: teal,
            ),
          ],
          if (isResolved) ...[
            _outlinedButton(
              label: _openingReport ? 'Opening report...' : 'View Service Report',
              icon: Icons.picture_as_pdf_outlined,
              onPressed: _openingReport ? null : _openServiceReport,
            ),
            const SizedBox(height: 10),
          ],
          if (isAdmin && isResolved) ...[
            if (ticket.feedbackRating == 0)
              _outlinedButton(
                label: 'Record Customer Feedback',
                icon: Icons.star_outline_rounded,
                onPressed: _visitAction ? null : _recordFeedback,
              ),
            const SizedBox(height: 10),
            _outlinedButton(
              label: 'Reopen Ticket',
              icon: Icons.restart_alt_rounded,
              onPressed: _visitAction ? null : _reopenTicket,
            ),
            const SizedBox(height: 10),
          ],
          if (isAdmin && ticket.status == 'Resolved') ...[
            _primaryButton(
              label: 'Close Ticket',
              icon: Icons.lock_outline,
              onPressed: _closing ? null : _closeTicket,
              loading: _closing,
              color: navy,
            ),
            const SizedBox(height: 10),
          ],
          if (isResolved)
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: const Color(0xFFEAF8F0),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                children: [
                  Icon(Icons.check_circle, color: Color(0xFF20A46B)),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Service visit completed',
                      style: TextStyle(
                        color: Color(0xFF187A4B),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }



  Widget _liveDistanceCard() {
    final distance = _remainingDistanceKm;
    final duration = _remainingDurationMinutes;

    if (distance == null || duration == null) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFF4F7FB),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: borderColor),
        ),
        child: const Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: teal,
              ),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Calculating route distance and arrival time...',
                style: TextStyle(
                  color: textColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final distanceText = distance < 1
        ? '${(distance * 1000).round()} m'
        : '${distance.toStringAsFixed(1)} km';

    final minutes = duration.ceil();

    final timeText = minutes < 1
        ? 'Less than 1 min'
        : '$minutes min';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            Color(0xFF10213D),
            Color(0xFF1B4560),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(17),
        boxShadow: [
          BoxShadow(
            color: navy.withValues(alpha: 0.12),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: teal.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(13),
            ),
            child: const Icon(
              Icons.navigation_rounded,
              color: teal,
              size: 24,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Technician is on the way',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  'Distance remaining: $distanceText',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 13,
              vertical: 11,
            ),
            decoration: BoxDecoration(
              color: teal,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Text(
                  timeText,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const Text(
                  'ETA',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ============================================================
  // CUSTOMER LOCATION MAP
  // ============================================================

  // Opens Google Maps (app or browser) with directions to the customer (SRV-25).
  // Without a GPS pin, it searches the customer address instead.
  Future<void> _openNavigation(double? latitude, double? longitude) async {
    final Uri uri;

    if (latitude != null && longitude != null) {
      uri = Uri.parse(
        'https://www.google.com/maps/dir/?api=1'
            '&destination=$latitude,$longitude&travelmode=driving',
      );
    } else if (widget.ticket.property.trim().isNotEmpty) {
      uri = Uri.parse(
        'https://www.google.com/maps/search/?api=1'
            '&query=${Uri.encodeQueryComponent(widget.ticket.property.trim())}',
      );
    } else {
      _showMessage('Customer location or address is not available.');
      return;
    }

    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);

    if (!opened) {
      _showMessage('Unable to open Google Maps.');
    }
  }

  Widget _customerLocationMap() {
    final latitude = widget.ticket.latitude;
    final longitude = widget.ticket.longitude;

    debugPrint(
      'MAPTILER KEY LOADED: '
          '${dotenv.env['MAPTILER_API_KEY']?.isNotEmpty == true}',
    );

    final hasValidLocation = latitude != null &&
        longitude != null &&
        latitude.isFinite &&
        longitude.isFinite &&
        latitude >= -90 &&
        latitude <= 90 &&
        longitude >= -180 &&
        longitude <= 180;

    final technicianPosition = _technicianPosition;

    final customerPoint = hasValidLocation
        ? LatLng(latitude, longitude)
        : null;

    final technicianPoint = technicianPosition != null
        ? LatLng(
      technicianPosition.latitude,
      technicianPosition.longitude,
    )
        : null;

    final mapCenter = customerPoint != null && technicianPoint != null
        ? LatLng(
      (customerPoint.latitude + technicianPoint.latitude) / 2,
      (customerPoint.longitude + technicianPoint.longitude) / 2,
    )
        : customerPoint ??
        technicianPoint ??
        const LatLng(18.5204, 73.8567);

    return _sectionCard(
      margin: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.location_on_rounded, color: teal),
              SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Customer & Technician Location',
                  style: TextStyle(
                    color: navy,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          if (!hasValidLocation)
            Container(
              height: 150,
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor),
              ),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.location_off_outlined,
                    size: 36,
                    color: muted,
                  ),
                  SizedBox(height: 9),
                  Text(
                    'Customer location not available',
                    style: TextStyle(
                      color: muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                height: 280,
                width: double.infinity,
                child: FlutterMap(
                  key: ValueKey(technicianPoint != null),
                  options: MapOptions(
                    initialCenter: mapCenter,
                    initialZoom: technicianPoint != null ? 11 : 15,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                      'https://api.maptiler.com/maps/streets-v4/256/{z}/{x}/{y}.png?key={key}',
                      additionalOptions: {
                        'key': dotenv.env['MAPTILER_API_KEY'] ?? '',
                      },
                      userAgentPackageName:
                      'com.example.securis_service_app',
                    ),
                    // Route already travelled by the engineer (orange)
                    if (_travelledRoute.length > 1)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: _travelledRoute,
                            color: Colors.orange,
                            strokeWidth: 4,
                          ),
                        ],
                      ),
                    if (_routePoints.length > 1)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: _routePoints,
                            color: teal,
                            strokeWidth: 5,
                          ),
                        ],
                      ),
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: customerPoint!,
                          width: 45,
                          height: 45,
                          child: const Icon(
                            Icons.location_pin,
                            color: Colors.red,
                            size: 42,
                          ),
                        ),
                        if (technicianPoint != null)
                          Marker(
                            point: technicianPoint,
                            width: 45,
                            height: 45,
                            child: const Icon(
                              Icons.person_pin_circle,
                              color: Colors.blue,
                              size: 42,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          // Show Distance and ETA only on Technician App
          // Customer location and Technician GPS must be available.
          if (!isAdmin &&
              hasValidLocation &&
              technicianPoint != null)
            _liveDistanceCard(),
          const SizedBox(height: 14),
          Wrap(
            spacing: 18,
            runSpacing: 9,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.location_pin, color: Colors.red, size: 20),
                  SizedBox(width: 5),
                  Text(
                    'Customer',
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              if (technicianPoint != null)
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.person_pin_circle,
                      color: Colors.blue,
                      size: 20,
                    ),
                    SizedBox(width: 5),
                    Text(
                      'Technician',
                      style: TextStyle(
                        color: textColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              if (_travelledRoute.length > 1)
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.timeline,
                      color: Colors.orange,
                      size: 20,
                    ),
                    SizedBox(width: 5),
                    Text(
                      'Travelled route',
                      style: TextStyle(
                        color: textColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            '© MapTiler © OpenStreetMap contributors',
            style: TextStyle(fontSize: 11, color: muted),
          ),
          // Turn-by-turn navigation in Google Maps (SRV-25)
          const SizedBox(height: 12),
          _outlinedButton(
            label: 'Navigate in Google Maps',
            icon: Icons.navigation_outlined,
            onPressed: () => _openNavigation(
              hasValidLocation ? latitude : null,
              hasValidLocation ? longitude : null,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _saveTechnicianLocation(Position position) async {
    final body = <String, dynamic>{
      'ticket_id': widget.ticket.backendId,
      'latitude': position.latitude,
      'longitude': position.longitude,
      'accuracy': position.accuracy,
    };

    try {
      final response = await ApiService.post(
        'technician-location/update',
        body: body,
      );

      debugPrint('LOCATION SAVED TO DATABASE: $response');
    } catch (e) {
      debugPrint('LOCATION API ERROR: $e');

      // No internet: keep the point on the phone and send it later (SRV-57).
      if (OfflineStore.isNetworkError(e)) {
        await OfflineStore.enqueueLocation(body, widget.ticket.status);
      }
    }
  }

  // ============================================================
  // LIVE TECHNICIAN TRACKING
  // ============================================================

  Future<void> _startTechnicianLiveTracking() async {
    try {
      if (!mounted) return;

      debugPrint('========== LIVE GPS START ==========');

      final serviceEnabled =
      await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        debugPrint('GPS SERVICE DISABLED');
        _showMessage('Please enable GPS on your phone.');
        return;
      }

      LocationPermission permission =
      await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        debugPrint('LOCATION PERMISSION DENIED');
        _showMessage('Location permission is required.');
        return;
      }

      await _positionSubscription?.cancel();

      const LocationSettings settings = LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      );

      _positionSubscription = Geolocator.getPositionStream(
        locationSettings: settings,
      ).listen(
            (Position position) {
          if (!mounted) return;

          debugPrint(
            'LIVE TECHNICIAN LOCATION: '
                '${position.latitude}, ${position.longitude}',
          );

          setState(() {
            _technicianPosition = position;

          });
          _saveTechnicianLocation(position);
          _loadTechnicianRoute(
            LatLng(position.latitude, position.longitude),
          );
        },
        onError: (error) {
          debugPrint('LIVE GPS STREAM ERROR: $error');
        },
      );

      debugPrint('TECHNICIAN LIVE TRACKING STARTED');
    } catch (e) {
      debugPrint('LIVE TRACKING FAILED: $e');

      _showMessage('Unable to start live tracking: $e');
    }
  }

  // ============================================================
  // ROAD ROUTE
  // ============================================================

  Future<void> _loadTechnicianRoute(LatLng technicianPoint) async {
    final latitude = widget.ticket.latitude;
    final longitude = widget.ticket.longitude;

    if (latitude == null || longitude == null) {
      debugPrint('ROUTE ERROR: Customer location not available.');
      return;
    }

    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      debugPrint('ROUTE ERROR: Invalid customer coordinates.');
      return;
    }
    if (_routeLoading) {
      _pendingRoutePoint = technicianPoint;
      debugPrint('ROUTE: Latest location queued.');
      return;
    }

    _routeLoading = true;

    LatLng? currentPoint = technicianPoint;

    try {
      while (currentPoint != null && mounted) {
        _pendingRoutePoint = null;

        debugPrint('========== ROAD ROUTE API START ==========');
        debugPrint(
          'TECHNICIAN: ${currentPoint.latitude}, ${currentPoint.longitude}',
        );
        debugPrint('CUSTOMER: $latitude, $longitude');

        final url = Uri.parse(
          'https://router.project-osrm.org/route/v1/driving/'
              '${currentPoint.longitude},${currentPoint.latitude};'
              '$longitude,$latitude'
              '?overview=full&geometries=geojson',
        );

        final response = await http.get(url).timeout(
          const Duration(seconds: 20),
        );

        debugPrint('ROUTE API STATUS: ${response.statusCode}');

        if (response.statusCode != 200) {
          throw Exception('Route API failed: ${response.statusCode}');
        }

        final responseData = jsonDecode(response.body);

        if (responseData['code'] != 'Ok') {
          throw Exception('No road route found.');
        }

        final routes = responseData['routes'];

        if (routes == null || routes.isEmpty) {
          throw Exception('Route data is empty.');
        }

        final route = routes[0];

        // OSRM distance meters
        final distanceMeters = (route['distance'] as num).toDouble();

        // OSRM duration seconds
        final durationSeconds = (route['duration'] as num).toDouble();

        final distanceKm = distanceMeters / 1000;
        final durationMinutes = durationSeconds / 60;

        final coordinates =
        route['geometry']['coordinates'] as List;

        final points = coordinates.map<LatLng>((coordinate) {
          return LatLng(
            (coordinate[1] as num).toDouble(),
            (coordinate[0] as num).toDouble(),
          );
        }).toList();

        if (!mounted) return;

        setState(() {
          _routePoints = points;
          _remainingDistanceKm = distanceKm;
          _remainingDurationMinutes = durationMinutes;
        });

        debugPrint('========== ROAD ROUTE SUCCESS ==========');
        debugPrint('REMAINING DISTANCE: ${distanceKm.toStringAsFixed(2)} KM');
        debugPrint(
          'ESTIMATED TIME: ${durationMinutes.toStringAsFixed(1)} MINUTES',
        );
        debugPrint('ROUTE POINTS: ${points.length}');
        currentPoint = _pendingRoutePoint;
      }
    } catch (e) {
      debugPrint('ROAD ROUTE ERROR: $e');
    } finally {
      _routeLoading = false;
      final pendingPoint = _pendingRoutePoint;
      _pendingRoutePoint = null;

      if (mounted && pendingPoint != null) {
        _loadTechnicianRoute(pendingPoint);
      }
    }
  }

  // ============================================================
  // BUILD SCREEN
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final ticket = widget.ticket;

    return Theme(
      data: Theme.of(context).copyWith(
        scaffoldBackgroundColor: background,
        colorScheme: Theme.of(context).colorScheme.copyWith(
          primary: teal,
          secondary: teal,
          surface: Colors.white,
        ),
      ),
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: navy,
          foregroundColor: Colors.white,
          elevation: 0,
          toolbarHeight: 68,
          titleSpacing: 18,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ticket Details',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                ticket.id,
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.white.withValues(alpha: 0.72),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
            children: [
              // Ticket header
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [navyDark, navy, Color(0xFF24516D)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: navy.withValues(alpha: 0.16),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'REPAIR REQUEST',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              letterSpacing: 1.3,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const Spacer(),
                        Icon(
                          Icons.build_circle_outlined,
                          color: Colors.white.withValues(alpha: 0.75),
                          size: 25,
                        ),
                      ],
                    ),
                    const SizedBox(height: 15),
                    Text(
                      ticket.issue,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        height: 1.3,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (ticket.isInstallation) _badge('Installation'),
                        _badge(ticket.priority),
                        _badge(_status),
                      ],
                    ),
                  ],
                ),
              ),

              // Customer details
              _sectionTitle('Customer Details', Icons.person_outline_rounded),
              _sectionCard(
                child: Column(
                  children: [
                    _readOnlyField(
                      'Customer',
                      ticket.customer,
                      Icons.person_outline,
                    ),
                    _readOnlyField(
                      'Phone',
                      ticket.customerPhone,
                      Icons.phone_outlined,
                    ),
                    // Call / WhatsApp the customer (SRV-21)
                    if (ticket.customerPhone.trim().isNotEmpty) ...[
                      Row(
                        children: [
                          Expanded(
                            child: _outlinedButton(
                              label: 'Call',
                              icon: Icons.call_outlined,
                              onPressed: _callCustomer,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _outlinedButton(
                              label: 'WhatsApp',
                              icon: Icons.chat_outlined,
                              onPressed: _whatsAppCustomer,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                    _readOnlyField(
                      'Property',
                      ticket.property,
                      Icons.location_on_outlined,
                    ),
                    _readOnlyField(
                      'Created',
                      ticket.created,
                      Icons.calendar_today_outlined,
                    ),
                    _readOnlyField(
                      'Problem Description',
                      ticket.description,
                      Icons.description_outlined,
                    ),
                  ],
                ),
              ),

              _customerLocationMap(),

              // Assignment
              _sectionTitle(
                'Assignment',
                Icons.assignment_ind_outlined,
              ),
              _sectionCard(
                child: isAdmin
                    ? DropdownButtonFormField<String>(
                  initialValue: widget.technicianNames.contains(_assignedTo)
                      ? _assignedTo
                      : 'Unassigned',
                  isExpanded: true,
                  decoration: _inputDecoration(
                    label: 'Assign Technician',
                    icon: Icons.engineering_outlined,
                  ),
                  items: [
                    'Unassigned',
                    ...widget.technicianNames.where(
                          (name) => name != 'Unassigned',
                    ),
                  ].map((name) {
                    return DropdownMenuItem<String>(
                      value: name,
                      child: Text(
                        name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (_saving ||
                      widget.ticket.status == 'On The Way' ||
                      widget.ticket.status == 'On Site' ||
                      widget.ticket.status == 'In Progress' ||
                      widget.ticket.status == 'On Hold' ||
                      widget.ticket.isCompleted)
                      ? null
                      : (value) {
                    if (value == null) return;

                    if (value == 'Unassigned' &&
                        widget.ticket.assignedTo !=
                            'Unassigned' &&
                        widget.ticket.assignedTo.isNotEmpty) {
                      _showMessage(
                        'Unassign is not supported by the current backend API.',
                        backgroundColor: Colors.orange,
                      );
                      return;
                    }

                    setState(() {
                      _assignedTo = value;

                      if (value != 'Unassigned' &&
                          _status == 'Open') {
                        _status = 'Assigned';
                      } else if (value == 'Unassigned' &&
                          _status == 'Assigned') {
                        _status = 'Open';
                      }
                    });
                  },
                )
                    : _readOnlyField(
                  'Assigned Technician',
                  ticket.assignedTo,
                  Icons.engineering_outlined,
                ),
              ),

              // Auto assignment by area, skill and workload (SRV-17, SRV-19)
              if (isAdmin &&
                  const ['Received', 'Assigned', 'Accepted', 'Scheduled', 'Revisit']
                      .contains(widget.ticket.status)) ...[
                const SizedBox(height: 10),
                _outlinedButton(
                  label: _autoAssigning
                      ? 'Finding engineer...'
                      : 'Auto Assign Best Engineer',
                  icon: Icons.auto_awesome_outlined,
                  onPressed: _autoAssigning ? null : _autoAssign,
                ),
              ],

              // SLA and escalation (SRV-50, SRV-51)
              if (widget.ticket.slaDueAt.isNotEmpty &&
                  !widget.ticket.isCompleted &&
                  widget.ticket.status != 'Cancelled') ...[
                _sectionTitle('SLA', Icons.timer_outlined),
                _sectionCard(
                  child: Column(
                    children: [
                      _readOnlyField(
                        widget.ticket.slaBreached
                            ? 'SLA Breached (was due, UTC)'
                            : 'Resolve By (UTC)',
                        widget.ticket.slaDueAt,
                        widget.ticket.slaBreached
                            ? Icons.error_outline_rounded
                            : Icons.timer_outlined,
                      ),
                      if (widget.ticket.escalationLevel > 0)
                        _readOnlyField(
                          'Escalation',
                          'Level ${widget.ticket.escalationLevel}',
                          Icons.priority_high_rounded,
                        ),
                      _outlinedButton(
                        label: 'Escalate',
                        icon: Icons.campaign_outlined,
                        onPressed: _visitAction ? null : _escalate,
                      ),
                    ],
                  ),
                ),
              ],

              // Service visit
              _sectionTitle(
                'Service Visit',
                Icons.calendar_month_outlined,
              ),
              _serviceVisitSection(),

              // Work status
              _sectionTitle(
                'Work Status',
                Icons.track_changes_rounded,
              ),
              _sectionCard(
                child: isAdmin &&
                    (widget.ticket.status == 'Open' ||
                        widget.ticket.status == 'Assigned')
                    ? DropdownButtonFormField<String>(
                  initialValue: _status == 'Assigned' ? 'Assigned' : 'Open',
                  isExpanded: true,
                  decoration: _inputDecoration(
                    label: 'Update Status',
                    icon: Icons.flag_outlined,
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'Open',
                      child: Text('Open'),
                    ),
                    DropdownMenuItem(
                      value: 'Assigned',
                      child: Text('Assigned'),
                    ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) {
                    if (value == null) return;

                    if (value == 'Assigned' &&
                        (_assignedTo == 'Unassigned' ||
                            _assignedTo.isEmpty)) {
                      _showMessage(
                        'Assign a technician before setting status to Assigned.',
                        backgroundColor: Colors.orange,
                      );
                      return;
                    }

                    if (value == 'Open' &&
                        _assignedTo != 'Unassigned' &&
                        _assignedTo.isNotEmpty) {
                      _showMessage(
                        'Unassign is not supported by the current backend API.',
                        backgroundColor: Colors.orange,
                      );
                      return;
                    }

                    setState(() {
                      _status = value;
                    });
                  },
                )
                    : _readOnlyField(
                  'Current Status',
                  _status,
                  Icons.track_changes,
                ),
              ),

              // Checklist (SRV-31, SRV-32)
              if (widget.ticket.backendId > 0) ...[
                _sectionTitle(
                  widget.ticket.isInstallation
                      ? 'Installation Checklist'
                      : 'Inspection Checklist',
                  Icons.checklist_rounded,
                ),
                ChecklistSection(
                  key: ValueKey('checklist-$_canEditSiteWork'),
                  ticketId: widget.ticket.backendId,
                  editable: _canEditSiteWork,
                ),

                // Serial number and warranty (SRV-36, SRV-37)
                _sectionTitle(
                  'Product & Warranty',
                  Icons.verified_outlined,
                ),
                SerialWarrantySection(
                  key: ValueKey('serial-${widget.ticket.serialNumber}'),
                  ticketId: widget.ticket.backendId,
                  isInstallation: widget.ticket.isInstallation,
                  initialSerial: widget.ticket.serialNumber,
                  productModel: widget.ticket.productModel,
                  editable: _canEditSiteWork,
                  onSaved: (serial) => widget.ticket.serialNumber = serial,
                ),

                // Spares (SRV-38 to SRV-40)
                _sectionTitle('Spares', Icons.handyman_outlined),
                SparesSection(
                  key: ValueKey('spares-$_canEditSiteWork'),
                  ticketId: widget.ticket.backendId,
                  isAdmin: isAdmin,
                  editable: _canEditSiteWork,
                ),

                // Videos and documents (SRV-35)
                _sectionTitle('Videos & Documents', Icons.video_library_outlined),
                AttachmentsSection(
                  key: ValueKey('attachments-$_canEditSiteWork'),
                  ticketId: widget.ticket.backendId,
                  canUpload: _canEditSiteWork,
                ),

                // Paid estimate (SRV-41)
                _sectionTitle('Estimate', Icons.request_quote_outlined),
                EstimateSection(
                  key: ValueKey('estimate-$_canEditSiteWork'),
                  ticketId: widget.ticket.backendId,
                  isAdmin: isAdmin,
                  editable: _canEditSiteWork,
                ),

                // Product replacement (SRV-42)
                _sectionTitle('Replacement', Icons.swap_horiz_rounded),
                ReplacementSection(
                  key: ValueKey('replacement-$_canEditSiteWork'),
                  ticketId: widget.ticket.backendId,
                  isAdmin: isAdmin,
                  editable: _canEditSiteWork,
                  onSerialChanged: (serial) =>
                      setState(() => widget.ticket.serialNumber = serial),
                ),
              ],

              // Work notes
              // Diagnosis (SRV-33)
              _sectionTitle('Diagnosis', Icons.manage_search_rounded),
              _sectionCard(
                child: Column(
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: _diagnosisCategory.isEmpty
                          ? null
                          : _diagnosisCategory,
                      isExpanded: true,
                      decoration: _inputDecoration(
                        label: 'Problem Type',
                        icon: Icons.category_outlined,
                      ),
                      items: [
                        ..._diagnosisCategories,
                        if (_diagnosisCategory.isNotEmpty &&
                            !_diagnosisCategories.contains(_diagnosisCategory))
                          _diagnosisCategory,
                      ].map((category) {
                        return DropdownMenuItem<String>(
                          value: category,
                          child: Text(
                            category,
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: (isAdmin ||
                          _saving ||
                          ticket.isCompleted)
                          ? null
                          : (value) {
                        if (value == null) return;
                        setState(() => _diagnosisCategory = value);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _rootCauseController,
                      maxLines: 3,
                      maxLength: 1000,
                      enabled: !isAdmin &&
                          !_saving &&
                          !ticket.isCompleted,
                      decoration: _inputDecoration(
                        label: 'Root Cause',
                        hint: 'What caused the problem?',
                        icon: Icons.search_rounded,
                        alignLabelWithHint: true,
                      ),
                    ),
                  ],
                ),
              ),

              _sectionTitle('Visit Notes', Icons.edit_note_rounded),
              TextFormField(
                controller: _notesController,
                maxLines: 4,
                enabled: !_saving,
                decoration: _inputDecoration(
                  label: 'Work Notes',
                  hint:
                  'Enter inspection details, work performed, or observations...',
                  icon: Icons.notes_rounded,
                  alignLabelWithHint: true,
                ),
              ),

              // Photos
              _sectionTitle(
                'Work Photos',
                Icons.photo_library_outlined,
              ),
              _sectionCard(
                child: Column(
                  children: [
                    // Before / after photos (SRV-34)
                    Row(
                      children: [
                        Expanded(
                          child: _outlinedButton(
                            label: 'Before Photos',
                            icon: Icons.add_a_photo_outlined,
                            onPressed: (_saving || _scheduling)
                                ? null
                                : () => _pickPhotos('before'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _outlinedButton(
                            label: 'After Photos',
                            icon: Icons.add_a_photo_outlined,
                            onPressed: (_saving || _scheduling)
                                ? null
                                : () => _pickPhotos('after'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'At least one Before photo and one After photo are needed to complete the visit.',
                      style: TextStyle(color: muted, fontSize: 11),
                    ),
                    if (_photoPaths.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _photoPaths.length,
                        gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                        itemBuilder: (context, index) {
                          final path = _photoPaths[index];
                          final isRemote = path.startsWith('http://') ||
                              path.startsWith('https://');

                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: isRemote
                                    ? Image.network(
                                  path,
                                  fit: BoxFit.cover,
                                  errorBuilder:
                                      (context, error, stackTrace) {
                                    return Container(
                                      color: background,
                                      child: const Icon(
                                        Icons.broken_image_outlined,
                                        color: muted,
                                      ),
                                    );
                                  },
                                )
                                    : Image.file(
                                  File(path),
                                  fit: BoxFit.cover,
                                  errorBuilder:
                                      (context, error, stackTrace) {
                                    return Container(
                                      color: background,
                                      child: const Icon(
                                        Icons.broken_image_outlined,
                                        color: muted,
                                      ),
                                    );
                                  },
                                ),
                              ),
                              // Before / After label on the photo
                              Positioned(
                                left: 4,
                                bottom: 4,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: (_photoTypes[path] == 'before'
                                        ? Colors.orange
                                        : _photoTypes[path] == 'after'
                                        ? const Color(0xFF20A46B)
                                        : navy)
                                        .withValues(alpha: 0.85),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    _photoTypes[path] == 'before'
                                        ? 'Before'
                                        : _photoTypes[path] == 'after'
                                        ? 'After'
                                        : 'Other',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: 3,
                                right: 3,
                                child: IconButton(
                                  onPressed: _saving
                                      ? null
                                      : () => _removePhoto(index),
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    color: Colors.white,
                                    size: 18,
                                  ),
                                  style: IconButton.styleFrom(
                                    backgroundColor: navy.withValues(
                                      alpha: 0.75,
                                    ),
                                    minimumSize: const Size(30, 30),
                                    maximumSize: const Size(30, 30),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),

              // Resolution
              _sectionTitle('Resolution', Icons.task_alt_rounded),
              TextFormField(
                controller: _resolutionController,
                maxLines: 4,
                enabled: !_saving,
                decoration: _inputDecoration(
                  label: 'Resolution Details',
                  hint: 'Explain how the issue was fixed...',
                  icon: Icons.check_circle_outline,
                  alignLabelWithHint: true,
                ),
                validator: (value) {
                  if (_status == 'Resolved' &&
                      (value == null || value.trim().isEmpty)) {
                    return 'Resolution is required to resolve the ticket';
                  }
                  return null;
                },
              ),

              const SizedBox(height: 26),

              _primaryButton(
                label: 'Save Work Details',
                icon: Icons.save_outlined,
                onPressed: _saving ? null : _saveWork,
                loading: _saving,
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// COMPLETE VISIT DIALOG
// ============================================================

class _CompleteVisitDialog extends StatefulWidget {
  const _CompleteVisitDialog({
    required this.initialResolution,
  });

  final String initialResolution;

  @override
  State<_CompleteVisitDialog> createState() =>
      _CompleteVisitDialogState();
}

class _CompleteVisitDialogState extends State<_CompleteVisitDialog> {
  static const Color navy = Color(0xFF172B4D);
  static const Color teal = Color(0xFF16B8A6);

  late final TextEditingController _resolutionController;

  @override
  void initState() {
    super.initState();

    _resolutionController = TextEditingController(
      text: widget.initialResolution,
    );
  }

  @override
  void dispose() {
    _resolutionController.dispose();
    super.dispose();
  }

  void _complete() {
    final resolution = _resolutionController.text.trim();

    if (resolution.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter resolution details.'),
        ),
      );
      return;
    }

    Navigator.of(context).pop(resolution);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
      ),
      title: const Row(
        children: [
          Icon(Icons.task_alt_rounded, color: teal),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Complete Service Visit',
              style: TextStyle(
                color: navy,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
      content: TextField(
        controller: _resolutionController,
        maxLines: 4,
        decoration: InputDecoration(
          labelText: 'Resolution details',
          hintText: 'Describe the work completed...',
          filled: true,
          fillColor: const Color(0xFFF4F7FB),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(
              color: Color(0xFFE7ECF3),
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: const BorderSide(
              color: teal,
              width: 1.5,
            ),
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: const Text(
            'Cancel',
            style: TextStyle(
              color: Color(0xFF8491A5),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        ElevatedButton(
          onPressed: _complete,
          style: ElevatedButton.styleFrom(
            backgroundColor: teal,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(11),
            ),
          ),
          child: const Text(
            'Complete',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

// ============================================================
// PAUSE WORK DIALOG (SRV-30)
// Returns {'reason': ..., 'note': ...} or null when cancelled.
// ============================================================

class _PauseWorkDialog extends StatefulWidget {
  const _PauseWorkDialog({required this.reasons});

  final List<String> reasons;

  @override
  State<_PauseWorkDialog> createState() => _PauseWorkDialogState();
}

class _PauseWorkDialogState extends State<_PauseWorkDialog> {
  static const Color navy = Color(0xFF172B4D);
  static const Color teal = Color(0xFF16B8A6);

  final TextEditingController _noteController = TextEditingController();
  String _reason = '';
  String _error = '';

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  void _submit() {
    final note = _noteController.text.trim();

    if (_reason.isEmpty) {
      setState(() => _error = 'Select a reason.');
      return;
    }

    if (_reason == 'Other' && note.length < 3) {
      setState(() => _error = 'Write the reason when you select Other.');
      return;
    }

    Navigator.of(context).pop(<String, String>{
      'reason': _reason,
      if (note.isNotEmpty) 'note': note,
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      title: const Text(
        'Pause work',
        style: TextStyle(color: navy, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Why are you pausing?',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: widget.reasons.map((reason) {
                return ChoiceChip(
                  label: Text(reason),
                  selected: _reason == reason,
                  selectedColor: teal.withValues(alpha: 0.20),
                  onSelected: (_) => setState(() {
                    _reason = reason;
                    _error = '';
                  }),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _noteController,
              maxLines: 2,
              maxLength: 500,
              decoration: InputDecoration(
                labelText:
                _reason == 'Other' ? 'Reason (required)' : 'Note (optional)',
                hintText: 'e.g. Motor not available in the van',
                border: const OutlineInputBorder(),
              ),
            ),
            if (_error.isNotEmpty)
              Text(
                _error,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: teal,
            foregroundColor: Colors.white,
          ),
          child: const Text('Pause'),
        ),
      ],
    );
  }
}

// ============================================================
// COMPLETION OTP DIALOG (SRV-44)
// Returns {'otp': '1234'} or {'otp_skip_reason': '...'}; null = cancelled.
// ============================================================

class _CompletionOtpDialog extends StatefulWidget {
  const _CompletionOtpDialog({
    required this.channels,
    required this.maskedPhone,
    required this.expiresInMinutes,
    required this.onResend,
  });

  final List<String> channels;
  final String maskedPhone;
  final int expiresInMinutes;

  // Sends a new OTP and returns the message to show.
  final Future<String> Function() onResend;

  @override
  State<_CompletionOtpDialog> createState() => _CompletionOtpDialogState();
}

class _CompletionOtpDialogState extends State<_CompletionOtpDialog> {
  static const Color navy = Color(0xFF172B4D);
  static const Color teal = Color(0xFF16B8A6);
  static const Color muted = Color(0xFF8491A5);

  final TextEditingController _otpController = TextEditingController();
  final TextEditingController _reasonController = TextEditingController();

  late bool _withoutOtp;
  bool _resending = false;
  String _info = '';
  String _error = '';

  @override
  void initState() {
    super.initState();
    // No app and no SMS: the customer cannot receive an OTP.
    _withoutOtp = widget.channels.isEmpty;
  }

  @override
  void dispose() {
    _otpController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  String get _sentTo {
    final parts = <String>[
      if (widget.channels.contains('app')) 'Customer App',
      if (widget.channels.contains('sms'))
        widget.maskedPhone.isEmpty ? 'SMS' : 'SMS ${widget.maskedPhone}',
    ];
    return parts.join(' and ');
  }

  Future<void> _resend() async {
    setState(() {
      _resending = true;
      _info = '';
      _error = '';
    });

    final message = await widget.onResend();

    if (!mounted) return;

    setState(() {
      _resending = false;
      _info = message;
    });
  }

  void _submit() {
    if (_withoutOtp) {
      final reason = _reasonController.text.trim();

      if (reason.length < 5) {
        setState(() => _error = 'Write why the OTP could not be used.');
        return;
      }

      Navigator.of(context).pop(<String, String>{'otp_skip_reason': reason});
      return;
    }

    final otp = _otpController.text.trim();

    if (!RegExp(r'^\d{4}$').hasMatch(otp)) {
      setState(() => _error = 'Enter the 4-digit OTP.');
      return;
    }

    Navigator.of(context).pop(<String, String>{'otp': otp});
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      title: const Text(
        'Customer confirmation',
        style: TextStyle(color: navy, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!_withoutOtp) ...[
              Text(
                'A 4-digit OTP was sent to the customer ($_sentTo). '
                    'Ask the customer for it. It is valid for '
                    '${widget.expiresInMinutes} minutes.',
                style: const TextStyle(color: muted, height: 1.4),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _otpController,
                autofocus: true,
                keyboardType: TextInputType.number,
                maxLength: 4,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 24,
                  letterSpacing: 12,
                  fontWeight: FontWeight.w800,
                ),
                decoration: const InputDecoration(
                  hintText: '----',
                  border: OutlineInputBorder(),
                ),
              ),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: _resending ? null : _resend,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(_resending ? 'Sending...' : 'Resend OTP'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => setState(() {
                      _withoutOtp = true;
                      _error = '';
                    }),
                    child: const Text('No OTP?'),
                  ),
                ],
              ),
            ] else ...[
              Text(
                widget.channels.isEmpty
                    ? 'This customer has no Customer App or SMS, so an OTP '
                    'cannot be sent. Write the reason; the admin will be informed.'
                    : 'Complete without OTP only if the customer cannot get it. '
                    'The admin will be informed.',
                style: const TextStyle(color: muted, height: 1.4),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _reasonController,
                maxLines: 2,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Reason',
                  hintText: 'e.g. Customer phone is switched off',
                  border: OutlineInputBorder(),
                ),
              ),
              if (widget.channels.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    _withoutOtp = false;
                    _error = '';
                  }),
                  child: const Text('Use OTP instead'),
                ),
            ],
            if (_info.isNotEmpty)
              Text(_info, style: const TextStyle(color: teal, fontSize: 12)),
            if (_error.isNotEmpty)
              Text(
                _error,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: teal,
            foregroundColor: Colors.white,
          ),
          child: Text(_withoutOtp ? 'Complete' : 'Verify & Complete'),
        ),
      ],
    );
  }
}
