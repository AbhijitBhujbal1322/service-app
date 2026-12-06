
class RepairTicket {
  RepairTicket({
    required this.id,
    required this.backendId,
    required this.customer,
    this.customerPhone = '',
    required this.property,
    required this.issue,
    required this.priority,
    required this.status,
    required this.assignedTo,
    required this.created,
    required this.description,
    this.notes = '',
    this.resolution = '',
    this.photoPaths = const [],
    this.scheduledVisit = '',
    this.visitStartedAt = '',
    this.visitCompletedAt = '',
    this.acceptedAt = '',
    this.journeyStartedAt = '',
    this.checkedInAt = '',
    this.journeyDistanceKm = '',
    Map<String, String>? photoTypes,
    this.diagnosisCategory = '',
    this.rootCause = '',
    this.pausedAt = '',
    this.pauseReason = '',
    this.pausedMinutes = 0,
    this.otpVerified = '',
    this.otpSkipReason = '',
    this.closedAt = '',
    this.closureNotes = '',
    this.reportUrl = '',
    this.ticketType = 'Repair',
    this.orderRef = '',
    this.productName = '',
    this.productModel = '',
    this.quantity = 1,
    this.slotDate = '',
    this.slotWindow = '',
    this.serialNumber = '',
    this.feedbackRating = 0,
    this.feedbackComment = '',
    this.reopenCount = 0,
    this.visitCount = 1,
    this.slaDueAt = '',
    this.slaBreached = false,
    this.escalationLevel = 0,
    this.latitude,
    this.longitude,
  }) : photoTypes = photoTypes ?? {};

  final String id;
  final int backendId;
  final String customer;
  final String customerPhone;
  final String property;
  final String issue;
  final String priority;

  String status;
  String assignedTo;

  final String created;
  final String description;

  String notes;
  String resolution;
  List<String> photoPaths;

  String scheduledVisit;
  String visitStartedAt;
  String visitCompletedAt;

  // When the assigned engineer accepted the job (empty = not accepted yet)
  String acceptedAt;

  // Journey start and site check-in times (empty = not done yet)
  String journeyStartedAt;
  String checkedInAt;

  // Travelled km from journey start to check-in (empty = not calculated yet)
  String journeyDistanceKm;

  // Photo URL -> 'before' / 'after' / 'other' (SRV-34)
  Map<String, String> photoTypes;

  // Structured diagnosis (SRV-33)
  String diagnosisCategory;
  String rootCause;

  // Pause / resume (SRV-30): current pause (empty = not paused) and total paused minutes
  String pausedAt;
  String pauseReason;
  int pausedMinutes;

  // Completion OTP (SRV-43, SRV-44): '1' = confirmed by OTP, '0' = completed without OTP
  String otpVerified;
  String otpSkipReason;

  // Closure by admin (SRV-47) and service report PDF link (SRV-45)
  String closedAt;
  String closureNotes;
  String reportUrl;

  // Installation details (SRV-13): 'Repair' or 'Installation'
  final String ticketType;
  final String orderRef;
  final String productName;
  String productModel;
  final int quantity;
  final String slotDate;
  final String slotWindow;

  // Product serial number (SRV-36)
  String serialNumber;

  bool get isInstallation => ticketType == 'Installation';

  // Customer feedback (SRV-46): 0 = not given yet
  int feedbackRating;
  String feedbackComment;

  // Reopen (SRV-48) and revisit (SRV-49) counters
  int reopenCount;
  int visitCount;

  // SLA and escalation (SRV-50, SRV-51); slaDueAt is UTC
  String slaDueAt;
  bool slaBreached;
  int escalationLevel;

  // Work is finished: resolved by the engineer or closed by the admin.
  bool get isCompleted => status == 'Resolved' || status == 'Closed';

  // Customer location coordinates
  final double? latitude;
  final double? longitude;

