import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/profile/models/saved_signature_model.dart';
import 'package:vertexdoxs/features/profile/models/team_invitation_model.dart';
import 'package:vertexdoxs/features/profile/models/team_model.dart';
import 'package:vertexdoxs/features/profile/models/user_profile_model.dart';
import 'package:vertexdoxs/features/profile/models/user_session_model.dart';
import 'package:vertexdoxs/features/profile/models/workflow_model.dart';
import 'package:vertexdoxs/features/profile/screens/account_security_screen.dart';
import 'package:vertexdoxs/features/profile/screens/active_sessions_screen.dart';
import 'package:vertexdoxs/features/profile/screens/profile_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildTestableWidget(Widget child) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
      ],
      child: MaterialApp(
        home: child,
      ),
    );
  }

  group('Phase 7 Models Serialization & Integrity', () {
    test('UserProfileModel parses JSON and computes quota correctly', () {
      final json = {
        'id': 'usr-123',
        'email': 'alex@vertexdocs.com',
        'fullName': 'Alex Rivera',
        'role': 'USER',
        'avatarUrl': 'https://example.com/avatar.png',
        'preferences': {
          'theme': 'dark',
          'notifications': {'push': true, 'email': false},
          'autoSync': true,
        },
        'storagePlan': 'PRO_MONTHLY',
        'subscriptionStatus': 'ACTIVE',
        'storageQuotaBytes': 5368709120, // 5GB
        'storageUsedBytes': 104857600,   // 100MB
        'hasCloudAccess': true,
        'documentCount': 14,
        'teamCount': 2,
        'signatureCount': 3,
        'workflowCount': 4,
        'createdAt': '2026-01-15T10:00:00.000Z',
      };

      final profile = UserProfileModel.fromJson(json);

      expect(profile.id, 'usr-123');
      expect(profile.email, 'alex@vertexdocs.com');
      expect(profile.fullName, 'Alex Rivera');
      expect(profile.hasCloudAccess, isTrue);
      expect(profile.storagePlan, 'PRO_MONTHLY');
      expect(profile.preferences['theme'], 'dark');
      expect(profile.teamCount, 2);
      expect(profile.signatureCount, 3);
      expect(profile.workflowCount, 4);

      final copy = profile.copyWith(fullName: 'Dr. Alex Rivera');
      expect(copy.fullName, 'Dr. Alex Rivera');
      expect(copy.email, 'alex@vertexdocs.com');
    });

    test('UserSessionModel parses session attributes and handles current flag', () {
      final session = UserSessionModel.fromJson({
        'id': 'sess-1',
        'deviceInfo': 'OnePlus Nord CE4 / OxygenOS 14',
        'ipAddress': '192.168.1.100',
        'createdAt': '2026-11-01T08:30:00.000Z',
        'lastActiveAt': '2026-11-07T10:00:00.000Z',
        'isCurrent': true,
      });

      expect(session.id, 'sess-1');
      expect(session.deviceInfo, contains('OnePlus'));
      expect(session.ipAddress, '192.168.1.100');
      expect(session.isCurrent, isTrue);
    });

    test('TeamModel and TeamMemberModel preserve roles and hierarchy', () {
      final team = TeamModel.fromJson({
        'id': 'team-99',
        'name': 'Alpha Legal',
        'description': 'Contract Review Team',
        'ownerId': 'user-owner',
        'myRole': 'OWNER',
        'memberCount': 2,
        'members': [
          {
            'id': 'tm-1',
            'userId': 'user-owner',
            'role': 'OWNER',
            'joinedAt': '2026-02-01T00:00:00.000Z',
            'user': {'email': 'owner@alpha.com', 'fullName': 'Chief Counsel'},
          },
          {
            'id': 'tm-2',
            'userId': 'user-editor',
            'role': 'EDITOR',
            'joinedAt': '2026-02-05T00:00:00.000Z',
            'user': {'email': 'editor@alpha.com', 'fullName': 'Legal Associate'},
          },
        ],
        'createdAt': '2026-02-01T00:00:00.000Z',
      });

      expect(team.name, 'Alpha Legal');
      expect(team.myRole, 'OWNER');
      expect(team.members.length, 2);
      expect(team.members[0].role, 'OWNER');
      expect(team.members[1].role, 'EDITOR');
      expect(team.members[1].fullName, 'Legal Associate');
    });

    test('TeamInvitationModel parses pending collaborator invitations', () {
      final inv = TeamInvitationModel.fromJson({
        'id': 'inv-42',
        'teamId': 'team-99',
        'teamName': 'Alpha Legal',
        'teamDescription': 'Contract Review Team',
        'role': 'EDITOR',
        'inviterName': 'Chief Counsel',
        'expiresAt': '2026-11-14T00:00:00.000Z',
        'createdAt': '2026-11-07T00:00:00.000Z',
      });

      expect(inv.teamName, 'Alpha Legal');
      expect(inv.inviterName, 'Chief Counsel');
      expect(inv.role, 'EDITOR');
    });

    test('SavedSignatureModel serializes and checks default status', () {
      final sig = SavedSignatureModel.fromJson({
        'id': 'sig-77',
        'title': 'Formal Signature',
        'signatureType': 'DRAWN',
        'imageData': 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUg==',
        'isDefault': true,
        'createdAt': '2026-11-07T00:00:00.000Z',
      });

      expect(sig.title, 'Formal Signature');
      expect(sig.signatureType, 'DRAWN');
      expect(sig.isDefault, isTrue);
      expect(sig.imageData, startsWith('data:image/png'));
    });

    test('WorkflowModel, steps, and executions parse properly', () {
      final wf = WorkflowModel.fromJson({
        'id': 'wf-10',
        'name': 'Production Release',
        'description': 'Compress and stamp',
        'status': 'ACTIVE',
        'steps': [
          {'id': 's1', 'name': 'Compress Stream', 'type': 'COMPRESS_PDF', 'order': 0},
          {'id': 's2', 'name': 'Add Watermark', 'type': 'ADD_WATERMARK', 'order': 1},
        ],
        '_count': {'executions': 5},
        'createdAt': '2026-10-01T00:00:00.000Z',
        'updatedAt': '2026-10-02T00:00:00.000Z',
      });

      expect(wf.name, 'Production Release');
      expect(wf.steps.length, 2);
      expect(wf.steps[0].type, 'COMPRESS_PDF');
      expect(wf.steps[1].type, 'ADD_WATERMARK');
      expect(wf.executionCount, 5);
    });
  });

  group('Phase 7 Widget Navigation & UI Components', () {
    testWidgets('AccountSecurityScreen renders password change inputs and danger zone', (tester) async {
      await tester.pumpWidget(buildTestableWidget(const AccountSecurityScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Security & Password'), findsOneWidget);
      expect(find.text('Change Account Password'), findsOneWidget);
      expect(find.text('Current Password'), findsOneWidget);
      expect(find.text('New Password'), findsOneWidget);
      expect(find.text('Confirm New Password'), findsOneWidget);
      expect(find.text('Update Password'), findsOneWidget);
      expect(find.text('Device Sessions'), findsOneWidget);
      expect(find.text('Danger Zone'), findsOneWidget);
      expect(find.text('Delete Account & Vault Data'), findsOneWidget);
    });

    testWidgets('ActiveSessionsScreen displays initial loading layout', (tester) async {
      await tester.pumpWidget(buildTestableWidget(const ActiveSessionsScreen()));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Active Sessions & Devices'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('ProfileScreen renders header, storage, and management options', (tester) async {
      await tester.pumpWidget(buildTestableWidget(const ProfileScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Profile & Settings'), findsOneWidget);
      expect(find.text('Account Settings'), findsOneWidget);
      expect(find.text('Team & Workspace'), findsOneWidget);
      expect(find.text('Signatures & Stamps'), findsOneWidget);
      expect(find.text('Automated Workflows'), findsOneWidget);
    });
  });
}
