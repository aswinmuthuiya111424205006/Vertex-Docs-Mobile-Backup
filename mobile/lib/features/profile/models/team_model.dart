class TeamMemberModel {
  final String id;
  final String userId;
  final String role;
  final DateTime joinedAt;
  final String email;
  final String? fullName;
  final String? avatarUrl;

  TeamMemberModel({
    required this.id,
    required this.userId,
    required this.role,
    required this.joinedAt,
    required this.email,
    this.fullName,
    this.avatarUrl,
  });

  factory TeamMemberModel.fromJson(Map<String, dynamic> json) {
    final userMap = json['user'] is Map<String, dynamic>
        ? json['user'] as Map<String, dynamic>
        : <String, dynamic>{};

    return TeamMemberModel(
      id: json['id'] as String? ?? '',
      userId: json['userId'] as String? ?? userMap['id'] as String? ?? '',
      role: json['role'] as String? ?? 'MEMBER',
      joinedAt: json['joinedAt'] != null
          ? DateTime.tryParse(json['joinedAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      email: userMap['email'] as String? ?? '',
      fullName: userMap['fullName'] as String?,
      avatarUrl: userMap['avatarUrl'] as String?,
    );
  }
}

class TeamModel {
  final String id;
  final String name;
  final String? description;
  final String? avatarUrl;
  final String ownerId;
  final String myRole;
  final int memberCount;
  final List<TeamMemberModel> members;
  final DateTime createdAt;

  TeamModel({
    required this.id,
    required this.name,
    this.description,
    this.avatarUrl,
    required this.ownerId,
    required this.myRole,
    this.memberCount = 1,
    this.members = const [],
    required this.createdAt,
  });

  factory TeamModel.fromJson(Map<String, dynamic> json) {
    final membersList = <TeamMemberModel>[];
    if (json['members'] is List) {
      for (final m in json['members'] as List) {
        if (m is Map<String, dynamic>) {
          membersList.add(TeamMemberModel.fromJson(m));
        }
      }
    }

    return TeamModel(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? 'Untitled Team',
      description: json['description'] as String?,
      avatarUrl: json['avatarUrl'] as String?,
      ownerId: json['ownerId'] as String? ?? '',
      myRole:
          json['myRole'] as String? ?? (json['role'] as String? ?? 'MEMBER'),
      memberCount: (json['memberCount'] as num?)?.toInt() ?? membersList.length,
      members: membersList,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }
}
