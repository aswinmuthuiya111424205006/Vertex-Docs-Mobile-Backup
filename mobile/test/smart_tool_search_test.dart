import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/merge_pdf_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/screens/pdf_tools_screen.dart';
import 'package:vertexdoxs/features/pdf_tools/services/smart_tool_search_engine.dart';
import 'package:vertexdoxs/features/pdf_tools/services/tool_search_preferences.dart';
import 'package:vertexdoxs/features/pdf_tools/widgets/smart_tool_search_panel.dart';

List<SearchableToolDescriptor<String>> _build74TestDescriptors() {
  final list = PdfToolRegistry.tools
      .map(
        (d) => SearchableToolDescriptor<String>(
          payload: d.name,
          title: d.name,
          description: d.description,
          categoryName: d.categoryName,
          category: d.category,
          badge: d.badgeText,
          inputFormats: d.inputExtensions,
          outputFormats: d.outputExtensions,
        ),
      )
      .toList();

  // Include the extra 4 UI tools present on PdfToolsScreen so count mirrors all 74 tools
  const extras = [
    (
      title: 'Word & Document Editor',
      desc: 'Draft, format, and design documents on an interactive A4 canvas',
      catName: 'Edit PDF',
      cat: PdfToolCategory.edit,
      badge: 'ACTIVE LOCAL TOOL',
    ),
    (
      title: 'Request Signatures',
      desc: 'Invite recipients, position fields & track audit log',
      catName: 'PDF Security',
      cat: PdfToolCategory.security,
      badge: 'ACTIVE TOOL',
    ),
    (
      title: 'AI Question Generator',
      desc: 'Generate curriculum Q&A grounded in document text',
      catName: 'PDF Intelligence',
      cat: PdfToolCategory.intelligence,
      badge: 'ACTIVE TOOL',
    ),
    (
      title: 'Automated Workflows',
      desc: 'Create rules to auto-compress, watermark & index on import',
      catName: 'Edit PDF',
      cat: PdfToolCategory.edit,
      badge: 'AUTOMATION SUITE',
    ),
  ];

  final existing = list.map((e) => e.title.toLowerCase()).toSet();
  for (final e in extras) {
    if (!existing.contains(e.title.toLowerCase())) {
      list.add(
        SearchableToolDescriptor<String>(
          payload: e.title,
          title: e.title,
          description: e.desc,
          categoryName: e.catName,
          category: e.cat,
          badge: e.badge,
        ),
      );
    }
  }
  return list;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('SmartToolSearchEngine Unit Tests', () {
    final engine = SmartToolSearchEngine<String>();
    final tools = _build74TestDescriptors();

    test('Exact searches rank exact tool name #1 with exactName reason', () {
      for (final title in ['Merge PDF', 'PDF to Word', 'Compress PDF', 'Sign PDF']) {
        final resp = engine.search(tools: tools, query: title);
        expect(resp.results, isNotEmpty);
        expect(resp.results.first.title, equals(title));
        expect(resp.results.first.matchReason, equals(ToolMatchReason.exactName));
      }
    });

    test('Natural language intent & synonym queries resolve to expected tools', () {
      final cases = <String, String>{
        'merge': 'Merge PDF',
        'combine pdf': 'Merge PDF',
        'join documents': 'Merge PDF',
        'reduce pdf size': 'Compress PDF',
        'make pdf smaller': 'Compress PDF',
        'pdf to word': 'PDF to Word',
        'extract images': 'Extract Images',
        'remove watermark': 'Add Watermark',
        'sign document': 'Sign PDF',
        'rotate page': 'Rotate PDF',
        'convert image to pdf': 'JPG to PDF',
        'translate document': 'PDF Translator',
      };

      for (final entry in cases.entries) {
        final resp = engine.search(tools: tools, query: entry.key);
        expect(
          resp.results,
          isNotEmpty,
          reason: 'Expected non-empty results for "${entry.key}"',
        );
        expect(
          resp.results.first.title,
          equals(entry.value == 'Extract Images'
              ? 'Extract Images from PDF'
              : entry.value),
          reason: 'Query "${entry.key}" should rank "${entry.value}" #1',
        );
      }
    });

    test('Fuzzy matching handles common spelling mistakes accurately', () {
      expect(engine.search(tools: tools, query: 'mrege').results.first.title, equals('Merge PDF'));
      expect(engine.search(tools: tools, query: 'compres').results.first.title, equals('Compress PDF'));
      expect(engine.search(tools: tools, query: 'rotat').results.first.title, equals('Rotate PDF'));
      expect(engine.search(tools: tools, query: 'trnslate').results.first.title, equals('PDF Translator'));
    });

    test('Ranking priority places exact > partial > description > fuzzy', () {
      final exact = engine.search(tools: tools, query: 'Merge PDF').results.first;
      final partial = engine.search(tools: tools, query: 'merg').results.first;
      final syn = engine.search(tools: tools, query: 'combine pdf').results.first;
      final fuzzy = engine.search(tools: tools, query: 'mrege').results.first;

      expect(exact.score, greaterThan(partial.score));
      expect(partial.score, greaterThan(syn.score));
      expect(syn.score, greaterThan(fuzzy.score));
    });

    test('Multi-filter combinations narrow results correctly', () {
      // Security + LOCAL excludes Request Signatures (ONLINE)
      final secLocal = engine.search(
        tools: tools,
        query: '',
        activeFilters: {ToolSearchFilter.securityTools, ToolSearchFilter.local},
      );
      expect(secLocal.results.any((r) => r.title == 'Protect PDF'), isTrue);
      expect(secLocal.results.any((r) => r.title == 'Request Signatures'), isFalse);

      // Favorites + OCR
      final favOcr = engine.search(
        tools: tools,
        query: '',
        activeFilters: {ToolSearchFilter.ocrTools, ToolSearchFilter.favorites},
        favoriteTitles: {'OCR PDF', 'Merge PDF'},
      );
      expect(favOcr.results.map((r) => r.title).toList(), equals(['OCR PDF']));

      // Word Tools
      final word = engine.search(
        tools: tools,
        query: '',
        activeFilters: {ToolSearchFilter.wordTools},
      );
      expect(word.results.any((r) => r.title == 'Word to PDF'), isTrue);
      expect(word.results.any((r) => r.title == 'PDF to Word'), isTrue);
    });

    test('No-result query generates similar tool & keyword suggestions cleanly', () {
      final resp = engine.search(tools: tools, query: 'qqqzzzznonexistent');
      expect(resp.results, isEmpty);
      expect(resp.suggestedToolNames, isNotEmpty);
      expect(resp.alternativeKeywords, isNotEmpty);
      expect(resp.relatedCategories, isNotEmpty);
    });

    test('Offline search across all tools completes under 50ms', () {
      // Warm cache
      engine.search(tools: tools, query: 'merge');
      final resp = engine.search(tools: tools, query: 'reduce pdf size');
      expect(resp.results, isNotEmpty);
      expect(resp.elapsedMicroseconds, lessThan(50000));
    });

    test('Highlighting produces highlighted spans for matching terms', () {
      final spans = buildHighlightedTextSpans(
        text: 'Merge PDF Documents',
        terms: ['merge', 'doc'],
        baseStyle: const TextStyle(fontWeight: FontWeight.normal),
        highlightStyle: const TextStyle(fontWeight: FontWeight.bold),
      );
      expect(spans.length, greaterThanOrEqualTo(3));
      expect(spans.where((s) => s.style?.fontWeight == FontWeight.bold).length, equals(2));
    });
  });

  group('ToolSearchPreferences Unit Tests', () {
    test('Persists recent searches, respects privacy pause, and clears history', () async {
      final updated = await ToolSearchPreferences.recordSearchQuery(
        'combine pdf',
        historyEnabled: true,
      );
      expect(updated, equals(['combine pdf']));

      final updated2 = await ToolSearchPreferences.recordSearchQuery(
        'sign document',
        historyEnabled: true,
      );
      expect(updated2, equals(['sign document', 'combine pdf']));

      await ToolSearchPreferences.setHistoryEnabled(false);
      expect(await ToolSearchPreferences.getRecentSearches(), isEmpty);

      final blocked = await ToolSearchPreferences.recordSearchQuery(
        'private query',
        historyEnabled: false,
      );
      expect(blocked, isEmpty);
    });
  });

  group('PdfToolsScreen Smart Search Widget Integration Tests', () {
    testWidgets('Placeholder, empty-focus suggestions, live search, View All toggle, Filter sheet, No Results & Tool Navigation',
        (tester) async {
      tester.view.physicalSize = const Size(540, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const MaterialApp(home: PdfToolsScreen()),
      );
      await tester.pumpAndSettle();

      // 1. Placeholder matches requirement
      expect(
        find.text('Search tools, actions or file formats...'),
        findsOneWidget,
      );

      // 2. Focusing empty search field shows suggestions panel
      await tester.tap(find.byKey(const ValueKey('smart_tool_search_input')));
      await tester.pumpAndSettle();
      expect(find.text('Recent Searches'), findsOneWidget);
      expect(find.text('Popular Tools'), findsOneWidget);
      expect(find.text('Suggested Categories'), findsOneWidget);

      // 3. Typing natural language synonym hits debounced live results & highlights
      await tester.enterText(
        find.byKey(const ValueKey('smart_tool_search_input')),
        'combine pdf',
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.byType(SmartSearchResultCard), findsWidgets);
      expect(find.text('LOCAL'), findsWidgets);

      // 4. Max 5 results shown initially with "View all" toggle for broad query
      await tester.enterText(
        find.byKey(const ValueKey('smart_tool_search_input')),
        'pdf',
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.byType(SmartSearchResultCard), findsNWidgets(5));
      expect(find.textContaining('View all'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.textContaining('View all'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('View all'));
      await tester.pumpAndSettle();
      expect(
        find.byType(SmartSearchResultCard).evaluate().length,
        greaterThan(5),
      );

      // 5. No-results state with suggestions and Clear Search action
      await tester.enterText(
        find.byKey(const ValueKey('smart_tool_search_input')),
        'xyznonexistenttool99',
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.text('No matching tools found.'), findsOneWidget);
      expect(find.text('Clear Search'), findsOneWidget);

      await tester.tap(find.text('Clear Search'));
      await tester.pumpAndSettle();
      expect(find.text('ORGANIZE PDF'), findsWidgets);

      // 6. Filter bottom sheet applies multi-filters (Favorites + ONLINE)
      await tester.tap(find.byKey(const ValueKey('smart_tool_search_filter_btn')));
      await tester.pumpAndSettle();
      expect(find.text('Filter Tools'), findsOneWidget);
      await tester.tap(find.text('ONLINE'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply Filters'));
      await tester.pumpAndSettle();
      expect(find.text('ONLINE'), findsWidgets);

      // Clear active filter chip bar
      await tester.tap(find.text('Clear All'));
      await tester.pumpAndSettle();

      // 7. Search "merge", open result card, verify actual MergePdfScreen launches
      await tester.enterText(
        find.byKey(const ValueKey('smart_tool_search_input')),
        'merge',
      );
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SmartSearchResultCard).first);
      await tester.pumpAndSettle();
      expect(find.byType(MergePdfScreen), findsOneWidget);
    });
  });
}
