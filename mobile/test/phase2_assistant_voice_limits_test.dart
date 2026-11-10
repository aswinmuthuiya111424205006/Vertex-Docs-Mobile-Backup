import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/network/api_exceptions.dart';
import 'package:vertexdoxs/features/ai_assistant/models/ai_message_model.dart';
import 'package:vertexdoxs/features/ai_assistant/models/assistant_usage_model.dart';
import 'package:vertexdoxs/features/ai_assistant/providers/ai_assistant_provider.dart';
import 'package:vertexdoxs/features/ai_assistant/services/speech_recognition_service.dart';

class MockAiAssistantProvider extends AiAssistantProvider {
  @override
  Future<void> loadConversations() async {}

  @override
  Future<void> loadUsage() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Phase 2: Assistant Usage Model & Quota Tests', () {
    test('AssistantUsageModel parses full backend payload correctly', () {
      final json = {
        'plan': 'FREE',
        'tierName': 'Free Tier',
        'date': '2026-11-10',
        'usage': {
          'messagesUsed': 15,
          'messagesRemaining': 5,
          'dailyMessageLimit': 20,
          'messageLimitReached': false,
          'voiceMinutesUsed': 3.5,
          'voiceMinutesRemaining': 1.5,
          'dailyVoiceMinutes': 5.0,
          'voiceLimitReached': false,
          'recommendationsUsed': 15,
          'dailyRecommendations': 20,
          'summariesUsed': 1,
          'dailySummaries': 3,
          'workflowsUsed': 0,
          'dailyWorkflows': 2,
        },
        'resetAt': '2026-11-11T00:00:00.000Z',
        'upgradeAvailable': true,
      };

      final usage = AssistantUsageModel.fromJson(json);

      expect(usage.plan, 'FREE');
      expect(usage.tierName, 'Free Tier');
      expect(usage.isPro, isFalse);
      expect(usage.messagesUsed, 15);
      expect(usage.messagesRemaining, 5);
      expect(usage.dailyMessageLimit, 20);
      expect(usage.messageLimitReached, isFalse);
      expect(usage.voiceMinutesUsed, 3.5);
      expect(usage.voiceMinutesRemaining, 1.5);
      expect(usage.dailyVoiceMinutes, 5.0);
      expect(usage.voiceLimitReached, isFalse);
      expect(usage.messageProgress, closeTo(0.75, 0.01));
      expect(usage.voiceProgress, closeTo(0.70, 0.01));
      expect(usage.upgradeAvailable, isTrue);
      expect(usage.resetAt.isUtc, isTrue);
    });

    test('AssistantUsageModel parses PRO plan correctly', () {
      final json = {
        'plan': 'PRO_MONTHLY',
        'tierName': 'Vertex Pro Monthly',
        'date': '2026-11-10',
        'usage': {
          'messagesUsed': 42,
          'messagesRemaining': 158,
          'dailyMessageLimit': 200,
          'messageLimitReached': false,
          'voiceMinutesUsed': 12.0,
          'voiceMinutesRemaining': 48.0,
          'dailyVoiceMinutes': 60.0,
          'voiceLimitReached': false,
          'recommendationsUsed': 42,
          'dailyRecommendations': 200,
          'summariesUsed': 8,
          'dailySummaries': 50,
          'workflowsUsed': 3,
          'dailyWorkflows': 30,
        },
        'resetAt': '2026-11-11T00:00:00.000Z',
        'upgradeAvailable': false,
      };

      final usage = AssistantUsageModel.fromJson(json);

      expect(usage.plan, 'PRO_MONTHLY');
      expect(usage.isPro, isTrue);
      expect(usage.messagesRemaining, 158);
      expect(usage.dailyMessageLimit, 200);
      expect(usage.dailyVoiceMinutes, 60.0);
      expect(usage.upgradeAvailable, isFalse);
    });

