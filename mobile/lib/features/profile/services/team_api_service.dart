import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/api_client.dart';
import '../models/team_model.dart';
import '../models/team_invitation_model.dart';

class TeamApiService {
  /// Lists all teams current user belongs to.
  static Future<List<TeamModel>> getTeams() async {
    final response = await ApiClient.get(ApiEndpoints.teams);
    if (response is Map<String, dynamic> && response['data'] is List) {
      return (response['data'] as List)
          .whereType<Map<String, dynamic>>()
          .map((item) => TeamModel.fromJson(item))
          .toList();
    }
    return [];
  }

  /// Retrieves team details including members roster and pending invitations.
  static Future<TeamModel> getTeamDetails(String teamId) async {
    final response = await ApiClient.get(ApiEndpoints.team(teamId));
    if (response is Map<String, dynamic> &&
        response['data'] is Map<String, dynamic>) {
      return TeamModel.fromJson(response['data'] as Map<String, dynamic>);
    }
    throw Exception('Failed to load team details');
  }

  /// Creates a new workspace team.
  static Future<TeamModel> createTeam({
    required String name,
    String? description,
    String? avatarUrl,
  }) async {
    final body = <String, dynamic>{'name': name};
    if (description != null) body['description'] = description;
    if (avatarUrl != null) body['avatarUrl'] = avatarUrl;
    final response = await ApiClient.post(ApiEndpoints.teams, body: body);
    if (response is Map<String, dynamic> &&
        response['data'] is Map<String, dynamic>) {
      return TeamModel.fromJson(response['data'] as Map<String, dynamic>);
    }
    throw Exception('Failed to create team');
  }

  /// Updates team settings.
  static Future<void> updateTeam(
    String teamId, {
    String? name,
    String? description,
    String? avatarUrl,
  }) async {
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name;
    if (description != null) body['description'] = description;
    if (avatarUrl != null) body['avatarUrl'] = avatarUrl;
    await ApiClient.patch(ApiEndpoints.team(teamId), body: body);
  }

  /// Deletes a team (OWNER only).
  static Future<void> deleteTeam(String teamId) async {
    await ApiClient.delete(ApiEndpoints.team(teamId));
  }

  /// Invites a new collaborator by email.
  static Future<void> inviteMember(
    String teamId, {
    required String email,
    String role = 'MEMBER',
  }) async {
    await ApiClient.post(
      ApiEndpoints.teamInvitations(teamId),
      body: {'email': email, 'role': role},
    );
  }

  /// Lists pending invitations addressed to the logged-in user.
  static Future<List<TeamInvitationModel>> getPendingInvitations() async {
    final response = await ApiClient.get(ApiEndpoints.pendingInvitations);
    if (response is Map<String, dynamic> && response['data'] is List) {
      return (response['data'] as List)
          .whereType<Map<String, dynamic>>()
          .map((item) => TeamInvitationModel.fromJson(item))
          .toList();
    }
    return [];
  }

  /// Accepts or declines a pending team invitation.
  static Future<void> respondInvitation(
    String invitationId, {
    required bool accept,
  }) async {
    await ApiClient.post(
      ApiEndpoints.respondInvitation(invitationId),
      body: {'accept': accept},
    );
  }

  /// Updates member role within a team.
  static Future<void> updateMemberRole(
    String teamId,
    String memberUserId,
    String role,
  ) async {
    await ApiClient.patch(
      ApiEndpoints.teamMember(teamId, memberUserId),
      body: {'role': role},
    );
  }

  /// Removes a member or leaves the team.
  static Future<void> removeMember(String teamId, String memberUserId) async {
    await ApiClient.delete(ApiEndpoints.teamMember(teamId, memberUserId));
  }
}
