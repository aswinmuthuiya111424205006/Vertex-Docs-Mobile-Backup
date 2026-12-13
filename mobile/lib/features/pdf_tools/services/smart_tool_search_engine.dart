import 'dart:math';

import '../../../core/search/search_index_manager.dart';
import '../../../core/search/unified_search_service.dart';
import '../models/pdf_tool_registry.dart';

/// Filter dimensions available inside the PDF & Document Tools Filter Bottom Sheet.
enum ToolSearchFilter {
  allTools('All Tools'),
  pdfTools('PDF Tools'),
  imageTools('Image Tools'),
  wordTools('Word Tools'),
  excelTools('Excel Tools'),
  powerpointTools('PowerPoint Tools'),
  conversionTools('Conversion Tools'),
  securityTools('Security Tools'),
  ocrTools('OCR Tools'),
  local('LOCAL'),
  online('ONLINE'),
  favorites('Favorites'),
  recentlyUsed('Recently Used');

  final String label;
  const ToolSearchFilter(this.label);

  bool get isDomainFilter =>
      this == pdfTools ||
      this == imageTools ||
      this == wordTools ||
      this == excelTools ||
      this == powerpointTools ||
      this == conversionTools ||
      this == securityTools ||
      this == ocrTools;

  bool get isAvailabilityFilter => this == local || this == online;
  bool get isPersonalFilter => this == favorites || this == recentlyUsed;
}

/// Identifies why a tool matched a search query (ordered highest -> lowest relevance).
enum ToolMatchReason {
  exactName('Exact match'),
  exactKeyword('Keyword match'),
  partialName('Name match'),
  synonym('Intent match'),
  description('Description match'),
  fuzzy('Similar spelling'),
  filterOnly('Filtered');

  final String label;
  const ToolMatchReason(this.label);
}

/// Lightweight metadata descriptor supplied by UI or tests to the search engine.
class SearchableToolDescriptor<T> {
  final T payload;
  final String title;
  final String description;
  final String categoryName;
  final PdfToolCategory category;
  final String badge;
  final List<String> inputFormats;
  final List<String> outputFormats;

  const SearchableToolDescriptor({
    required this.payload,
    required this.title,
    required this.description,
    required this.categoryName,
    required this.category,
    this.badge = 'ACTIVE LOCAL TOOL',
    this.inputFormats = const [],
    this.outputFormats = const [],
  });
}

class ToolSearchResult<T> {
  final T tool;
  final String title;
  final double score;
  final ToolMatchReason matchReason;
  final bool isOnline;
  final List<String> matchedTerms;
  final Set<ToolSearchFilter> filters;
  final int usageCount;

  const ToolSearchResult({
    required this.tool,
    required this.title,
    required this.score,
    required this.matchReason,
    required this.isOnline,
    this.matchedTerms = const [],
    this.filters = const {},
    this.usageCount = 0,
  });
}

class ToolSearchResponse<T> {
  final List<ToolSearchResult<T>> results;
  final List<String> suggestedToolNames;
  final List<String> alternativeKeywords;
  final List<String> relatedCategories;
  final int elapsedMicroseconds;

  const ToolSearchResponse({
    required this.results,
    this.suggestedToolNames = const [],
    this.alternativeKeywords = const [],
    this.relatedCategories = const [],
    this.elapsedMicroseconds = 0,
  });
}

class _CompiledToolIndex<T> {
  final SearchableToolDescriptor<T> descriptor;
  final String titleLower;
  final List<String> titleTokens;
  final String descLower;
  final String categoryLower;
  final List<String> exactKeywords;
  final List<String> synonymPhrases;
  final List<String> synonymTokens;
  final List<String> formatTokens;
  final bool isOnline;
  final Set<ToolSearchFilter> domainFilters;

  _CompiledToolIndex({
    required this.descriptor,
    required this.titleLower,
    required this.titleTokens,
    required this.descLower,
    required this.categoryLower,
    required this.exactKeywords,
    required this.synonymPhrases,
    required this.synonymTokens,
    required this.formatTokens,
    required this.isOnline,
    required this.domainFilters,
  });
}

/// Offline-first, cached smart search engine for all Vertex Docs PDF & Document tools.
/// Supports exact, prefix, partial, keyword/format, intent/synonym, and fuzzy typo matching
/// typically completing across 74+ tools in < 2 ms without network requests.
class SmartToolSearchEngine<T> {
  final SearchIndexManager<SearchableToolDescriptor<T>> _sharedIndexManager =
      SearchIndexManager<SearchableToolDescriptor<T>>();
  String _cacheSignature = '';
  List<_CompiledToolIndex<T>> _index = const [];
  final Map<String, List<String>> _formatLookup = _buildRegistryFormatMap();