    test('AssistantUsageModel initialFree factory has safe defaults', () {
      final free = AssistantUsageModel.initialFree();

      expect(free.plan, 'FREE');
      expect(free.isPro, isFalse);
      expect(free.dailyMessageLimit, 20);
      expect(free.dailyVoiceMinutes, 5.0);
      expect(free.messagesUsed, 0);
      expect(free.upgradeAvailable, isTrue);
    });

    test('UsageLimitReachedException parses from ApiException rawBody', () {
      final apiException = ApiException(
        statusCode: 429,
        errorType: 'USAGE_LIMIT_REACHED',
        message: 'Daily AI message quota exceeded (20/20 messages).',
        rawBody: {
          'code': 'USAGE_LIMIT_REACHED',
          'message': 'Daily AI message quota exceeded (20/20 messages).',
          'limitType': 'MESSAGES',
          'used': 20,
          'limit': 20,
          'resetAt': '2026-11-11T00:00:00.000Z',
          'upgradeAvailable': true,
        },
      );

      final ex = UsageLimitReachedException.fromApiException(apiException);

      expect(ex.code, 'USAGE_LIMIT_REACHED');
      expect(ex.limitType, 'MESSAGES');
      expect(ex.used, 20);
      expect(ex.limit, 20);
      expect(ex.upgradeAvailable, isTrue);
      expect(ex.message, contains('20/20'));
      expect(ex.resetAt, isNotNull);
    });
  });

  group('Phase 2: Speech Recognition Service & Locales Tests', () {
    test('SpeechRecognitionService singleton initializes with default locale', () {
      final service = SpeechRecognitionService();
      expect(service, isNotNull);
      expect(service.state, VoiceRecordingState.idle);
      expect(service.isListening, isFalse);
      expect(service.selectedLocaleId, 'en_US');

      // Test switching to Tamil
      service.setLocale('ta_IN');
      expect(service.selectedLocaleId, 'ta_IN');

      // Reset
      service.setLocale('en_US');
      expect(service.selectedLocaleId, 'en_US');
    });
  });

  group('Phase 2: AI Assistant Provider Integration Tests', () {
    test('Provider tracks voice recording state and quota flags', () {
      final provider = MockAiAssistantProvider();

      expect(provider.isListening, isFalse);
      expect(provider.selectedLocale, 'en_US');
      expect(provider.isLimitReached, isFalse);
      expect(provider.isVoiceLimitReached, isFalse);

      provider.setLocale('ta_IN');
      expect(provider.selectedLocale, 'ta_IN');

      // Test quota error clearing
      provider.clearQuotaError();
      expect(provider.quotaLimitError, isNull);
    });

    test('AiMessageModel handles workflow steps and navigation routes', () {
      final json = {
        'id': 'msg_rec_1',
        'conversationId': 'conv_123',
        'sender': 'ASSISTANT',
        'content': 'I recommend using PDF Merge to combine your files.',
        'navigationRoute': '/pdf_tools',
        'workflowSteps': [
          {
            'stepNumber': 1,
            'name': 'Select PDF Files',
            'navigationRoute': '/pdf_tools',
            'description': 'Pick files from Vault or Device',
          },
          {
            'stepNumber': 2,
            'name': 'Merge and Reorder',
            'navigationRoute': '/pdf_tools',
            'description': 'Arrange pages in desired order',
          },
        ],
        'clarificationQuestions': [
          'Do you want to compress after merging?',
          'Do you need password protection?',
        ],
        'createdAt': '2026-11-10T10:00:00.000Z',
      };

      final msg = AiMessageModel.fromJson(json);

      expect(msg.isAssistant, isTrue);
      expect(msg.navigationRoute, '/pdf_tools');
      expect(msg.workflowSteps, isNotNull);
      expect(msg.workflowSteps!.length, 2);
      expect(msg.workflowSteps!.first['name'], 'Select PDF Files');
      expect(msg.clarificationQuestions, isNotNull);
      expect(msg.clarificationQuestions!.length, 2);
      expect(msg.clarificationQuestions!.first, contains('compress'));
    });
  });
}
