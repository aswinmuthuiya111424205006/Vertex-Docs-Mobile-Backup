enum SigningOrder {
  parallel,
  sequential;

  String get apiValue => this == SigningOrder.parallel ? 'PARALLEL' : 'SEQUENTIAL';

  static SigningOrder fromString(String? val) {
    if (val?.toUpperCase() == 'SEQUENTIAL') return SigningOrder.sequential;
    return SigningOrder.parallel;
  }
}

enum RequestStatus {
  draft,
  sent,
  viewed,
  partiallySigned,
  completed,
  declined,
  expired,
  cancelled;

  String get apiValue => name.toUpperCase();

  String get displayName {
    switch (this) {
      case RequestStatus.draft:
        return 'Draft';
      case RequestStatus.sent:
        return 'Sent';
      case RequestStatus.viewed:
        return 'Viewed';
      case RequestStatus.partiallySigned:
        return 'Partially Signed';
      case RequestStatus.completed:
        return 'Completed';
      case RequestStatus.declined:
        return 'Declined';
      case RequestStatus.expired:
        return 'Expired';
      case RequestStatus.cancelled:
        return 'Cancelled';
    }
  }

  static RequestStatus fromString(String? val) {
    switch (val?.toUpperCase()) {
      case 'DRAFT':
        return RequestStatus.draft;
      case 'SENT':
        return RequestStatus.sent;
      case 'VIEWED':
        return RequestStatus.viewed;
      case 'PARTIALLY_SIGNED':
        return RequestStatus.partiallySigned;
      case 'COMPLETED':
        return RequestStatus.completed;
      case 'DECLINED':
        return RequestStatus.declined;
      case 'EXPIRED':
        return RequestStatus.expired;
      case 'CANCELLED':
        return RequestStatus.cancelled;
      default:
        return RequestStatus.draft;
    }
  }
}

enum RecipientStatus {
  pending,
  sent,
  viewed,
  signed,
  declined;

  String get apiValue => name.toUpperCase();

  static RecipientStatus fromString(String? val) {
    switch (val?.toUpperCase()) {
      case 'PENDING':
        return RecipientStatus.pending;
      case 'SENT':
        return RecipientStatus.sent;
      case 'VIEWED':
        return RecipientStatus.viewed;
      case 'SIGNED':
        return RecipientStatus.signed;
      case 'DECLINED':
        return RecipientStatus.declined;
      default:
        return RecipientStatus.pending;
    }
  }
}

enum SignatureFieldType {
  signature,
  initials,
  date,
  name,
  text;

  String get apiValue {
    switch (this) {
      case SignatureFieldType.signature:
        return 'SIGNATURE';
      case SignatureFieldType.initials:
        return 'INITIALS';
      case SignatureFieldType.date:
        return 'DATE';
      case SignatureFieldType.name:
        return 'NAME';
      case SignatureFieldType.text:
        return 'TEXT';
    }
  }

  String get displayName {
    switch (this) {
      case SignatureFieldType.signature:
        return 'Signature';
      case SignatureFieldType.initials:
        return 'Initials';
      case SignatureFieldType.date:
        return 'Date';
      case SignatureFieldType.name:
        return 'Full Name';
      case SignatureFieldType.text:
        return 'Custom Text';
    }
  }

  static SignatureFieldType fromString(String? val) {
    switch (val?.toUpperCase()) {
      case 'SIGNATURE':
        return SignatureFieldType.signature;
      case 'INITIALS':
        return SignatureFieldType.initials;
      case 'DATE':
        return SignatureFieldType.date;
      case 'NAME':
        return SignatureFieldType.name;
      case 'TEXT':
        return SignatureFieldType.text;
      default:
        return SignatureFieldType.signature;
    }
  }
}

class SignatureRecipientItem {
  final String id;
  final String name;
  final String email;
  final int orderIndex;
  final String? tokenHash;
  final RecipientStatus status;
  final DateTime? viewedAt;
  final DateTime? signedAt;
  final String? declineReason;

  SignatureRecipientItem({
    required this.id,
    required this.name,
    required this.email,
    this.orderIndex = 0,
    this.tokenHash,
    this.status = RecipientStatus.pending,
    this.viewedAt,
    this.signedAt,
    this.declineReason,
  });