  SearchIndexManager<SearchableToolDescriptor<T>> get indexManager =>
      _sharedIndexManager;

  static Map<String, List<String>> _buildRegistryFormatMap() {
    final map = <String, List<String>>{};
    for (final def in PdfToolRegistry.tools) {
      map[def.name.toLowerCase()] = [
        ...def.inputExtensions.map((e) => e.toLowerCase()),
        ...def.outputExtensions.map((e) => e.toLowerCase()),
      ];
    }
    return map;
  }

  static const Set<String> _onlineToolTitles = {
    'ai pdf summarizer',
    'pdf translator',
    'pdf to markdown',
    'vertex ai assistant',
    'ai document history',
    'ai question generator',
    'request signatures',
  };

  static const Set<String> _stopWords = {
    'a',
    'an',
    'and',
    'by',
    'document',
    'documents',
    'doc',
    'docs',
    'file',
    'files',
    'for',
    'from',
    'in',
    'into',
    'make',
    'my',
    'of',
    'on',
    'or',
    'page',
    'pages',
    'pdf',
    'the',
    'to',
    'with',
  };

  /// Rich curated intent, action, synonym, and format index mapped by normalized tool title.
  static const Map<String, List<String>> _toolIntentDictionary = {
    'merge pdf': [
      'merge',
      'combine',
      'combine pdf',
      'join',
      'join documents',
      'join pdf',
      'concatenate',
      'append',
      'put together',
      'unify',
      'stitch pdf',
    ],
    'split pdf': [
      'split',
      'divide',
      'separate',
      'break apart',
      'cut pdf',
      'extract single pages',
      'burst pdf',
    ],
    'remove pages': [
      'remove pages',
      'delete pages',
      'drop pages',
      'erase pages',
      'cut out pages',
    ],
    'extract pages': [
      'extract pages',
      'pull pages',
      'save specific pages',
      'export pages',
      'separate range',
    ],
    'organize pdf': [
      'organize',
      'reorder',
      'rearrange',
      'sort pages',
      'move pages',
      'drag pages',
    ],
    'scan to pdf': [
      'scan',
      'camera scan',
      'receipt scan',
      'photo scan',
      'paper to pdf',
      'document scanner',
      'convert image to pdf',
      'ocr',
    ],
    'alternate & mix pdf': [
      'alternate',
      'mix',
      'interleave',
      'odd even',
      'duplex scan combine',
    ],
    'split by bookmarks': [
      'split bookmarks',
      'outline split',
      'chapters split',
    ],
    'split in half': ['split half', 'bisect', 'halve page', 'two up split'],
    'split by size': [
      'split size',
      'max mb',
      'chunk mb',
      'email attachment size',
    ],
    'split by text': [
      'split text',
      'keyword split',
      'delimiter split',
      'invoice split',
    ],
    'n-up pdf': [
      'nup',
      'n-up',
      'multiple pages per sheet',
      '2-up',
      '4-up',
      'handout layout',
    ],
    'booklet creation': [
      'booklet',
      'pamphlet',
      'magazine layout',
      'saddle stitch',
      'fold print',
    ],
    'reverse page order': [
      'reverse',
      'flip order',
      'backwards',
      'last to first',
    ],
    'compress pdf': [
      'compress',
      'reduce',
      'reduce size',
      'reduce pdf size',
      'make pdf smaller',
      'make smaller',
      'shrink',
      'shrink pdf',
      'optimize size',
      'smaller file',
      'mb to kb',
      'lightweight pdf',
    ],
    'repair pdf': [
      'repair',
      'fix',
      'corrupt',
      'broken pdf',
      'damaged pdf',
      'recover pdf',
      'unreadable',
    ],
    'ocr pdf': [
      'ocr',
      'optical character recognition',
      'searchable pdf',
      'scan text',
      'recognize text',
      'read scanned text',
      'copy text from scan',
    ],
    'grayscale pdf': [
      'grayscale',
      'greyscale',
      'black and white',
      'monochrome',
      'b&w',
      'save ink',
    ],
    'jpg to pdf': [
      'jpg to pdf',
      'jpeg to pdf',
      'png to pdf',
      'image to pdf',
      'convert image to pdf',
      'pictures to pdf',
      'photo to pdf',
      'photos to pdf',
      'jpg',
      'png',
      'jpeg',
      'webp',
    ],
    'word to pdf': [
      'word to pdf',
      'docx to pdf',
      'doc to pdf',
      'convert word',
      'microsoft word to pdf',
      'docx',
      'doc',
    ],
    'powerpoint to pdf': [
      'powerpoint to pdf',
      'ppt to pdf',
      'pptx to pdf',
      'slides to pdf',
      'presentation to pdf',
      'pptx',
      'ppt',
    ],
    'excel to pdf': [
      'excel to pdf',
      'xlsx to pdf',
      'xls to pdf',
      'spreadsheet to pdf',
      'workbook to pdf',
      'xlsx',
      'xls',
    ],
    'html to pdf': ['html to pdf', 'webpage to pdf', 'web page', 'html'],
    'txt to pdf': [
      'txt to pdf',
      'text to pdf',
      'plain text',
      'notepad to pdf',
      'txt',
    ],
    'rtf to pdf': ['rtf to pdf', 'rich text to pdf', 'rtf'],
    'hwp to pdf': ['hwp to pdf', 'hwpx to pdf', 'hangul', 'hwp', 'hwpx'],
    'epub to pdf': ['epub to pdf', 'ebook to pdf', 'kindle', 'epub'],
    'zip to pdf': ['zip to pdf', 'archive to pdf', 'unzip to pdf', 'zip'],
    'csv to pdf': [
      'csv to pdf',
      'tsv to pdf',
      'comma separated',
      'table to pdf',
      'csv',
      'tsv',
    ],
    'pages to pdf': ['pages to pdf', 'apple pages', 'mac pages', 'pages'],
    'odt to pdf': [
      'odt to pdf',
      'opendocument text',
      'libreoffice writer',
      'odt',
    ],
    'ods to pdf': ['ods to pdf', 'opendocument spreadsheet', 'calc', 'ods'],
    'pdf to jpg': [
      'pdf to jpg',
      'pdf to jpeg',
      'pdf to image',
      'pdf to pictures',
      'convert pdf to jpg',
      'save pages as images',
      'jpg',
    ],
    'pdf to word': [
      'pdf to word',
      'pdf to docx',
      'pdf to doc',
      'convert pdf to word',
      'editable word',
      'docx',
      'word',
    ],
    'pdf to powerpoint': [
      'pdf to powerpoint',
      'pdf to pptx',
      'pdf to ppt',
      'pdf to slides',
      'presentation',
      'pptx',
    ],
    'pdf to excel': [
      'pdf to excel',
      'pdf to xlsx',
      'pdf to spreadsheet',
      'pdf to table',
      'xlsx',
      'csv',
    ],
    'pdf to pdf/a': [
      'pdf/a',
      'pdfa',
      'archival pdf',
      'iso compliance',
      'long term archive',
    ],
    'extract images': [
      'extract images',
      'extract photos',
      'extract pictures',
      'export images',
      'pull images',
      'get pictures from pdf',
      'png',
      'jpg',
    ],
    'extract images from pdf': [
      'extract images',
      'extract photos',
      'extract pictures',
      'export images',
      'pull images',
      'png',
      'jpg',
    ],
    'pdf to text': [
      'pdf to text',
      'pdf to txt',
      'extract text',
      'plain text',
      'txt',
    ],
    'pdf to png': ['pdf to png', 'transparent png', 'lossless image', 'png'],
    'rotate pdf': [
      'rotate',
      'rotate page',
      'turn page',
      'orientation',
      '90 degrees',
      '180 degrees',
      'portrait landscape',
      'fix sideways',
    ],
    'add page numbers': [
      'page numbers',
      'number pages',
      'pagination',
      'footer numbers',
    ],
    'add watermark': [
      'watermark',
      'add watermark',
      'remove watermark',
      'confidential stamp',
      'draft overlay',
      'brand text overlay',
    ],
    'crop pdf': ['crop', 'trim margins', 'cut borders', 'remove white space'],
    'edit pdf': [
      'edit pdf',
      'modify text',
      'whiteout',
      'erase content',
      'add links',
      'text box',
    ],
    'add images & stamps': [
      'add image',
      'insert photo',
      'rubber stamp',
      'logo stamp',
      'insert picture',
    ],
    'add shapes': [
      'shapes',
      'rectangle',
      'circle',
      'arrow',
      'line drawing',
      'box',
    ],
    'pdf forms': [
      'forms',
      'fill form',
      'acroform',
      'interactive fields',
      'checkboxes',
    ],
    'flatten pdf': [
      'flatten',
      'lock annotations',
      'bake form fields',
      'merge layers',
    ],
    'bates numbering': [
      'bates',
      'legal indexing',
      'sequential prefix',
      'discovery stamp',
    ],
    'create bookmarks': ['bookmarks', 'table of contents', 'toc', 'outline'],
    'edit pdf metadata': [
      'metadata',
      'author',
      'title tag',
      'keywords',
      'subject',
      'properties',
    ],
    'header & footer': [
      'header',
      'footer',
      'running header',
      'document title margin',
    ],
    'remove annotations': [
      'remove annotations',
      'strip comments',
      'clear markup',
      'clean highlights',
    ],
    'deskew pdf': [
      'deskew',
      'straighten scan',
      'tilted page',
      'align crooked scan',
    ],
    'resize pdf': [
      'resize',
      'paper size',
      'a4',
      'letter',
      'legal',
      'scale page',
    ],
    'flip pdf': ['flip', 'mirror', 'invert horizontally', 'mirror vertically'],
    'protect pdf': [
      'protect',
      'lock',
      'password protect',
      'encrypt',
      'aes-256',
      'restrict access',
      'security password',
    ],
    'unlock pdf': [
      'unlock',
      'remove password',
      'decrypt',
      'unprotect',
      'clear security',
    ],
    'sign pdf': [
      'sign',
      'sign document',
      'signature',
      'e-sign',
      'esign',
      'draw signature',
      'autograph',
      'digital signature',
    ],
    'redact pdf': [
      'redact',
      'blackout',
      'censor',
      'hide sensitive info',
      'mask pii',
      'remove watermark',
    ],
    'compare pdf': [
      'compare',
      'diff',
      'differences',
      'side by side',
      'find changes',
      'revision',
    ],
    'ai pdf summarizer': [
      'summarize',
      'summary',
      'tldr',
      'brief',
      'abstract',
      'key takeaways',
      'executive summary',
    ],
    'pdf translator': [
      'translate',
      'translator',
      'translate document',
      'language conversion',
      'tamil',
      'hindi',
      'spanish',
      'french',
      'multilingual',
    ],
    'pdf to markdown': [
      'markdown',
      'md',
      'llm text',
      'headings to markdown',
      'readme',
    ],
    'vertex ai assistant': [
      'ai chat',
      'ask document',
      'chatbot',
      'assistant',
      'qa',
      'citations',
    ],
    'ai document history': [
      'ai history',
      'past summaries',
      'translation archive',
      'ai log',
    ],
    'word & document editor': [
      'word editor',
      'docx editor',
      'write document',
      'rich text editor',
      'edit docx',
      'word processor',
      'a4 writer',
    ],
    'pdf annotator': [
      'annotate',
      'highlight',
      'markup',
      'sticky notes',
      'draw notes',
    ],
    'pdf reader': [
      'read',
      'viewer',
      'night mode reader',
      'view pdf',
      'open pdf',
    ],
    'share pdf': ['share', 'send pdf', 'export', 'whatsapp', 'email pdf'],
    'request signatures': [
      'request signatures',
      'send for signature',
      'multi signer',
      'collect signatures',
      'signing workflow',
      'audit trail',
    ],
    'ai question generator': [
      'questions',
      'quiz',
      'exam prep',
      'study guide',
      'flashcards',
      'mcq',
    ],
    'automated workflows': [
      'automation',
      'workflow',
      'rules',
      'batch auto',
      'pipeline',
    ],
  };