  factory RepairTicket.fromJson(Map<String, dynamic> json) {
    final photos = json['photos'];

    return RepairTicket(
      backendId: int.tryParse((json['id'] ?? 0).toString()) ?? 0,
      id: (json['ticket_code'] ?? json['id'] ?? '').toString(),
      customer: (json['customer_name'] ?? '').toString(),
      customerPhone: (json['customer_phone'] ?? '').toString(),
      property: (json['property'] ?? '').toString(),
      issue: (json['issue'] ?? '').toString(),
      priority: (json['priority'] ?? 'Medium').toString(),
      status: (json['status'] ?? 'Received').toString(),
      assignedTo: (json['assigned_to'] ?? 'Unassigned').toString(),
      created: (json['created_at'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      notes: (json['work_notes'] ?? '').toString(),
      resolution: (json['resolution'] ?? '').toString(),
      scheduledVisit: (json['scheduled_at'] ?? '').toString(),
      visitStartedAt: (json['visit_started_at'] ?? '').toString(),
      visitCompletedAt: (json['visit_completed_at'] ?? '').toString(),
      acceptedAt: (json['accepted_at'] ?? '').toString(),
      journeyStartedAt: (json['journey_started_at'] ?? '').toString(),
      checkedInAt: (json['checked_in_at'] ?? '').toString(),
      journeyDistanceKm: (json['journey_distance_km'] ?? '').toString(),
      diagnosisCategory: (json['diagnosis_category'] ?? '').toString(),
      rootCause: (json['root_cause'] ?? '').toString(),
      pausedAt: (json['paused_at'] ?? '').toString(),
      pauseReason: (json['pause_reason'] ?? '').toString(),
      pausedMinutes:
      int.tryParse((json['paused_minutes'] ?? 0).toString()) ?? 0,
      otpVerified: (json['otp_verified'] ?? '').toString(),
      otpSkipReason: (json['otp_skip_reason'] ?? '').toString(),
      closedAt: (json['closed_at'] ?? '').toString(),
      closureNotes: (json['closure_notes'] ?? '').toString(),
      reportUrl: (json['report_path'] ?? '').toString(),
      ticketType: (json['ticket_type'] ?? 'Repair').toString(),
      orderRef: (json['order_ref'] ?? '').toString(),
      productName: (json['product_name'] ?? '').toString(),
      productModel: (json['product_model'] ?? '').toString(),
      quantity: int.tryParse((json['quantity'] ?? 1).toString()) ?? 1,
      slotDate: (json['slot_date'] ?? '').toString(),
      slotWindow: (json['slot_window'] ?? '').toString(),
      serialNumber: (json['serial_number'] ?? '').toString(),
      feedbackRating:
      int.tryParse((json['feedback_rating'] ?? 0).toString()) ?? 0,
      feedbackComment: (json['feedback_comment'] ?? '').toString(),
      reopenCount: int.tryParse((json['reopen_count'] ?? 0).toString()) ?? 0,
      visitCount: int.tryParse((json['visit_count'] ?? 1).toString()) ?? 1,
      slaDueAt: (json['sla_due_at'] ?? '').toString(),
      slaBreached: '${json['sla_breached'] ?? 0}' == '1',
      escalationLevel:
      int.tryParse((json['escalation_level'] ?? 0).toString()) ?? 0,
      photoTypes: {
        if (json['photo_items'] is List)
          for (final item in json['photo_items'] as List)
            if (item is Map && item['url'] != null)
              item['url'].toString(): (item['type'] ?? 'other').toString(),
      },

      // Read customer coordinates from API
      latitude: double.tryParse(
        (json['latitude'] ?? '').toString(),
      ),
      longitude: double.tryParse(
        (json['longitude'] ?? '').toString(),
      ),

      photoPaths: photos is List
          ? photos.map((photo) {
        if (photo is Map) {
          return (photo['url'] ??
              photo['path'] ??
              photo['photo_url'] ??
              '')
              .toString();
        }
        return photo.toString();
      }).where((path) => path.isNotEmpty).toList()
          : [],
    );
  }
}
