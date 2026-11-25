import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/core/theme/ai_agent_theme.dart';
import 'package:vertexdoxs/features/ai_assistant/models/ai_message_model.dart';
import 'package:vertexdoxs/features/ai_assistant/providers/ai_assistant_provider.dart';
import 'package:vertexdoxs/features/ai_assistant/screens/vertex_ai_dashboard_screen.dart';
import 'package:vertexdoxs/features/ai_assistant/widgets/ai_agent_header.dart';
import 'package:vertexdoxs/features/ai_assistant/widgets/chat_bubble.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/subscription/providers/subscription_provider.dart';

class MockAiAssistantTestProvider extends AiAssistantProvider {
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

  Widget createHarness({
    required Widget child,
    required Brightness brightness,
    Size size = const Size(1080, 2400),
  }) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => DocumentProvider()),
        ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
        ChangeNotifierProvider<AiAssistantProvider>(
          create: (_) => MockAiAssistantTestProvider(),
        ),
      ],
      child: MaterialApp(
        theme: ThemeData(
          brightness: brightness,
          scaffoldBackgroundColor: brightness == Brightness.dark
              ? AiAgentTheme.backgroundDark
              : AiAgentTheme.backgroundLight,
        ),
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            padding: const EdgeInsets.only(top: 40, bottom: 24),
          ),
          child: child,
        ),
      ),
    );
  }

  group('JM Vertex Docs – 3-Screen Reference Matching Tests', () {
    testWidgets('Screen 1 – AI Agent Home layout, header and 6-tool grid', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        createHarness(
          child: const VertexAiDashboardScreen(animateHero: false),
          brightness: Brightness.light,
        ),
      );
      await tester.pumpAndSettle();

      // Header checks
      expect(find.byType(AiAgentHeader), findsOneWidget);
      expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
      expect(find.text('Vertex Docs AI'), findsAtLeastNWidgets(1));
      expect(find.text('AI AGENT'), findsOneWidget);
      expect(find.byIcon(Icons.notifications_outlined), findsOneWidget);

      // Hero checks
      expect(find.text('JM Vertex Docs AI'), findsAtLeastNWidgets(1));
      expect(find.text('Intelligent document assistant'), findsOneWidget);

      // Quick access tools checks (6 cards in 3 columns)
      expect(find.text('Convert PDF'), findsOneWidget);
      expect(find.text('Merge PDFs'), findsOneWidget);
      expect(find.text('Compress PDF'), findsOneWidget);
      expect(find.text('OCR & Extract'), findsOneWidget);
      expect(find.text('Translate'), findsOneWidget);
      expect(find.text('PDF Security'), findsOneWidget);

      // All 74 Tools button
      expect(find.text('All 74 Tools'), findsOneWidget);
      expect(find.byIcon(Icons.grid_view_rounded), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
    });

    testWidgets('Screen 2 – AI Chat (Light Theme) rendering, processing card & output card', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final userMsg = AiMessageModel(
        id: 'u1',
        conversationId: 'c1',
        sender: 'USER',
        content: 'Convert this quarterly financial report to Word document format.',
        createdAt: DateTime.now(),
      );

      final processingMsg = AiMessageModel(
        id: 'a1',
        conversationId: 'c1',
        sender: 'ASSISTANT',
        content: 'Executing PDF to Word conversion.',
        executionStage: 'Processing document structure',
        status: 'PROCESSING',
        toolCall: {
          'toolId': 'pdf_to_word',
          'toolName': 'PDF to Word Conversion',
        },
        modelName: 'qwen3:1.7b',
        createdAt: DateTime.now(),
      );

      final completedMsg = AiMessageModel(
        id: 'a2',
        conversationId: 'c1',
        sender: 'ASSISTANT',
        content: 'Your Word document is ready!',
        convertedFilePath: '/storage/vault/Financial_Report_Q3.docx',
        fileSizeBytes: 1048576,
        modelName: 'qwen3:1.7b',
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(
        createHarness(
          child: Scaffold(
            body: ListView(
              children: [
                ChatBubble(message: userMsg),
                ChatBubble(message: processingMsg),
                ChatBubble(message: completedMsg),
              ],
            ),
          ),
          brightness: Brightness.light,
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      // User bubble checks
      expect(find.text('Convert this quarterly financial report to Word document format.'), findsOneWidget);
      expect(find.byIcon(Icons.done_all_rounded), findsOneWidget);

      // Processing card checks
      expect(find.text('PDF to Word Conversion'), findsOneWidget);
      expect(find.text('Preparing file'), findsOneWidget);
      expect(find.text('Processing with Vertex Docs'), findsOneWidget);
      expect(find.text('Generating output'), findsOneWidget);

      // Completed output card checks
      expect(find.text('Conversion completed'), findsOneWidget);
      expect(find.text('Financial_Report_Q3.docx'), findsOneWidget);
      expect(find.textContaining('Word Document'), findsOneWidget);
      expect(find.text('Open File'), findsOneWidget);
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
    });

    testWidgets('Screen 3 – AI Chat (Dark Theme) rendering, colors & components', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final userMsg = AiMessageModel(
        id: 'u-dark',
        conversationId: 'c1',
        sender: 'USER',
        content: 'Summarize the legal liabilities in this agreement.',
        createdAt: DateTime.now(),
      );

      final assistantMsg = AiMessageModel(
        id: 'a-dark',
        conversationId: 'c1',
        sender: 'ASSISTANT',
        content: 'Here are the key liabilities identified in Section 8.',
        modelName: 'qwen3:1.7b',
        createdAt: DateTime.now(),
      );

      await tester.pumpWidget(
        createHarness(
          child: Scaffold(
            body: ListView(
              children: [
                ChatBubble(message: userMsg),
                ChatBubble(message: assistantMsg),
              ],
            ),
          ),
          brightness: Brightness.dark,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Summarize the legal liabilities in this agreement.'), findsOneWidget);
      expect(find.text('Here are the key liabilities identified in Section 8.'), findsOneWidget);
      expect(find.text('Vertex Docs AI'), findsOneWidget);
      expect(find.text('qwen3:1.7b'), findsOneWidget);
    });
  });
}
