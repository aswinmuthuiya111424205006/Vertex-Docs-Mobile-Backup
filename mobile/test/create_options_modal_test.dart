import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vertexdoxs/features/dashboard/widgets/create_options_modal.dart';

void main() {
  group('CreateOptionsModal Overflow and Responsiveness Tests', () {
    testWidgets(
      'Renders all four option cards on standard screen (412x915) with zero overflow',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => CreateOptionsModal.show(context),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );

        // Tap to open modal bottom sheet
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // Verify title & description
        expect(find.text('Create or Import Document'), findsOneWidget);
        expect(
          find.text('Choose how you would like to initiate your new document'),
          findsOneWidget,
        );

        // Verify all 4 option titles are present in the widget tree
        expect(find.text('Blank Document'), findsOneWidget);
        expect(find.text('From Template'), findsOneWidget);
        expect(find.text('Import Existing File'), findsOneWidget);
        expect(find.text('Scan from Camera or Gallery'), findsOneWidget);

        // Verify no RenderFlex overflow exception was caught
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Renders cleanly on a constrained small screen height (360x520) without overflow and allows vertical scroll',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 520);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => CreateOptionsModal.show(context),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // Check for zero RenderFlex overflow
        expect(tester.takeException(), isNull);

        // Ensure SingleChildScrollView exists
        final scrollView = find.byType(SingleChildScrollView);
        expect(scrollView, findsOneWidget);

        // Drag up to scroll down
        await tester.drag(scrollView, const Offset(0, -200));
        await tester.pumpAndSettle();

        // 4th option is fully visible and accessible
        expect(find.text('Scan from Camera or Gallery'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Option 4 is tappable and dismisses the bottom sheet',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => CreateOptionsModal.show(context),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        // Tap Option 4: Scan from Camera or Gallery
        await tester.tap(find.text('Scan from Camera or Gallery'));
        await tester.pump(); // Start pop/push transition
        await tester.pump(const Duration(milliseconds: 300));

        // Bottom sheet should dismiss
        expect(find.text('Create or Import Document'), findsNothing);
      },
    );
  });
}