  /// Primary single-action exact keywords per tool (Priority 2: Exact Keyword match).
  static const Map<String, List<String>> _primaryExactKeywords = {
    'merge pdf': ['merge'],
    'split pdf': ['split'],
    'compress pdf': ['compress'],
    'ocr pdf': ['ocr'],
    'jpg to pdf': ['jpg to pdf'],
    'pdf to word': ['pdf to word'],
    'pdf to excel': ['pdf to excel'],
    'pdf to powerpoint': ['pdf to powerpoint'],
    'extract images': ['extract images'],
    'extract images from pdf': ['extract images'],
    'rotate pdf': ['rotate'],
    'add watermark': ['watermark'],
    'protect pdf': ['protect', 'encrypt'],
    'unlock pdf': ['unlock', 'decrypt'],
    'sign pdf': ['sign', 'signature', 'sign document'],
    'pdf translator': ['translate', 'translator'],
  };

  /// Curated fallback popular tool titles used alongside real local usage frequencies.
  static const List<String> defaultPopularToolTitles = [
    'Merge PDF',
    'Compress PDF',
    'PDF to Word',
    'Sign PDF',
    'OCR PDF',
    'Protect PDF',
    'JPG to PDF',
    'PDF Translator',
  ];

  void _ensureIndexBuilt(List<SearchableToolDescriptor<T>> tools) {
    final sig =
        '${tools.length}|${tools.isNotEmpty ? tools.first.title : ''}|${tools.isNotEmpty ? tools.last.title : ''}';
    if (sig == _cacheSignature && _index.isNotEmpty) return;

    final compiled = <_CompiledToolIndex<T>>[];
    for (final item in tools) {
      final titleLower = item.title.trim().toLowerCase();
      final titleTokens = _tokenize(titleLower);
      final descLower = item.description.trim().toLowerCase();
      final catLower = item.categoryName.trim().toLowerCase();
      final registryFormats = _formatLookup[titleLower] ?? const <String>[];
      final formatTokens = <String>{
        ...item.inputFormats.map((f) => f.toLowerCase()),
        ...item.outputFormats.map((f) => f.toLowerCase()),
        ...registryFormats,
      }.toList();

      final synonymPhrases =
          _toolIntentDictionary[titleLower] ?? const <String>[];
      final synonymTokenSet = <String>{};
      for (final p in synonymPhrases) {
        synonymTokenSet.addAll(_tokenize(p));
      }

      final isOnline =
          _onlineToolTitles.contains(titleLower) ||
          item.badge.toUpperCase().contains('ONLINE');

      final domains = _deriveDomainFilters(
        item,
        titleLower,
        descLower,
        formatTokens,
      );

      final exactKws = <String>{
        ...(_primaryExactKeywords[titleLower] ?? const <String>[]),
        ...formatTokens,
      }.toList();

      compiled.add(
        _CompiledToolIndex<T>(
          descriptor: item,
          titleLower: titleLower,
          titleTokens: titleTokens,
          descLower: descLower,
          categoryLower: catLower,
          exactKeywords: exactKws,
          synonymPhrases: synonymPhrases,
          synonymTokens: synonymTokenSet.toList(),
          formatTokens: formatTokens,
          isOnline: isOnline,
          domainFilters: domains,
        ),
      );
    }

    _index = compiled;
    _cacheSignature = sig;
  }

