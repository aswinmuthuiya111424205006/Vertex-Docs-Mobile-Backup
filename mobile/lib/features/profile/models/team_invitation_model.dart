class TeamInvitationModel {
  final String id;
  final String teamId;
  final String teamName;
  final String? teamDescription;
  final String? teamAvatar;
  final String role;
  final String inviterName;
  final DateTime expiresAt;
  final DateTime createdAt;

  TeamInvitationModel({
    required this.id,
    required this.teamId,
    required this.teamName,
    this.teamDescription,
    this.teamAvatar,
    required this.role,
    required this.inviterName,
    required this.expiresAt,
    required this.createdAt,
  });

  factory TeamInvitationModel.fromJson(Map<String, dynamic> json) {
    return TeamInvitationModel(
      id: json['id'] as String? ?? '',
      teamId: json['teamId'] as String? ?? '',
      teamName: json['teamName'] as String? ?? 'Team',
      teamDescription: json['teamDescription'] as String?,
      teamAvatar: json['teamAvatar'] as String?,
      role: json['role'] as String? ?? 'MEMBER',
      inviterName: json['inviterName'] as String? ?? 'Team Admin',
      expiresAt: json['expiresAt'] != null
          ? DateTime.tryParse(json['expiresAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}
