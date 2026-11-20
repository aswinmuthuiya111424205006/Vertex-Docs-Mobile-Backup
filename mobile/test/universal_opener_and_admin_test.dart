import 'package:flutter_test/flutter_test.dart';
import 'package:vertexdoxs/core/constants/file_type_registry.dart';
import 'package:vertexdoxs/features/auth/models/user_model.dart';
import 'package:vertexdoxs/features/admin/services/admin_api_service.dart';
import 'package:vertexdoxs/features/ai_assistant/services/text_to_speech_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FileTypeRegistry & Universal Document Opener Tests', () {
    test('Correctly identifies PDF and in-app editing capabilities', () {
      final info = FileTypeRegistry.lookup('test_document.pdf');
      expect(info, isNotNull);
      expect(info!.mimeType, equals('application/pdf'));
      expect(info.isViewableInApp, isTrue);
      expect(info.isEditableInApp, isTrue);
      expect(FileTypeRegistry.isPdf('doc.pdf'), isTrue);
    });

    test('Correctly identifies Word DOCX and in-app viewing capabilities', () {
      final info = FileTypeRegistry.lookup('/storage/emulated/0/report.docx');
      expect(info, isNotNull);
      expect(info!.mimeType, equals('application/vnd.openxmlformats-officedocument.wordprocessingml.document'));
      expect(info.isViewableInApp, isTrue);
      expect(FileTypeRegistry.isWord('report.docx'), isTrue);
    });

    test('Correctly identifies Spreadsheets and Presentations', () {
      final xlsxInfo = FileTypeRegistry.lookup('budget.xlsx');
      expect(xlsxInfo?.mimeType, equals('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'));
      expect(xlsxInfo?.displayName, equals('Excel Spreadsheet'));

      final pptxInfo = FileTypeRegistry.lookup('deck.pptx');
      expect(pptxInfo?.mimeType, equals('application/vnd.openxmlformats-officedocument.presentationml.presentation'));
      expect(pptxInfo?.displayName, equals('PowerPoint Presentation'));
    });

    test('Correctly identifies Images and in-app viewability', () {
      final pngInfo = FileTypeRegistry.lookup('photo.png');
      expect(pngInfo?.isViewableInApp, isTrue);
      expect(FileTypeRegistry.isImage('photo.png'), isTrue);
      expect(FileTypeRegistry.isImage('receipt.jpg'), isTrue);
      expect(FileTypeRegistry.isImage('banner.webp'), isTrue);
    });
  });

  group('UserModel Role & RBAC Permissions', () {
    test('Standard USER role is not admin', () {
      final user = UserModel(
        id: 'u1',
        email: 'user@example.com',
        role: 'USER',
      );
      expect(user.isAdmin, isFalse);
      expect(user.isMainAdmin, isFalse);
    });

    test('TEAM_ADMIN role has admin access but is not main admin', () {
      final teamAdmin = UserModel(
        id: 'u2',
        email: 'teamadmin@example.com',
        role: 'TEAM_ADMIN',
      );
      expect(teamAdmin.isAdmin, isTrue);
      expect(teamAdmin.isMainAdmin, isFalse);
    });

    test('MAIN_ADMIN role has full administrative access', () {
      final mainAdmin = UserModel(
        id: 'u3',
        email: 'mainadmin@example.com',
        role: 'MAIN_ADMIN',
      );
      expect(mainAdmin.isAdmin, isTrue);
      expect(mainAdmin.isMainAdmin, isTrue);
    });
  });

  group('Admin Models & Deserialization', () {
    test('AdminDashboardStats parses JSON correctly', () {
      final json = {
        'totalUsers': 45,
        'activeUsers': 42,
        'deactivatedUsers': 3,
        'planBreakdown': {
          'free': 30,
          'pro': 12,
          'enterprise': 3,
        },
        'totalDocuments': 180,
        'totalStorageBytes': '52428800',
        'totalAuditLogs': 95,
        'system': {
          'nodeVersion': 'v20.18.0',
          'uptimeSeconds': 12450,
          'databaseStatus': 'ONLINE',
          'timestamp': '2026-11-20T10:00:00Z',
        },
        'recentUsers': [
          {
            'id': 'usr-1',
            'email': 'alice@example.com',
            'fullName': 'Alice Smith',
            'role': 'USER',
            'isActive': true,
            'storagePlan': 'PRO',
            'storageUsedBytes': '1048576',
            'createdAt': '2026-11-20T08:00:00Z',
          }
        ],
      };

      final stats = AdminDashboardStats.fromJson(json);
      expect(stats.totalUsers, equals(45));
      expect(stats.activeUsers, equals(42));
      expect(stats.freeUsers, equals(30));
      expect(stats.proUsers, equals(12));
      expect(stats.enterpriseUsers, equals(3));
      expect(stats.totalDocuments, equals(180));
      expect(stats.nodeVersion, equals('v20.18.0'));
      expect(stats.databaseStatus, equals('ONLINE'));
      expect(stats.recentUsers.length, equals(1));
      expect(stats.recentUsers.first.email, equals('alice@example.com'));
    });
  });

  group('Voice Assistant & TTS Service', () {
    test('TTS Service singleton initialized with stopped state', () {
      final tts = TextToSpeechService();
      expect(tts, isNotNull);
      expect(tts.state, equals(TtsState.stopped));
      expect(tts.isPlaying, isFalse);
    });
  });
}