  static Set<ToolSearchFilter> _deriveDomainFilters<T>(
    SearchableToolDescriptor<T> item,
    String titleLower,
    String descLower,
    List<String> formatTokens,
  ) {
    final set = <ToolSearchFilter>{};

    if (item.category != PdfToolCategory.edit ||
        titleLower.contains('pdf') ||
        titleLower == 'extract images' ||
        titleLower == 'bates numbering' ||
        titleLower == 'header & footer' ||
        titleLower == 'remove annotations' ||
        titleLower == 'create bookmarks' ||
        titleLower == 'booklet creation' ||
        titleLower == 'remove pages' ||
        titleLower == 'extract pages' ||
        titleLower == 'reverse page order' ||
        titleLower == 'add page numbers' ||
        titleLower == 'add watermark' ||
        titleLower == 'add images & stamps' ||
        titleLower == 'add shapes' ||
        titleLower == 'request signatures') {
      set.add(ToolSearchFilter.pdfTools);
    }

    if (titleLower.contains('jpg') ||
        titleLower.contains('png') ||
        titleLower.contains('image') ||
        titleLower.contains('scan') ||
        titleLower.contains('grayscale') ||
        formatTokens.any((f) => f == 'jpg' || f == 'jpeg' || f == 'png')) {
      set.add(ToolSearchFilter.imageTools);
    }

    if (titleLower.contains('word') ||
        titleLower.contains('rtf') ||
        titleLower.contains('odt') ||
        titleLower.contains('txt') ||
        titleLower.contains('pages') ||
        formatTokens.any(
          (f) => f == 'doc' || f == 'docx' || f == 'odt' || f == 'rtf',
        )) {
      set.add(ToolSearchFilter.wordTools);
    }

    if (titleLower.contains('excel') ||
        titleLower.contains('csv') ||
        titleLower.contains('ods') ||
        formatTokens.any(
          (f) => f == 'xls' || f == 'xlsx' || f == 'csv' || f == 'ods',
        )) {
      set.add(ToolSearchFilter.excelTools);
    }

    if (titleLower.contains('powerpoint') ||
        formatTokens.any((f) => f == 'ppt' || f == 'pptx')) {
      set.add(ToolSearchFilter.powerpointTools);
    }

    if (item.category == PdfToolCategory.convert ||
        item.category == PdfToolCategory.convertToPdf ||
        item.category == PdfToolCategory.convertFromPdf) {
      set.add(ToolSearchFilter.conversionTools);
    }

    if (item.category == PdfToolCategory.security ||
        titleLower == 'zip to pdf') {
      set.add(ToolSearchFilter.securityTools);
    }

    if (titleLower.contains('ocr') ||
        titleLower.contains('scan') ||
        titleLower.contains('deskew') ||
        titleLower.contains('markdown') ||
        descLower.contains('ocr')) {
      set.add(ToolSearchFilter.ocrTools);
    }

    return set;
  }

