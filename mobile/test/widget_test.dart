import 'package:flutter_test/flutter_test.dart';
import 'package:vertexdoxs/app.dart';

void main() {
  testWidgets(
    'Vertex Docs smoke test - renders app and verifies splash branding',
    (WidgetTester tester) async {
      await tester.pumpWidget(const VertexDocsApp());

      // Initial frame renders splash branding
      expect(find.text('VERTEX DOCS'), findsOneWidget);
      expect(find.text('Your Documents. One Secure Place.'), findsOneWidget);

      // Advance clock past the splash timeout timer
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
    },
  );
}