  factory SignatureRecipientItem.fromJson(Map<String, dynamic> json) {
    return SignatureRecipientItem(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      email: json['email'] as String? ?? '',
      orderIndex: json['orderIndex'] as int? ?? 0,
      tokenHash: json['tokenHash'] as String?,
      status: RecipientStatus.fromString(json['status'] as String?),
      viewedAt: json['viewedAt'] != null ? DateTime.tryParse(json['viewedAt'] as String) : null,
      signedAt: json['signedAt'] != null ? DateTime.tryParse(json['signedAt'] as String) : null,
      declineReason: json['declineReason'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'orderIndex': orderIndex,
        'tokenHash': tokenHash,
        'status': status.apiValue,
      };
}

class SignatureFieldItem {
  final String id;
  final String recipientId;
  final String? recipientEmail;
  final SignatureFieldType fieldType;
  final int pageIndex;
  final double normalizedX;
  final double normalizedY;
  final double normalizedWidth;
  final double normalizedHeight;
  final bool isRequired;
  final String? value;
  final DateTime? signedAt;

  SignatureFieldItem({
    required this.id,
    required this.recipientId,
    this.recipientEmail,
    required this.fieldType,
    required this.pageIndex,
    required this.normalizedX,
    required this.normalizedY,
    required this.normalizedWidth,
    required this.normalizedHeight,
    this.isRequired = true,
    this.value,
    this.signedAt,
  });

  factory SignatureFieldItem.fromJson(Map<String, dynamic> json) {
    return SignatureFieldItem(
      id: json['id'] as String? ?? '',
      recipientId: json['recipientId'] as String? ?? '',
      recipientEmail: json['recipientEmail'] as String?,
      fieldType: SignatureFieldType.fromString(json['fieldType'] as String?),
      pageIndex: json['pageIndex'] as int? ?? 0,
      normalizedX: (json['normalizedX'] as num?)?.toDouble() ?? 0.1,
      normalizedY: (json['normalizedY'] as num?)?.toDouble() ?? 0.1,
      normalizedWidth: (json['normalizedWidth'] as num?)?.toDouble() ?? 0.25,
      normalizedHeight: (json['normalizedHeight'] as num?)?.toDouble() ?? 0.08,
      isRequired: json['isRequired'] as bool? ?? true,
      value: json['value'] as String?,
      signedAt: json['signedAt'] != null ? DateTime.tryParse(json['signedAt'] as String) : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'recipientId': recipientId,
        'recipientEmail': recipientEmail,
        'fieldType': fieldType.apiValue,
        'pageIndex': pageIndex,
        'normalizedX': normalizedX,
        'normalizedY': normalizedY,
        'normalizedWidth': normalizedWidth,
        'normalizedHeight': normalizedHeight,
        'isRequired': isRequired,
        'value': value,
      };
}

class SignatureAuditLogItem {
  final String id;
  final String action;
  final String actorEmail;
  final String? actorName;
  final String? details;
  final String? ipAddress;
  final DateTime timestamp;

  SignatureAuditLogItem({
    required this.id,
    required this.action,
    required this.actorEmail,
    this.actorName,
    this.details,
    this.ipAddress,
    required this.timestamp,
  });

  factory SignatureAuditLogItem.fromJson(Map<String, dynamic> json) {
    return SignatureAuditLogItem(
      id: json['id'] as String? ?? '',
      action: json['action'] as String? ?? '',
      actorEmail: json['actorEmail'] as String? ?? '',
      actorName: json['actorName'] as String?,
      details: json['details'] as String?,
      ipAddress: json['ipAddress'] as String?,
      timestamp: json['timestamp'] != null
          ? DateTime.tryParse(json['timestamp'] as String) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}

class EmailDeliveryItem {
  final String recipientId;
  final String email;
  final String name;
  final String status; // PENDING | ACCEPTED | FAILED
  final bool delivered;
  final String? messageId;
  final String? reason;
  final String? signingUrl;

  EmailDeliveryItem({
    required this.recipientId,
    required this.email,
    required this.name,
    required this.status,
    required this.delivered,
    this.messageId,
    this.reason,
    this.signingUrl,
  });

  factory EmailDeliveryItem.fromJson(Map<String, dynamic> json) {
    final delivered = json['delivered'] == true;
    return EmailDeliveryItem(
      recipientId: json['recipientId'] as String? ?? '',
      email: json['email'] as String? ?? '',
      name: json['name'] as String? ?? '',
      status: (json['status'] as String?) ?? (delivered ? 'ACCEPTED' : 'FAILED'),
      delivered: delivered,
      messageId: json['messageId'] as String?,
      reason: json['reason'] as String?,
      signingUrl: json['signingUrl'] as String?,
    );
  }
}

class EmailDeliverySummary {
  final int attempted;
  final int accepted;
  final int failed;
  final bool smtpConfigured;

  EmailDeliverySummary({
    required this.attempted,
    required this.accepted,
    required this.failed,
    required this.smtpConfigured,
  });

  factory EmailDeliverySummary.fromJson(Map<String, dynamic> json) {
    return EmailDeliverySummary(
      attempted: (json['attempted'] as num?)?.toInt() ?? 0,
      accepted: (json['accepted'] as num?)?.toInt() ?? 0,
      failed: (json['failed'] as num?)?.toInt() ?? 0,
      smtpConfigured: json['smtpConfigured'] == true,
    );
  }
}

class SignatureRequestItem {
  final String id;
  final String title;
  final String? message;
  final String originalFileName;
  final SigningOrder signingOrder;
  final RequestStatus status;
  final DateTime? expiresAt;
  final DateTime? completedAt;
  final DateTime createdAt;
  final DateTime? updatedAt;
  final List<SignatureRecipientItem> recipients;
  final List<SignatureFieldItem> fields;
  final List<SignatureAuditLogItem> auditLogs;
  final List<EmailDeliveryItem> emailDelivery;
  final EmailDeliverySummary? emailSummary;

  SignatureRequestItem({
    required this.id,
    required this.title,
    this.message,
    required this.originalFileName,
    this.signingOrder = SigningOrder.parallel,
    this.status = RequestStatus.draft,
    this.expiresAt,
    this.completedAt,
    required this.createdAt,
    this.updatedAt,
    this.recipients = const [],
    this.fields = const [],
    this.auditLogs = const [],
    this.emailDelivery = const [],
    this.emailSummary,
  });

  /// Returns 'ACCEPTED', 'FAILED', or 'PENDING' for a given recipient email.
  String emailStatusFor(String email) {
    final normalized = email.trim().toLowerCase();
    for (final item in emailDelivery) {
      if (item.email.trim().toLowerCase() == normalized) {
        return item.status;
      }
    }
    for (final log in auditLogs.reversed) {
      if (log.actorEmail.trim().toLowerCase() == normalized) {
        if (log.action == 'EMAIL_ACCEPTED') return 'ACCEPTED';
        if (log.action == 'EMAIL_FAILED') return 'FAILED';
      }
    }
    return 'PENDING';
  }

  factory SignatureRequestItem.fromJson(Map<String, dynamic> json) {
    return SignatureRequestItem(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? 'Untitled Request',
      message: json['message'] as String?,
      originalFileName: json['originalFileName'] as String? ?? 'document.pdf',
      signingOrder: SigningOrder.fromString(json['signingOrder'] as String?),
      status: RequestStatus.fromString(json['status'] as String?),
      expiresAt: json['expiresAt'] != null ? DateTime.tryParse(json['expiresAt'] as String) : null,
      completedAt: json['completedAt'] != null ? DateTime.tryParse(json['completedAt'] as String) : null,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'] as String) ?? DateTime.now()
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null ? DateTime.tryParse(json['updatedAt'] as String) : null,
      recipients: (json['recipients'] as List<dynamic>?)
              ?.map((r) => SignatureRecipientItem.fromJson(r as Map<String, dynamic>))
              .toList() ??
          [],
      fields: (json['fields'] as List<dynamic>?)
              ?.map((f) => SignatureFieldItem.fromJson(f as Map<String, dynamic>))
              .toList() ??
          [],
      auditLogs: (json['auditLogs'] as List<dynamic>?)
              ?.map((a) => SignatureAuditLogItem.fromJson(a as Map<String, dynamic>))
              .toList() ??
          [],
      emailDelivery: (json['emailDelivery'] as List<dynamic>?)
              ?.map((e) => EmailDeliveryItem.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      emailSummary: json['emailSummary'] is Map<String, dynamic>
          ? EmailDeliverySummary.fromJson(json['emailSummary'] as Map<String, dynamic>)
          : null,
    );
  }
}

class RecipientSigningContext {
  final String requestId;
  final String title;
  final String? message;
  final RequestStatus status;
  final SigningOrder signingOrder;
  final DateTime? expiresAt;
  final SignatureRecipientItem recipient;
  final List<SignatureFieldItem> fields;
  final List<SignatureRecipientItem> allRecipients;

  RecipientSigningContext({
    required this.requestId,
    required this.title,
    this.message,
    required this.status,
    required this.signingOrder,
    this.expiresAt,
    required this.recipient,
    required this.fields,
    required this.allRecipients,
  });

  factory RecipientSigningContext.fromJson(Map<String, dynamic> json) {
    return RecipientSigningContext(
      requestId: json['requestId'] as String? ?? '',
      title: json['title'] as String? ?? '',
      message: json['message'] as String?,
      status: RequestStatus.fromString(json['status'] as String?),
      signingOrder: SigningOrder.fromString(json['signingOrder'] as String?),
      expiresAt: json['expiresAt'] != null ? DateTime.tryParse(json['expiresAt'] as String) : null,
      recipient: SignatureRecipientItem.fromJson(json['recipient'] as Map<String, dynamic>),
      fields: (json['fields'] as List<dynamic>?)
              ?.map((f) => SignatureFieldItem.fromJson(f as Map<String, dynamic>))
              .toList() ??
          [],
      allRecipients: (json['allRecipients'] as List<dynamic>?)
              ?.map((r) => SignatureRecipientItem.fromJson(r as Map<String, dynamic>))
              .toList() ??
          [],
    );
  }
}