  /// Searches and ranks all registered tools offline in < 5 ms.
  ToolSearchResponse<T> search({
    required List<SearchableToolDescriptor<T>> tools,
    required String query,
    Set<ToolSearchFilter> activeFilters = const {},
    Set<String> favoriteTitles = const {},
    List<String> recentTitles = const [],
    Map<String, int> usageCounts = const {},
  }) {
    final sw = Stopwatch()..start();
    _ensureIndexBuilt(tools);

    final rawClean = query.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final allTokens = _tokenize(rawClean);
    final meaningfulTokens = allTokens
        .where((t) => !_stopWords.contains(t))
        .toList();
    final effectiveTokens = meaningfulTokens.isNotEmpty
        ? meaningfulTokens
        : allTokens;

    final domainSelected = activeFilters.where((f) => f.isDomainFilter).toSet();
    final availabilitySelected = activeFilters
        .where((f) => f.isAvailabilityFilter)
        .toSet();
    final requireFav = activeFilters.contains(ToolSearchFilter.favorites);
    final requireRecent = activeFilters.contains(ToolSearchFilter.recentlyUsed);

    final matches = <ToolSearchResult<T>>[];

    for (final entry in _index) {
      // 1. Apply structured filters cleanly
      if (domainSelected.isNotEmpty &&
          !entry.domainFilters.any(domainSelected.contains)) {
        continue;
      }
      if (availabilitySelected.isNotEmpty) {
        final matchLocal =
            availabilitySelected.contains(ToolSearchFilter.local) &&
            !entry.isOnline;
        final matchOnline =
            availabilitySelected.contains(ToolSearchFilter.online) &&
            entry.isOnline;
        if (!matchLocal && !matchOnline) continue;
      }
      if (requireFav && !favoriteTitles.contains(entry.descriptor.title)) {
        continue;
      }
      if (requireRecent && !recentTitles.contains(entry.descriptor.title)) {
        continue;
      }

      final usageBoost = min(usageCounts[entry.descriptor.title] ?? 0, 25);

      if (rawClean.isEmpty) {
        matches.add(
          ToolSearchResult<T>(
            tool: entry.descriptor.payload,
            title: entry.descriptor.title,
            score: 100.0 + usageBoost,
            matchReason: ToolMatchReason.filterOnly,
            isOnline: entry.isOnline,
            filters: entry.domainFilters,
            usageCount: usageCounts[entry.descriptor.title] ?? 0,
          ),
        );
        continue;
      }

      final eval = _scoreEntry(entry, rawClean, effectiveTokens);
      if (eval != null) {
        matches.add(
          ToolSearchResult<T>(
            tool: entry.descriptor.payload,
            title: entry.descriptor.title,
            score: eval.score + usageBoost * 0.5,
            matchReason: eval.reason,
            isOnline: entry.isOnline,
            matchedTerms: eval.matchedTerms,
            filters: entry.domainFilters,
            usageCount: usageCounts[entry.descriptor.title] ?? 0,
          ),
        );
      }
    }

    matches.sort((a, b) {
      final scoreCmp = b.score.compareTo(a.score);
      if (scoreCmp != 0) return scoreCmp;
      return a.title.compareTo(b.title);
    });

    if (matches.isEmpty && rawClean.isNotEmpty) {
      final suggestions = _buildNoResultSuggestions(rawClean, effectiveTokens);
      sw.stop();
      return ToolSearchResponse<T>(
        results: const [],
        suggestedToolNames: suggestions.tools,
        alternativeKeywords: suggestions.keywords,
        relatedCategories: suggestions.categories,
        elapsedMicroseconds: sw.elapsedMicroseconds,
      );
    }

    sw.stop();
    return ToolSearchResponse<T>(
      results: matches,
      elapsedMicroseconds: sw.elapsedMicroseconds,
    );
  }

