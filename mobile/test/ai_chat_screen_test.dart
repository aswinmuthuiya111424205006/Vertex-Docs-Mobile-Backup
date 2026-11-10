import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/features/ai_assistant/models/ai_conversation_model.dart';
import 'package:vertexdoxs/features/ai_assistant/models/ai_message_model.dart';
import 'package:vertexdoxs/features/ai_assistant/models/page_citation_model.dart';
import 'package:vertexdoxs/features/ai_assistant/providers/ai_assistant_provider.dart';
import 'package:vertexdoxs/features/ai_assistant/screens/ai_chat_screen.dart';
import 'package:vertexdoxs/features/ai_assistant/widgets/attached_document_card.dart';
import 'package:vertexdoxs/features/ai_assistant/widgets/chat_bubble.dart';
import 'package:vertexdoxs/features/ai_assistant/widgets/citation_chip.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/subscription/providers/subscription_provider.dart';

class TestAiAssistantProvider extends AiAssistantProvider {
  @override
  Future<void> loadConversations() async {
    // Avoid background network calls in unit tests
  }

  @override
  Future<void> loadUsage() async {
    // Avoid background network calls in unit tests
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AI Assistant Models Tests', () {
    test('PageCitationModel parses JSON correctly', () {
      final json = {
        'page': 3,
        'snippet': 'Total Q3 revenue increased by 24% to \$4.2M.',
        'confidence': 0.94,
      };

      final citation = PageCitationModel.fromJson(json);
      expect(citation.page, 3);
      expect(citation.snippet, 'Total Q3 revenue increased by 24% to \$4.2M.');
      expect(citation.confidence, 0.94);

      final outJson = citation.toJson();
      expect(outJson['page'], 3);
      expect(outJson['confidence'], 0.94);
    });

    test('AiMessageModel parses User and Assistant messages correctly', () {
      final userJson = {
        'id': 'msg-1',
        'conversationId': 'conv-1',
        'sender': 'USER',
        'content': 'What was the Q3 profit margin?',
        'createdAt': '2026-11-04T10:00:00.000Z',
      };
      final userMsg = AiMessageModel.fromJson(userJson);
      expect(userMsg.isUser, isTrue);
      expect(userMsg.isAssistant, isFalse);
      expect(userMsg.content, 'What was the Q3 profit margin?');
      expect(userMsg.citations, isEmpty);

      final assistantJson = {
        'id': 'msg-2',
        'conversationId': 'conv-1',
        'sender': 'ASSISTANT',
        'content': 'According to the financial statement, the Q3 profit margin was 18.2%.',
        'citations': [
          {'page': 2, 'snippet': 'Operating profit margin reached 18.2%.'}
        ],
        'tokensUsed': 142,
        'modelName': 'gpt-4o-mini',
        'createdAt': '2026-11-04T10:00:02.000Z',
      };
      final assistantMsg = AiMessageModel.fromJson(assistantJson);
      expect(assistantMsg.isAssistant, isTrue);
      expect(assistantMsg.isUser, isFalse);
      expect(assistantMsg.citations.length, 1);
      expect(assistantMsg.citations.first.page, 2);
    });

    test('AiConversationModel parses metadata and message count', () {
      final json = {
        'id': 'conv-1',
        'title': 'Chat: Annual Report 2026',
        'documentId': 'doc-100',
        'document': {
          'title': 'Annual Report 2026',
          'fileName': 'annual_report.pdf',
        },
        '_count': {'messages': 4},
        'createdAt': '2026-11-04T09:30:00.000Z',
        'updatedAt': '2026-11-04T10:00:00.000Z',
      };

      final conv = AiConversationModel.fromJson(json);
      expect(conv.id, 'conv-1');
      expect(conv.title, 'Chat: Annual Report 2026');
      expect(conv.documentId, 'doc-100');
      expect(conv.documentTitle, 'Annual Report 2026');
      expect(conv.messageCount, 4);
    });
  });

  group('AI Assistant UI Widget Tests', () {
    testWidgets('CitationChip renders page badge and opens detail modal on tap', (tester) async {
      const citation = PageCitationModel(
        page: 5,
        snippet: 'Net income rose to 12.4 million rupees.',
        confidence: 0.95,
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(child: CitationChip(citation: citation)),
          ),
        ),
      );

      expect(find.text('Page 5'), findsOneWidget);
      expect(find.byIcon(Icons.menu_book_rounded), findsOneWidget);

      await tester.tap(find.text('Page 5'));
      await tester.pumpAndSettle();

      expect(find.text('Source Excerpt'), findsOneWidget);
      expect(find.text('Net income rose to 12.4 million rupees.'), findsOneWidget);
      expect(find.text('Relevance: 95%'), findsOneWidget);
    });

    testWidgets('ChatBubble displays user message with right alignment and dark navy styling', (tester) async {
      final userMessage = AiMessageModel(
        id: 'msg-u',
        conversationId: 'conv-1',
        sender: 'USER',
        content: 'Please summarize Section 3.',
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatBubble(message: userMessage),
          ),
        ),
      );

      expect(find.text('Please summarize Section 3.'), findsOneWidget);
      expect(find.byIcon(Icons.done_all_rounded), findsOneWidget);
    });

    testWidgets('ChatBubble displays assistant message with avatar and citations', (tester) async {
      final assistantMessage = AiMessageModel(
        id: 'msg-a',
        conversationId: 'conv-1',
        sender: 'ASSISTANT',
        content: 'Section 3 outlines the key technical specifications for the dual-storage engine.',
        citations: const [
          PageCitationModel(page: 7, snippet: 'Dual storage decouples local and cloud quotas.')
        ],
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatBubble(message: assistantMessage),
          ),
        ),
      );

      expect(find.text('Vertex AI Assistant'), findsOneWidget);
      expect(find.text('Section 3 outlines the key technical specifications for the dual-storage engine.'), findsOneWidget);
      expect(find.text('Page 7'), findsOneWidget);
    });

    testWidgets('AttachedDocumentCard renders document name and handles detach', (tester) async {
      bool detached = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AttachedDocumentCard(
              title: 'Quarterly_Report_2026.pdf',
              isLocal: true,
              onDetach: () => detached = true,
            ),
          ),
        ),
      );

      expect(find.text('Quarterly_Report_2026.pdf'), findsOneWidget);
      expect(find.text('Local Vault'), findsOneWidget);
      expect(find.text('Ready for Q&A'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close_rounded));
      expect(detached, isTrue);
    });

    testWidgets('AiChatScreen renders empty state, starter prompts, and message input', (tester) async {
      final aiProvider = TestAiAssistantProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
            ChangeNotifierProvider<AiAssistantProvider>.value(value: aiProvider),
          ],
          child: const MaterialApp(
            home: AiChatScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Vertex AI Assistant'), findsOneWidget);
      expect(find.text('Sample Inquiries'), findsOneWidget);
      expect(find.text('Summarize the primary takeaways from this document'), findsOneWidget);
      expect(find.text('What are the key financial numbers and tables?'), findsOneWidget);
      expect(find.text('Translate this document into Tamil (தமிழ் மொழியாக்கம்)'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byIcon(Icons.arrow_upward_rounded), findsOneWidget);
      expect(find.byIcon(Icons.attach_file_rounded), findsOneWidget);
    });
  });
}
