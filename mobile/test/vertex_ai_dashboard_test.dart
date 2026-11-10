import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/features/ai_assistant/screens/vertex_ai_dashboard_screen.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildTestHarness(Widget child) {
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

  group('VertexAiDashboardScreen Widget Tests', () {
    testWidgets('Renders Vertex AI header, greeting and all 6 action cards', (tester) async {
      await tester.pumpWidget(buildTestHarness(const VertexAiDashboardScreen()));
      await tester.pump();

      // Header & Greeting
      expect(find.text('Vertex AI'), findsOneWidget);
      expect(find.text("Hello! I'm Vertex AI."), findsOneWidget);
      expect(find.text("What would you like to do with your document today?"), findsOneWidget);
      expect(find.text('What would you like to do?'), findsOneWidget);

      // Document selection section
      expect(find.text('Selected Document'), findsOneWidget);
      expect(find.text('Local Vault'), findsOneWidget);
      expect(find.text('Browse Files'), findsOneWidget);

      // All 6 Action Cards
      expect(find.text('Summarize My PDF'), findsOneWidget);
      expect(find.text('Translate My Document'), findsOneWidget);
      expect(find.text('Ask Questions About My PDF'), findsOneWidget);
      expect(find.text('Explain This PDF'), findsOneWidget);
      expect(find.text('Convert PDF to Markdown'), findsOneWidget);
      expect(find.text('Extract Important Information'), findsOneWidget);

      // Availability status
      expect(find.textContaining('Ready'), findsOneWidget);
    });
  });
}