  ({double score, ToolMatchReason reason, List<String> matchedTerms})?
  _scoreEntry(
    _CompiledToolIndex<T> entry,
    String query,
    List<String> queryTokens,
  ) {
    final matchedTerms = <String>{};

    // Priority 1: Exact tool name match (1000)
    if (entry.titleLower == query) {
      matchedTerms.addAll(queryTokens);
      return (
        score: 1000.0,
        reason: ToolMatchReason.exactName,
        matchedTerms: matchedTerms.toList(),
      );
    }

    // Priority 2: Exact primary keyword / format match (880 - 940)
    if (entry.exactKeywords.contains(query)) {
      matchedTerms.addAll(queryTokens);
      return (
        score: 920.0,
        reason: ToolMatchReason.exactKeyword,
        matchedTerms: matchedTerms.toList(),
      );
    }

    // Priority 3: Prefix or partial tool name match (680 - 820)
    if (entry.titleLower.startsWith(query)) {
      matchedTerms.add(query);
      return (
        score: 820.0,
        reason: ToolMatchReason.partialName,
        matchedTerms: matchedTerms.toList(),
      );
    }
    if (entry.titleLower.contains(query)) {
      matchedTerms.add(query);
      return (
        score: 760.0,
        reason: ToolMatchReason.partialName,
        matchedTerms: matchedTerms.toList(),
      );
    }

    // Token-wise title coverage
    if (queryTokens.isNotEmpty) {
      int titleTokenHits = 0;
      bool allExact = true;
      bool allPrefix = true;
      for (final qt in queryTokens) {
        final hitExact = entry.titleTokens.contains(qt);
        final hitPrefix =
            hitExact || entry.titleTokens.any((tt) => tt.startsWith(qt));
        final hitSub =
            hitPrefix || entry.titleTokens.any((tt) => tt.contains(qt));
        if (hitSub) {
          titleTokenHits++;
          matchedTerms.add(qt);
          if (!hitExact) allExact = false;
          if (!hitPrefix) allPrefix = false;
        }
      }
      if (titleTokenHits == queryTokens.length) {
        return (
          score: allExact ? 800.0 : (allPrefix ? 720.0 : 680.0),
          reason: ToolMatchReason.partialName,
          matchedTerms: matchedTerms.toList(),
        );
      }
    }

    // Priority 4: Multi-phrase / token synonym or intent match (520 - 650)
    if (entry.synonymPhrases.contains(query)) {
      matchedTerms.addAll(queryTokens);
      return (
        score: 650.0,
        reason: ToolMatchReason.synonym,
        matchedTerms: matchedTerms.toList(),
      );
    }
    for (final synPhrase in entry.synonymPhrases) {
      if (synPhrase.contains(query) ||
          (synPhrase.length >= 4 && query.contains(synPhrase))) {
        matchedTerms.addAll(queryTokens);
        return (
          score: 630.0,
          reason: ToolMatchReason.synonym,
          matchedTerms: matchedTerms.toList(),
        );
      }
    }

    // For explicit directional conversion queries ("jpg to pdf"), avoid loose single-format expansion
    final isExplicitConversionQuery = RegExp(r'^[a-z0-9/]+\s+to\s+[a-z0-9/]+$')
        .hasMatch(query);

    if (queryTokens.isNotEmpty) {
      final combinedTokens = <String>{
        ...entry.titleTokens,
        ...entry.synonymTokens,
        if (!isExplicitConversionQuery) ...entry.formatTokens,
      };
      int synHits = 0;
      for (final qt in queryTokens) {
        final ok = combinedTokens.any((ct) => ct == qt || ct.startsWith(qt));
        if (ok) {
          synHits++;
          matchedTerms.add(qt);
        }
      }
      if (synHits == queryTokens.length) {
        return (
          score: 580.0,
          reason: ToolMatchReason.synonym,
          matchedTerms: matchedTerms.toList(),
        );
      }
      if (queryTokens.length >= 2 &&
          synHits >= queryTokens.length - 1 &&
          synHits >= 1) {
        // Check if remaining token also matches description
        final descCovered = queryTokens.every(
          (qt) =>
              combinedTokens.any((ct) => ct.startsWith(qt)) ||
              entry.descLower.contains(qt),
        );
        if (descCovered) {
          matchedTerms.addAll(queryTokens);
          return (
            score: 520.0,
            reason: ToolMatchReason.synonym,
            matchedTerms: matchedTerms.toList(),
          );
        }
      }
    }

    // Priority 5: Description or category match (380 - 460)
    if (entry.descLower.contains(query)) {
      matchedTerms.add(query);
      return (
        score: 460.0,
        reason: ToolMatchReason.description,
        matchedTerms: matchedTerms.toList(),
      );
    }
    if (queryTokens.isNotEmpty &&
        queryTokens.every(
          (qt) =>
              entry.descLower.contains(qt) || entry.categoryLower.contains(qt),
        )) {
      matchedTerms.addAll(queryTokens);
      return (
        score: 410.0,
        reason: ToolMatchReason.description,
        matchedTerms: matchedTerms.toList(),
      );
    }

    // Priority 6: Fuzzy Damerau-Levenshtein spelling match (200 - 310)
    if (queryTokens.isNotEmpty) {
      final vocab = <String>{
        ...entry.titleTokens,
        ...entry.synonymTokens,
        if (!isExplicitConversionQuery) ...entry.formatTokens,
      };
      int fuzzyHits = 0;
      int totalEditPenalty = 0;
      bool matchedTitleToken = false;

      for (final qt in queryTokens) {
        if (qt.length < 3) continue;
        final maxDist = qt.length <= 4 ? 1 : 2;
        int bestDist = 99;
        String? bestVocab;

        for (final cand in vocab) {
          if ((cand.length - qt.length).abs() > maxDist) continue;
          final d = _damerauLevenshtein(qt, cand);
          if (d <= maxDist && d < bestDist) {
            bestDist = d;
            bestVocab = cand;
            if (d == 0) break;
          }
        }
        if (bestVocab != null && bestDist <= maxDist) {
          fuzzyHits++;
          totalEditPenalty += bestDist;
          matchedTerms.add(bestVocab);
          if (entry.titleTokens.contains(bestVocab)) {
            matchedTitleToken = true;
          }
        }
      }

      final longTokensCount = queryTokens.where((t) => t.length >= 3).length;
      if (longTokensCount > 0 && fuzzyHits == longTokensCount) {
        final bonus = matchedTitleToken ? 40.0 : 0.0;
        return (
          score: (290.0 + bonus - totalEditPenalty * 25.0).clamp(180.0, 340.0),
          reason: ToolMatchReason.fuzzy,
          matchedTerms: matchedTerms.toList(),
        );
      }
    }

    return null;
  }

