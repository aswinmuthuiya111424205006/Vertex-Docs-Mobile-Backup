/// Access role of a user on a document.
enum DocumentRole {
  owner,
  editor,
  viewer,
  none;

  bool get canEdit => this == DocumentRole.owner || this == DocumentRole.editor;
  bool get isOwner => this == DocumentRole.owner;
  bool get canView => this != DocumentRole.none;

  String get displayLabel => switch (this) {
    DocumentRole.owner => 'Owner',
    DocumentRole.editor => 'Editor',
    DocumentRole.viewer => 'Viewer',
    DocumentRole.none => 'No Access',
  };

  String get apiValue => switch (this) {
    DocumentRole.owner => 'OWNER',
    DocumentRole.editor => 'EDITOR',
    DocumentRole.viewer => 'VIEWER',
    DocumentRole.none => 'NONE',
  };

  static DocumentRole fromString(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'OWNER':
        return DocumentRole.owner;
      case 'EDITOR':
        return DocumentRole.editor;
      case 'VIEWER':
        return DocumentRole.viewer;
      case 'NONE':
        return DocumentRole.none;
      default:
        return DocumentRole.viewer;
    }
  }
}

/// General link-sharing policy for a document.
enum GeneralAccessMode {
  restricted,
  anyoneWithLink;

  String get apiValue => this == GeneralAccessMode.anyoneWithLink
      ? 'ANYONE_WITH_LINK'
      : 'RESTRICTED';

  static GeneralAccessMode fromString(String? raw) {
    return (raw ?? '').trim().toUpperCase() == 'ANYONE_WITH_LINK'
        ? GeneralAccessMode.anyoneWithLink
        : GeneralAccessMode.restricted;
  }
}

/// A collaborator invited to or granted access on a document.
class DocumentCollaborator {
  final String id;
  final String? userId;
  final String email;
  final String? fullName;
  final DocumentRole permissionRole;
  final String accessStatus;

  const DocumentCollaborator({
    required this.id,
    this.userId,
    required this.email,
    this.fullName,
    required this.permissionRole,
    this.accessStatus = 'ACTIVE',
  });

  factory DocumentCollaborator.fromJson(Map<String, dynamic> json) {
    return DocumentCollaborator(
      id: json['id']?.toString() ?? '',
      userId: json['userId']?.toString(),
      email: json['email']?.toString() ?? '',
      fullName: json['fullName']?.toString(),
      permissionRole: DocumentRole.fromString(
        json['permissionRole']?.toString(),
      ),
      accessStatus: json['accessStatus']?.toString() ?? 'ACTIVE',
    );
  }
}

/// Complete permission summary for a document.
class DocumentPermissionsInfo {
  final String documentId;
  final String fileName;
  final String ownerId;
  final String ownerEmail;
  final String? ownerName;
  final DocumentRole currentUserRole;
  final GeneralAccessMode generalAccess;
  final DocumentRole linkPermission;
  final String? shareToken;
  final List<DocumentCollaborator> collaborators;

  const DocumentPermissionsInfo({
    required this.documentId,
    required this.fileName,
    required this.ownerId,
    required this.ownerEmail,
    this.ownerName,
    required this.currentUserRole,
    this.generalAccess = GeneralAccessMode.restricted,
    this.linkPermission = DocumentRole.viewer,
    this.shareToken,
    this.collaborators = const [],
  });

  factory DocumentPermissionsInfo.fromJson(Map<String, dynamic> json) {
    final owner = (json['owner'] as Map<String, dynamic>?) ?? const {};
    final collabsRaw = (json['collaborators'] as List<dynamic>?) ?? const [];
    return DocumentPermissionsInfo(
      documentId: json['documentId']?.toString() ?? '',
      fileName: json['fileName']?.toString() ?? '',
      ownerId: owner['id']?.toString() ?? '',
      ownerEmail: owner['email']?.toString() ?? '',
      ownerName: owner['fullName']?.toString(),
      currentUserRole: DocumentRole.fromString(
        json['currentUserRole']?.toString(),
      ),
      generalAccess: GeneralAccessMode.fromString(
        json['generalAccess']?.toString(),
      ),
      linkPermission: DocumentRole.fromString(
        json['linkPermission']?.toString(),
      ),
      shareToken: json['shareToken']?.toString(),
      collaborators: collabsRaw
          .whereType<Map<String, dynamic>>()
          .map(DocumentCollaborator.fromJson)
          .toList(),
    );
  }
}