  ({List<String> tools, List<String> keywords, List<String> categories})
  _buildNoResultSuggestions(String rawQuery, List<String> queryTokens) {
    final scoredNames = <MapEntry<String, int>>[];
    final catSet = <String>{};

    for (final entry in _index) {
      int bestDist = _damerauLevenshtein(rawQuery, entry.titleLower);
      for (final tt in entry.titleTokens) {
        for (final qt in queryTokens) {
          final d = _damerauLevenshtein(qt, tt);
          if (d < bestDist) bestDist = d;
        }
      }
      scoredNames.add(MapEntry(entry.descriptor.title, bestDist));
    }

    scoredNames.sort((a, b) => a.value.compareTo(b.value));
    final tools = scoredNames.take(4).map((e) => e.key).toList();
    for (final entry in _index) {
      if (tools.contains(entry.descriptor.title)) {
        catSet.add(entry.descriptor.categoryName);
      }
    }

    return (
      tools: tools,
      keywords: const [
        'merge',
        'compress',
        'pdf to word',
        'sign',
        'ocr',
        'rotate',
      ],
      categories: catSet.take(3).toList(),
    );
  }

  /// Returns popular tools dynamically boosted by usage frequency.
  List<SearchableToolDescriptor<T>> getPopularTools(
    List<SearchableToolDescriptor<T>> tools, {
    Map<String, int> usageCounts = const {},
    int limit = 6,
  }) {
    final scored = <MapEntry<SearchableToolDescriptor<T>, int>>[];
    for (final t in tools) {
      final freq = usageCounts[t.title] ?? 0;
      final defaultIdx = defaultPopularToolTitles.indexOf(t.title);
      final defaultBoost = defaultIdx >= 0 ? (20 - defaultIdx * 2) : 0;
      scored.add(MapEntry(t, freq * 10 + defaultBoost));
    }
    scored.sort((a, b) => b.value.compareTo(a.value));
    return scored.take(limit).map((e) => e.key).toList();
  }

  static List<String> _tokenize(String input) {
    return UnifiedSearchService.tokenize(input, preserveSlash: true);
  }

  /// Bounded Damerau-Levenshtein edit distance delegated to centralized [UnifiedSearchService].
  static int _damerauLevenshtein(String a, String b) {
    return UnifiedSearchService.damerauLevenshtein(a, b);
  }
}
