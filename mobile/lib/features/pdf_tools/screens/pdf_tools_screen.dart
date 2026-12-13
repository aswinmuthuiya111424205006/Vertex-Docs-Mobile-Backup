import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../ai_assistant/screens/ai_chat_screen.dart';
import '../../ai_assistant/services/speech_recognition_service.dart';
import '../../../core/search/search_filter_controller.dart';
import '../../../core/search/unified_search_service.dart';
import '../services/smart_tool_search_engine.dart';
import '../services/tool_search_preferences.dart';
import '../widgets/smart_tool_filter_sheet.dart';
import '../widgets/smart_tool_search_bar.dart';
import '../widgets/smart_tool_search_panel.dart';
import '../../editor/screens/word_editor_screen.dart';
import '../../pdf_intelligence/screens/ai_document_history_screen.dart';
import '../../pdf_intelligence/screens/ai_pdf_summarizer_screen.dart';
import '../../pdf_intelligence/screens/pdf_to_markdown_screen.dart';
import '../../pdf_intelligence/screens/pdf_translator_screen.dart';
import '../../profile/screens/workflows_management_sheet.dart';
import 'alternate_mix_screen.dart';
import 'add_image_pdf_screen.dart';
import 'add_shapes_pdf_screen.dart';
import 'bates_numbering_screen.dart';
import 'booklet_screen.dart';
import 'create_bookmarks_screen.dart';
import 'deskew_pdf_screen.dart';
import 'edit_metadata_screen.dart';
import 'extract_images_pdf_screen.dart';
import 'flatten_pdf_screen.dart';
import 'flip_pdf_screen.dart';
import 'grayscale_pdf_screen.dart';
import 'header_footer_screen.dart';
import 'nup_pdf_screen.dart';
import 'pdf_to_png_screen.dart';
import 'pdf_to_text_screen.dart';
import 'remove_annotations_screen.dart';
import 'resize_pdf_screen.dart';
import 'reverse_pages_screen.dart';
import 'compare_pdf_screen.dart';
import 'compress_pdf_screen.dart';
import 'crop_pdf_screen.dart';
import 'csv_to_pdf_screen.dart';
import 'edit_pdf_screen.dart';
import 'epub_to_pdf_screen.dart';
import 'excel_to_pdf_screen.dart';
import 'extract_pages_screen.dart';
import 'html_to_pdf_screen.dart';
import 'hwp_to_pdf_screen.dart';
import 'jpg_to_pdf_screen.dart';
import 'merge_pdf_screen.dart';
import 'ocr_pdf_screen.dart';
import 'ods_to_pdf_screen.dart';
import 'odt_to_pdf_screen.dart';
import 'organize_pdf_screen.dart';
import 'pages_to_pdf_screen.dart';
import 'rtf_to_pdf_screen.dart';
import 'txt_to_pdf_screen.dart';
import 'zip_to_pdf_screen.dart';
import 'pdf_annotator_screen.dart';
import 'pdf_reader_screen.dart';
import 'share_pdf_screen.dart';
import 'request_signatures_screen.dart';
import '../../pdf_intelligence/screens/ai_question_generator_screen.dart';
import 'page_numbers_screen.dart';
import 'pdf_forms_screen.dart';
import 'pdf_to_excel_screen.dart';
import 'pdf_to_jpg_screen.dart';
import 'pdf_to_pdfa_screen.dart';
import 'pdf_to_powerpoint_screen.dart';
import 'pdf_to_word_screen.dart';
import 'powerpoint_to_pdf_screen.dart';
import 'protect_pdf_screen.dart';
import 'redact_pdf_screen.dart';
import 'remove_pages_screen.dart';
import 'repair_pdf_screen.dart';
import 'rotate_pdf_screen.dart';
import 'scan_to_pdf_screen.dart';
import 'sign_pdf_screen.dart';
import 'split_by_bookmarks_screen.dart';
import 'split_in_half_screen.dart';
import 'split_by_size_screen.dart';
import 'split_by_text_screen.dart';
import 'split_pdf_screen.dart';
import 'unlock_pdf_screen.dart';
import 'watermark_pdf_screen.dart';
import 'word_to_pdf_screen.dart';
import '../models/pdf_tool_registry.dart';

export '../models/pdf_tool_registry.dart'
    show
        PdfToolCategory,
        PdfToolDefinition,
        PdfToolRegistry,
        ToolAvailability,
        ToolTier;

class PdfToolModel {
  final String title;
  final String subtitle;
  final String categoryName;
  final String badge;
  final bool isActive;
  final Color badgeColor;
  final IconData icon;
  final Color color;
  final PdfToolCategory category;
  final VoidCallback onTap;

  const PdfToolModel({
    required this.title,
    required this.subtitle,
    required this.categoryName,
    required this.badge,
    required this.isActive,
    required this.badgeColor,
    required this.icon,
    required this.color,
    required this.category,
    required this.onTap,
  });
}

class PdfToolsScreen extends StatefulWidget {
  final PdfToolCategory initialCategory;

  const PdfToolsScreen({super.key, this.initialCategory = PdfToolCategory.all});

  @override
  State<PdfToolsScreen> createState() => _PdfToolsScreenState();
}

class _PdfToolsScreenState extends State<PdfToolsScreen> {
  late PdfToolCategory _selectedCategory;
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final SmartToolSearchEngine<PdfToolModel> _searchEngine =
      SmartToolSearchEngine<PdfToolModel>();
  final SearchDebouncer _searchDebouncer = SearchDebouncer(
    delay: const Duration(milliseconds: 220),
  );
  final SearchFilterController<ToolSearchFilter> _filterController =
      SearchFilterController<ToolSearchFilter>(
        allFilterValue: ToolSearchFilter.allTools,
      );

  String _searchQuery = '';
  bool _showAllSearchResults = false;
  bool _isSearchFocused = false;
  bool _isVoiceListening = false;
  Set<ToolSearchFilter> get _activeFilters => _filterController.selectedFilters
      .where((f) => f != ToolSearchFilter.allTools)
      .toSet();
  set _activeFilters(Set<ToolSearchFilter> next) {
    _filterController.setFilters(next);
  }

  Set<String> _favoriteToolTitles = {};
  List<String> _recentToolTitles = [];
  List<String> _recentSearches = [];
  Map<String, int> _toolUsageCounts = {};
  bool _searchHistoryEnabled = true;

  @override
  void initState() {
    super.initState();
    _selectedCategory = widget.initialCategory;
    _searchFocusNode.addListener(_handleSearchFocusChange);
    _loadPreferences();
  }

  void _handleSearchFocusChange() {
    if (mounted && _isSearchFocused != _searchFocusNode.hasFocus) {
      setState(() => _isSearchFocused = _searchFocusNode.hasFocus);
    }
  }

  Future<void> _loadPreferences() async {
    final snapshot = await ToolSearchPreferences.loadAll();
    if (!mounted) return;
    setState(() {
      _favoriteToolTitles = snapshot.favoriteTitles;
      _recentToolTitles = snapshot.recentToolTitles;
      _recentSearches = snapshot.recentSearches;
      _toolUsageCounts = snapshot.usageCounts;
      _searchHistoryEnabled = snapshot.historyEnabled;
    });
  }

  Future<void> _toggleFavorite(String toolTitle) async {
    setState(() {
      if (_favoriteToolTitles.contains(toolTitle)) {
        _favoriteToolTitles.remove(toolTitle);
      } else {
        _favoriteToolTitles.add(toolTitle);
      }
    });
    await ToolSearchPreferences.saveFavorites(_favoriteToolTitles);
  }

  Future<void> _recordToolUsage(String toolTitle) async {
    setState(() {
      _recentToolTitles.remove(toolTitle);
      _recentToolTitles.insert(0, toolTitle);
      if (_recentToolTitles.length > ToolSearchPreferences.maxRecentTools) {
        _recentToolTitles = _recentToolTitles.sublist(
          0,
          ToolSearchPreferences.maxRecentTools,
        );
      }
      _toolUsageCounts[toolTitle] = (_toolUsageCounts[toolTitle] ?? 0) + 1;
    });
    if (_searchQuery.trim().isNotEmpty) {
      unawaited(_recordSearchTerm(_searchQuery.trim()));
    }
    await Future.wait([
      ToolSearchPreferences.saveRecentTools(_recentToolTitles),
      ToolSearchPreferences.saveUsageCounts(_toolUsageCounts),
    ]);
  }

  Future<void> _recordSearchTerm(String query) async {
    final updated = await ToolSearchPreferences.recordSearchQuery(
      query,
      historyEnabled: _searchHistoryEnabled,
    );
    if (mounted) {
      setState(() => _recentSearches = updated);
    }
  }

  void _onSearchInputChanged(String val) {
    _searchDebouncer.cancel();
    if (val.trim().isEmpty) {
      if (_searchQuery.isNotEmpty || _showAllSearchResults) {
        setState(() {
          _searchQuery = '';
          _showAllSearchResults = false;
        });
      } else {
        setState(() {});
      }
      return;
    }
    _searchDebouncer.run(() {
      if (!mounted) return;
      setState(() {
        _searchQuery = val;
        _showAllSearchResults = false;
      });
    });
  }

  void _applySearchImmediately(String val, {bool recordHistory = true}) {
    _searchDebouncer.cancel();
    if (_searchController.text != val) {
      _searchController.text = val;
      _searchController.selection = TextSelection.collapsed(offset: val.length);
    }
    setState(() {
      _searchQuery = val;
      _showAllSearchResults = false;
    });
    if (recordHistory && val.trim().isNotEmpty) {
      _recordSearchTerm(val.trim());
    }
  }

  void _clearSearchAndFilters({bool clearCategory = false}) {
    _searchDebouncer.cancel();
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _showAllSearchResults = false;
      if (clearCategory) {
        _selectedCategory = PdfToolCategory.all;
        _activeFilters = {};
      }
    });
  }

  Future<void> _openFilterSheet() async {
    _searchFocusNode.unfocus();
    final updated = await SmartToolFilterSheet.show(
      context,
      activeFilters: _activeFilters,
    );
    if (updated != null && mounted) {
      setState(() {
        _activeFilters = updated;
        _showAllSearchResults = false;
      });
    }
  }

  Future<void> _toggleVoiceSearch() async {
    final speech = SpeechRecognitionService();
    if (_isVoiceListening) {
      await speech.stopListening();
      if (mounted) setState(() => _isVoiceListening = false);
      return;
    }
    try {
      final available = await speech.initialize(
        onStatus: (status) {
          if (mounted && (status == 'done' || status == 'notListening')) {
            setState(() => _isVoiceListening = false);
          }
        },
        onError: (_) {
          if (mounted) setState(() => _isVoiceListening = false);
        },
      );
      if (!available || !mounted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Voice recognition is unavailable on this device.'),
            ),
          );
        }
        return;
      }
      setState(() => _isVoiceListening = true);
      await speech.startListening(
        onResult: (words, isFinal) {
          if (!mounted) return;
          _applySearchImmediately(words, recordHistory: isFinal);
          if (isFinal) {
            setState(() => _isVoiceListening = false);
          }
        },
        onError: (_) {
          if (mounted) setState(() => _isVoiceListening = false);
        },
      );
    } catch (_) {
      if (mounted) setState(() => _isVoiceListening = false);
    }
  }

  @override
  void dispose() {
    _searchDebouncer.dispose();
    _filterController.dispose();
    _searchFocusNode.removeListener(_handleSearchFocusChange);
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<PdfToolModel> _buildToolsList(BuildContext context) {
    return [
      // 1. Organize PDF (6 Tools)
      PdfToolModel(
        title: 'Merge PDF',
        subtitle: 'Combine multiple PDF files into one in custom order',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.call_merge_rounded,
        color: AppColors.primary,
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Merge PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const MergePdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Split PDF',
        subtitle: 'Extract individual pages or divide large documents',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.call_split_rounded,
        color: AppColors.primary,
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Split PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const SplitPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Remove Pages',
        subtitle: 'Permanently delete selected pages from your document',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.delete_sweep_rounded,
        color: AppColors.error,
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Remove Pages');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const RemovePagesScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Extract Pages',
        subtitle: 'Select specific page ranges and save as a new PDF',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.unfold_more_rounded,
        color: const Color(0xFF0D9488),
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Extract Pages');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const ExtractPagesScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Organize PDF',
        subtitle: 'Visually sort, rotate, duplicate, or delete document pages',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.auto_awesome_mosaic_rounded,
        color: AppColors.accentViolet,
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Organize PDF');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const OrganizePdfScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Scan to PDF',
        subtitle:
            'Capture camera photos or gallery images into a multi-page PDF',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.document_scanner_rounded,
        color: const Color(0xFFE11D48),
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Scan to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const ScanToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Alternate & Mix PDF',
        subtitle: 'Interleave two PDF documents page-by-page with reverse and odd/even rules',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.shuffle_rounded,
        color: AppColors.primary,
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Alternate & Mix PDF');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const AlternateMixScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Split by Bookmarks',
        subtitle: 'Partition document into separate files by embedded outline chapters',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.bookmarks_rounded,
        color: const Color(0xFF6366F1),
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Split by Bookmarks');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const SplitByBookmarksScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Split in Half',
        subtitle: 'Split document in half evenly or cut 2-up scanned pages vertically/horizontally',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.safety_divider_rounded,
        color: const Color(0xFF0EA5E9),
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Split in Half');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const SplitInHalfScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Split by Size',
        subtitle: 'Partition large PDF files into smaller chunks strictly staying under an MB limit',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.data_usage_rounded,
        color: const Color(0xFFF59E0B),
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Split by Size');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const SplitBySizeScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Split by Text',
        subtitle: 'Scan and split batch documents each time a specific keyword or regex occurs',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.find_in_page_rounded,
        color: const Color(0xFF10B981),
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Split by Text');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const SplitByTextScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'N-Up PDF',
        subtitle:
            'Combine 2, 4, 6, or 9 pages onto each sheet with custom margins',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.grid_view_rounded,
        color: AppColors.primary,
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('N-Up PDF');
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (ctx) => const NUpPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Booklet Creation',
        subtitle: 'Saddle-stitch folded printable imposition with fold guides',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.menu_book_rounded,
        color: const Color(0xFF8B5CF6),
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Booklet Creation');
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (ctx) => const BookletScreen()));
        },
      ),
      PdfToolModel(
        title: 'Reverse Page Order',
        subtitle: 'Invert page sequence (N...1) or flip duplex 2-page pairs',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.swap_vert_rounded,
        color: const Color(0xFF0EA5E9),
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Reverse Page Order');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const ReversePagesScreen()),
          );
        },
      ),

      // 2. Optimize PDF (3 Tools)
      PdfToolModel(
        title: 'Compress PDF',
        subtitle: 'Optimize streams and reduce file size with telemetry',
        categoryName: 'Optimize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.compress_rounded,
        color: const Color(0xFFD97706),
        category: PdfToolCategory.optimize,
        onTap: () {
          _recordToolUsage('Compress PDF');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const CompressPdfScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Repair PDF',
        subtitle: 'Detect corruption and rebuild damaged PDF structures',
        categoryName: 'Optimize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.build_circle_rounded,
        color: const Color(0xFFEA580C),
        category: PdfToolCategory.optimize,
        onTap: () {
          _recordToolUsage('Repair PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const RepairPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'OCR PDF',
        subtitle: 'Extract text from scanned pages & generate searchable PDF',
        categoryName: 'Optimize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.document_scanner_outlined,
        color: const Color(0xFFCA8A04),
        category: PdfToolCategory.optimize,
        onTap: () {
          _recordToolUsage('OCR PDF');
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (ctx) => const OcrPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Grayscale PDF',
        subtitle:
            'Convert color PDF to monochromatic black & white to save ink',
        categoryName: 'Optimize PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.filter_b_and_w_rounded,
        color: const Color(0xFF64748B),
        category: PdfToolCategory.optimize,
        onTap: () {
          _recordToolUsage('Grayscale PDF');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const GrayscalePdfScreen()),
          );
        },
      ),

      // 3. Convert PDF (10 Tools)
      PdfToolModel(
        title: 'JPG to PDF',
        subtitle:
            'Convert JPG/PNG pictures into an A4 or Letter multi-page PDF',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.photo_library_rounded,
        color: const Color(0xFFE11D48),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('JPG to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const JpgToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Word to PDF',
        subtitle: 'Convert DOC/DOCX files into formatted PDF documents',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.edit_document,
        color: AppColors.wordBlue,
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('Word to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const WordToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'PowerPoint to PDF',
        subtitle: 'Export slide presentations directly into 16:9 PDF pages',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.slideshow_rounded,
        color: const Color(0xFFDC2626),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('PowerPoint to PDF');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const PowerpointToPdfScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Excel to PDF',
        subtitle: 'Convert spreadsheets and tables into formatted PDF sheets',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.table_chart_rounded,
        color: const Color(0xFF16A34A),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('Excel to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const ExcelToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'HTML to PDF',
        subtitle: 'Convert HTML content and web documents into clean PDF',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.html_rounded,
        color: AppColors.cloudAccent,
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('HTML to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const HtmlToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'TXT to PDF',
        subtitle: 'Format plain text documents into cleanly paginated PDF',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.description_rounded,
        color: AppColors.primary,
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('TXT to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const TxtToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'RTF to PDF',
        subtitle:
            'Convert Rich Text Format (.rtf) preserving styling & paragraphs',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.article_rounded,
        color: const Color(0xFF2563EB),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('RTF to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const RtfToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'HWP to PDF',
        subtitle: 'Convert Hangul Word Processor documents (.hwp, .hwpx)',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.translate_rounded,
        color: const Color(0xFF7C3AED),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('HWP to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const HwpToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'EPUB to PDF',
        subtitle: 'Convert EPUB digital books into readable, paginated PDF',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.menu_book_rounded,
        color: const Color(0xFFEA580C),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('EPUB to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const EpubToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'ZIP to PDF',
        subtitle: 'Safely extract & combine archive images and docs into PDF',
        categoryName: 'Convert PDF',
        badge: 'SECURITY DEFENSE ACTIVE',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.folder_zip_rounded,
        color: const Color(0xFF0D9488),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('ZIP to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const ZipToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'CSV to PDF',
        subtitle: 'Convert CSV/TSV spreadsheets into structured PDF tables',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.table_chart_rounded,
        color: const Color(0xFF16A34A),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('CSV to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const CsvToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Pages to PDF',
        subtitle:
            'Convert Apple Pages documents (.pages) using QuickLook previews',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.apple_rounded,
        color: const Color(0xFF475569),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('Pages to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const PagesToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'ODT to PDF',
        subtitle:
            'Convert OpenDocument Text (.odt) preserving headings & tables',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.article_outlined,
        color: const Color(0xFF0284C7),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('ODT to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const OdtToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'ODS to PDF',
        subtitle:
            'Convert OpenDocument Spreadsheet (.ods) with multi-sheet support',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.table_view_rounded,
        color: const Color(0xFF059669),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('ODS to PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const OdsToPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'PDF to JPG',
        subtitle: 'Convert pages into JPG/PNG images and download ZIP archive',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.image_outlined,
        color: const Color(0xFF059669),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('PDF to JPG');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const PdfToJpgScreen()));
        },
      ),
      PdfToolModel(
        title: 'PDF to Word',
        subtitle: 'Convert PDF structure & text into an editable Word document',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.transform_rounded,
        color: const Color(0xFF475569),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('PDF to Word');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const PdfToWordScreen()));
        },
      ),
      PdfToolModel(
        title: 'PDF to PowerPoint',
        subtitle: 'Convert PDF pages into editable PowerPoint 16:9 slides',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.co_present_rounded,
        color: const Color(0xFFDC2626),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('PDF to PowerPoint');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const PdfToPowerpointScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'PDF to Excel',
        subtitle:
            'Detect tabular grids and export to structured XLSX worksheets',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.table_view_rounded,
        color: const Color(0xFF16A34A),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('PDF to Excel');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const PdfToExcelScreen()));
        },
      ),
      PdfToolModel(
        title: 'PDF to PDF/A',
        subtitle: 'Convert PDF to ISO 19005 archival standard (PDF/A-1b, A-2b)',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.archive_outlined,
        color: AppColors.primary,
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('PDF to PDF/A');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const PdfToPdfAScreen()));
        },
      ),
      PdfToolModel(
        title: 'Extract Images',
        subtitle:
            'Extract embedded photos & graphic assets losslessly into JPG/PNG',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.photo_library_outlined,
        color: const Color(0xFF8B5CF6),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('Extract Images');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const ExtractImagesPdfScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'PDF to Text',
        subtitle:
            'Extract selectable text and structured paragraphs into plain .txt',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.text_snippet_rounded,
        color: const Color(0xFF10B981),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('PDF to Text');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const PdfToTextScreen()));
        },
      ),
      PdfToolModel(
        title: 'PDF to PNG',
        subtitle:
            'Rasterize pages to transparent, high-res PNG images at 72-300 DPI',
        categoryName: 'Convert PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.photo_size_select_actual_rounded,
        color: const Color(0xFFEC4899),
        category: PdfToolCategory.convert,
        onTap: () {
          _recordToolUsage('PDF to PNG');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const PdfToPngScreen()));
        },
      ),

      // 4. Edit PDF (6 Tools)
      PdfToolModel(
        title: 'Rotate PDF',
        subtitle: 'Rotate pages by 90°, 180°, or 270° orientation',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.rotate_right_rounded,
        color: const Color(0xFF2563EB),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Rotate PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const RotatePdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Add Page Numbers',
        subtitle:
            'Position numbers, configure formatting, styling, and margins',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.format_list_numbered_rounded,
        color: const Color(0xFF059669),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Add Page Numbers');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const PageNumbersScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Add Watermark',
        subtitle:
            'Stamp text or image watermarks with custom rotation & opacity',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.branding_watermark_rounded,
        color: const Color(0xFF7C3AED),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Add Watermark');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const WatermarkPdfScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Crop PDF',
        subtitle: 'Adjust margins and crop pages without raster quality loss',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.crop_rounded,
        color: AppColors.cloudAccent,
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Crop PDF');
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (ctx) => const CropPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Edit PDF',
        subtitle: 'Add vector text, shapes, highlights, drawing, and stamps',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.edit_rounded,
        color: AppColors.primary,
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Edit PDF');
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (ctx) => const EditPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Add Images & Stamps',
        subtitle: 'Place logos, signatures & stamps with opacity, rotation & multi-page support',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.add_photo_alternate_rounded,
        color: const Color(0xFF2563EB),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Add Images & Stamps');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const AddImagePdfScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Add Shapes',
        subtitle: 'Vector rectangles, circles, lines, and arrows with customizable stroke and fill',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.category_rounded,
        color: const Color(0xFF10B981),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Add Shapes');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const AddShapesPdfScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'PDF Forms',
        subtitle:
            'Detect, interactively fill, and flatten interactive AcroForms',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.dynamic_form_rounded,
        color: const Color(0xFF0D9488),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('PDF Forms');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const PdfFormsScreen()));
        },
      ),
      PdfToolModel(
        title: 'Flatten PDF',
        subtitle: 'Permanently bake form fields, widgets, and comments into background graphics',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.layers_clear_rounded,
        color: AppColors.primary,
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Flatten PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const FlattenPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Bates Numbering',
        subtitle: 'Stamp sequential legal identification numbers and prefixes across pages',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.tag_rounded,
        color: const Color(0xFF6366F1),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Bates Numbering');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const BatesNumberingScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Create Bookmarks',
        subtitle: 'Build and embed a clickable Table of Contents outline with custom page links',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.bookmark_add_rounded,
        color: const Color(0xFF0EA5E9),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Create Bookmarks');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const CreateBookmarksScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Edit PDF Metadata',
        subtitle:
            'Inspect, customize, or wipe PDF document properties and keywords',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.info_outline_rounded,
        color: const Color(0xFFF59E0B),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Edit PDF Metadata');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const EditMetadataScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Header & Footer',
        subtitle: 'Add dynamic headers, footers, dates, and page counters ({page} of {total})',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.vertical_align_top_rounded,
        color: const Color(0xFF10B981),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Header & Footer');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const HeaderFooterScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Remove Annotations',
        subtitle: 'Permanently remove highlights, reviewer notes, and drawings from pages',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.comments_disabled_rounded,
        color: const Color(0xFFEF4444),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Remove Annotations');
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (ctx) => const RemoveAnnotationsScreen(),
            ),
          );
        },
      ),
      PdfToolModel(
        title: 'Deskew PDF',
        subtitle: 'Auto-detect and correct scanned document rotation angles',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.straighten_rounded,
        color: const Color(0xFF0D9488),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Deskew PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const DeskewPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Resize PDF',
        subtitle: 'A4, Letter, Legal, A3, A5 or custom dimensions with proportional fit',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.aspect_ratio_rounded,
        color: const Color(0xFFF59E0B),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Resize PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const ResizePdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Flip PDF',
        subtitle: 'Mirror page content horizontally (X) or vertically (Y)',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.flip_rounded,
        color: const Color(0xFF3B82F6),
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Flip PDF');
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (ctx) => const FlipPdfScreen()));
        },
      ),

      // 5. PDF Security (5 Tools)
      PdfToolModel(
        title: 'Protect PDF',
        subtitle:
            'AES-256 password encryption & granular permission restrictions',
        categoryName: 'PDF Security',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.lock_outline_rounded,
        color: AppColors.error,
        category: PdfToolCategory.security,
        onTap: () {
          _recordToolUsage('Protect PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const ProtectPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Unlock PDF',
        subtitle: 'Remove security restrictions from authorized password-protected files',
        categoryName: 'PDF Security',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.lock_open_rounded,
        color: const Color(0xFF16A36A),
        category: PdfToolCategory.security,
        onTap: () {
          _recordToolUsage('Unlock PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const UnlockPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Sign PDF',
        subtitle:
            'Draw signatures, upload image stamps or sign with certificates',
        categoryName: 'PDF Security',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.draw_rounded,
        color: const Color(0xFF7C3AED),
        category: PdfToolCategory.security,
        onTap: () {
          _recordToolUsage('Sign PDF');
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (ctx) => const SignPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Redact PDF',
        subtitle:
            'Irreversible content sanitization, stream purging & metadata wipe',
        categoryName: 'PDF Security',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.format_strikethrough_rounded,
        color: AppColors.text,
        category: PdfToolCategory.security,
        onTap: () {
          _recordToolUsage('Redact PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const RedactPdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Compare PDF',
        subtitle: 'Page-by-page token diffs, additions, deletions & comparison reports',
        categoryName: 'PDF Security',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.compare_arrows_rounded,
        color: AppColors.primary,
        category: PdfToolCategory.security,
        onTap: () {
          _recordToolUsage('Compare PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const ComparePdfScreen()));
        },
      ),

      // 6. AI Tools (3 Core Tools + Assistant & History)
      PdfToolModel(
        title: 'AI PDF Summarizer',
        subtitle: 'Multi-mode executive, detailed, bullet & chapter summaries',
        categoryName: 'AI Tools',
        badge: 'AI ENGINE',
        isActive: true,
        badgeColor: AppColors.primary,
        icon: Icons.summarize_rounded,
        color: AppColors.primary,
        category: PdfToolCategory.aiTools,
        onTap: () {
          _recordToolUsage('AI PDF Summarizer');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const AiPdfSummarizerScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'PDF Translator',
        subtitle: 'Multilingual document translation with Tamil, Hindi & Unicode support',
        categoryName: 'AI Tools',
        badge: 'AI ENGINE',
        isActive: true,
        badgeColor: AppColors.primary,
        icon: Icons.translate_rounded,
        color: const Color(0xFF059669),
        category: PdfToolCategory.aiTools,
        onTap: () {
          _recordToolUsage('PDF Translator');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const PdfTranslatorScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'PDF to Markdown',
        subtitle:
            'Structure-aware headings, tables, lists & split-screen editor',
        categoryName: 'AI Tools',
        badge: 'AI ENGINE',
        isActive: true,
        badgeColor: AppColors.primary,
        icon: Icons.code_rounded,
        color: AppColors.accentViolet,
        category: PdfToolCategory.aiTools,
        onTap: () {
          _recordToolUsage('PDF to Markdown');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const PdfToMarkdownScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'Vertex AI Assistant',
        subtitle: 'Chat with documents with exact page-level citations',
        categoryName: 'AI Tools',
        badge: 'AI ENGINE',
        isActive: true,
        badgeColor: AppColors.primary,
        icon: Icons.auto_awesome,
        color: AppColors.primary,
        category: PdfToolCategory.aiTools,
        onTap: () {
          _recordToolUsage('Vertex AI Assistant');
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (ctx) => const AiChatScreen()));
        },
      ),
      PdfToolModel(
        title: 'AI Document History',
        subtitle: 'Chronological archive of summaries, translations & exports',
        categoryName: 'AI Tools',
        badge: 'AI ARCHIVE',
        isActive: true,
        badgeColor: AppColors.text,
        icon: Icons.history_edu_rounded,
        color: AppColors.text,
        category: PdfToolCategory.aiTools,
        onTap: () {
          _recordToolUsage('AI Document History');
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (ctx) => const AiDocumentHistoryScreen(),
            ),
          );
        },
      ),

      // Additional Productivity Suites
      PdfToolModel(
        title: 'Word & Document Editor',
        subtitle:
            'Draft, format, and design documents on an interactive A4 canvas',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE LOCAL TOOL',
        isActive: true,
        badgeColor: AppColors.success,
        icon: Icons.edit_note_rounded,
        color: AppColors.wordBlue,
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('Word & Document Editor');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const WordEditorScreen()));
        },
      ),
      PdfToolModel(
        title: 'PDF Annotator',
        subtitle: 'Markup, draw, highlight & add sticky notes',
        categoryName: 'Edit PDF',
        badge: 'ACTIVE TOOL',
        isActive: true,
        badgeColor: AppColors.primary,
        icon: Icons.edit_note_rounded,
        color: AppColors.primary,
        category: PdfToolCategory.edit,
        onTap: () {
          _recordToolUsage('PDF Annotator');
          Navigator.of(context).push(
            MaterialPageRoute(builder: (ctx) => const PdfAnnotatorScreen()),
          );
        },
      ),
      PdfToolModel(
        title: 'PDF Reader',
        subtitle: 'Smooth viewing, text search & outlines',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE TOOL',
        isActive: true,
        badgeColor: const Color(0xFF2563EB),
        icon: Icons.chrome_reader_mode_rounded,
        color: const Color(0xFF2563EB),
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('PDF Reader');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const PdfReaderScreen()));
        },
      ),
      PdfToolModel(
        title: 'Share PDF',
        subtitle: 'Native Android sharing & page extraction',
        categoryName: 'Organize PDF',
        badge: 'ACTIVE TOOL',
        isActive: true,
        badgeColor: const Color(0xFF7C3AED),
        icon: Icons.share_rounded,
        color: const Color(0xFF7C3AED),
        category: PdfToolCategory.organize,
        onTap: () {
          _recordToolUsage('Share PDF');
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (ctx) => const SharePdfScreen()));
        },
      ),
      PdfToolModel(
        title: 'Request Signatures',
        subtitle: 'Invite recipients, position fields & track audit log',
        categoryName: 'PDF Security',
        badge: 'ACTIVE TOOL',
        isActive: true,
        badgeColor: const Color(0xFF4F46E5),
        icon: Icons.mark_email_read_rounded,
        color: const Color(0xFF4F46E5),
        category: PdfToolCategory.security,
        onTap: () {
          _recordToolUsage('Request Signatures');
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (ctx) => const RequestSignaturesScreen(),
            ),
          );
        },
      ),
      PdfToolModel(
        title: 'AI Question Generator',
        subtitle: 'Generate curriculum Q&A grounded in document text',
        categoryName: 'PDF Intelligence',
        badge: 'ACTIVE TOOL',
        isActive: true,
        badgeColor: const Color(0xFF7C3AED),
        icon: Icons.psychology_rounded,
        color: const Color(0xFF7C3AED),
        category: PdfToolCategory.intelligence,
        onTap: () {
          _recordToolUsage('AI Question Generator');
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (ctx) => const AiQuestionGeneratorScreen(),
            ),
          );
        },
      ),
      PdfToolModel(
        title: 'Automated Workflows',
        subtitle: 'Create rules to auto-compress, watermark & index on import',
        categoryName: 'Edit PDF',
        badge: 'AUTOMATION SUITE',
        isActive: true,
        badgeColor: AppColors.primary,
        icon: Icons.alt_route_rounded,
        color: const Color(0xFFD97706),
        category: PdfToolCategory.edit,
        onTap: () => WorkflowsManagementSheet.show(context),
      ),
    ];
  }

  bool _isCategoryMatched(PdfToolModel tool, PdfToolCategory selected) {
    if (selected == PdfToolCategory.all) return true;
    if (selected == PdfToolCategory.favorites) {
      return _favoriteToolTitles.contains(tool.title);
    }
    if (selected == PdfToolCategory.organize) {
      return tool.category == PdfToolCategory.organize;
    }
    if (selected == PdfToolCategory.optimize) {
      return tool.category == PdfToolCategory.optimize;
    }
    if (selected == PdfToolCategory.convert ||
        selected == PdfToolCategory.convertToPdf ||
        selected == PdfToolCategory.convertFromPdf) {
      return tool.category == PdfToolCategory.convert ||
          tool.category == PdfToolCategory.convertToPdf ||
          tool.category == PdfToolCategory.convertFromPdf;
    }
    if (selected == PdfToolCategory.edit) {
      return tool.category == PdfToolCategory.edit;
    }
    if (selected == PdfToolCategory.security) {
      return tool.category == PdfToolCategory.security;
    }
    if (selected == PdfToolCategory.aiTools ||
        selected == PdfToolCategory.intelligence) {
      return tool.category == PdfToolCategory.aiTools ||
          tool.category == PdfToolCategory.intelligence;
    }
    return tool.category == selected;
  }

  @override
  Widget build(BuildContext context) {
    final allTools = _buildToolsList(context);
    final isDark = AppColors.isDarkMode(context);
    final hasQuery = _searchQuery.trim().isNotEmpty;
    final hasFilters = _activeFilters.isNotEmpty;
    final isSmartSearchActive = hasQuery || hasFilters;

    final descriptors = allTools
        .map(
          (t) => SearchableToolDescriptor<PdfToolModel>(
            payload: t,
            title: t.title,
            description: t.subtitle,
            categoryName: t.categoryName,
            category: t.category,
            badge: t.badge,
          ),
        )
        .toList();

    final searchResponse = isSmartSearchActive
        ? _searchEngine.search(
            tools: descriptors,
            query: _searchQuery,
            activeFilters: _activeFilters,
            favoriteTitles: _favoriteToolTitles,
            recentTitles: _recentToolTitles,
            usageCounts: _toolUsageCounts,
          )
        : null;

    // Filter by selected category when not using category-free smart search or combined
    final categoryFilteredTools = allTools
        .where((tool) => _isCategoryMatched(tool, _selectedCategory))
        .toList();

    final smartResults =
        searchResponse?.results
            .where((r) => _isCategoryMatched(r.tool, _selectedCategory))
            .toList() ??
        const <ToolSearchResult<PdfToolModel>>[];

    // Map recent tools
    final recentTools = _recentToolTitles
        .map(
          (title) => allTools.firstWhere(
            (t) => t.title == title,
            orElse: () => allTools.first,
          ),
        )
        .where((t) => _recentToolTitles.contains(t.title))
        .toList();

    final popularTools = _searchEngine.getPopularTools(
      descriptors,
      usageCounts: _toolUsageCounts,
      limit: 6,
    );

    final displayedSmartResults =
        (!_showAllSearchResults && smartResults.length > 5)
        ? smartResults.take(5).toList()
        : smartResults;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: AppBar(
        title: Text(
          'PDF & Document Tools',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.textColor(context),
          ),
        ),
        backgroundColor: AppColors.surfaceColor(context),
        foregroundColor: AppColors.textColor(context),
        elevation: 0.5,
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 360;
          final isTablet = constraints.maxWidth > 700;
          final crossAxisCount = isNarrow ? 1 : (isTablet ? 3 : 2);

          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 12.0),
            children: [
              // Redesigned Material 3 Smart Search Bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20.0),
                child: SmartToolSearchBar(
                  controller: _searchController,
                  focusNode: _searchFocusNode,
                  hintText: 'Search tools, actions or file formats...',
                  activeFilterCount: _activeFilters.length,
                  isListening: _isVoiceListening,
                  onChanged: _onSearchInputChanged,
                  onSubmitted: (val) => _applySearchImmediately(val),
                  onClear: () => _clearSearchAndFilters(),
                  onFilterTap: _openFilterSheet,
                  onVoiceTap: _toggleVoiceSearch,
                ),
              ),

              // Active Filter Chips Summary
              if (hasFilters) ...[
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20.0),
                  child: Row(
                    children: [
                      ..._activeFilters.map((f) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InputChip(
                            label: Text(
                              f.label,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            onDeleted: () {
                              setState(() {
                                _activeFilters = Set<ToolSearchFilter>.from(
                                  _activeFilters,
                                )..remove(f);
                              });
                            },
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                          ),
                        );
                      }),
                      TextButton(
                        onPressed: () {
                          setState(() => _activeFilters = {});
                        },
                        child: const Text(
                          'Clear All',
                          style: TextStyle(fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Empty Focused Suggestions Panel
              if (_isSearchFocused && !isSmartSearchActive)
                SmartSearchSuggestionsPanel(
                  recentSearches: _recentSearches,
                  historyEnabled: _searchHistoryEnabled,
                  onSelectSearch: (q) => _applySearchImmediately(q),
                  onRemoveSearch: (q) async {
                    final updated =
                        await ToolSearchPreferences.removeSearchQuery(q);
                    if (mounted) setState(() => _recentSearches = updated);
                  },
                  onClearHistory: () async {
                    await ToolSearchPreferences.clearRecentSearches();
                    if (mounted) setState(() => _recentSearches = []);
                  },
                  onToggleHistoryPrivacy: (enabled) async {
                    await ToolSearchPreferences.setHistoryEnabled(enabled);
                    if (mounted) {
                      setState(() {
                        _searchHistoryEnabled = enabled;
                        if (!enabled) _recentSearches = [];
                      });
                    }
                  },
                  recentTools: recentTools
                      .map(
                        (t) => (
                          title: t.title,
                          icon: t.icon,
                          color: t.color,
                          onTap: t.onTap,
                        ),
                      )
                      .toList(),
                  popularTools: popularTools
                      .map(
                        (p) => (
                          title: p.payload.title,
                          icon: p.payload.icon,
                          color: p.payload.color,
                          onTap: p.payload.onTap,
                        ),
                      )
                      .toList(),
                  onSelectCategory: (cat) {
                    _searchFocusNode.unfocus();
                    setState(() => _selectedCategory = cat);
                  },
                ),

              const SizedBox(height: 14),

              // Recently Used Tools Carousel (when not actively searching/filtering)
              if (recentTools.isNotEmpty &&
                  !isSmartSearchActive &&
                  !_isSearchFocused) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20.0),
                  child: Row(
                    children: [
                      Icon(
                        Icons.history_rounded,
                        size: 16,
                        color: AppColors.textSecondaryColor(context),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Recently Used Tools',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textColor(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20.0),
                  child: Row(
                    children: recentTools.map((t) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: InkWell(
                          onTap: t.onTap,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceCardColor(context),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppColors.borderColor(context),
                              ),
                              boxShadow: AppColors.isDarkMode(context)
                                  ? null
                                  : AppColors.subtleShadow,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(t.icon, size: 15, color: t.color),
                                const SizedBox(width: 6),
                                Text(
                                  t.title,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.textColor(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Category Selector Filter Chips (6 Official Categories + Favorites)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20.0),
                child: Row(
                  children: [
                    _buildCategoryChip(
                      label: 'All (${allTools.length})',
                      category: PdfToolCategory.all,
                      icon: Icons.grid_view_rounded,
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryChip(
                      label: 'Favorites (${_favoriteToolTitles.length})',
                      category: PdfToolCategory.favorites,
                      icon: Icons.star_rounded,
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryChip(
                      label:
                          'Organize (${_categoryCount(allTools, PdfToolCategory.organize)})',
                      category: PdfToolCategory.organize,
                      icon: Icons.folder_open_rounded,
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryChip(
                      label:
                          'Optimize (${_categoryCount(allTools, PdfToolCategory.optimize)})',
                      category: PdfToolCategory.optimize,
                      icon: Icons.speed_rounded,
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryChip(
                      label:
                          'Convert (${_categoryCount(allTools, PdfToolCategory.convert)})',
                      category: PdfToolCategory.convert,
                      icon: Icons.transform_rounded,
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryChip(
                      label:
                          'Edit (${_categoryCount(allTools, PdfToolCategory.edit)})',
                      category: PdfToolCategory.edit,
                      icon: Icons.edit_note_rounded,
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryChip(
                      label:
                          'PDF Security (${_categoryCount(allTools, PdfToolCategory.security)})',
                      category: PdfToolCategory.security,
                      icon: Icons.security_rounded,
                    ),
                    const SizedBox(width: 8),
                    _buildCategoryChip(
                      label:
                          'AI Tools (${_categoryCount(allTools, PdfToolCategory.aiTools)})',
                      category: PdfToolCategory.aiTools,
                      icon: Icons.auto_awesome,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Smart Search Results or Browse Grid
              if (isSmartSearchActive) ...[
                if (smartResults.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 32,
                      horizontal: 20,
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.search_off_rounded,
                            size: 52,
                            color: AppColors.textMutedColor(context)
                                .withValues(alpha: 0.7),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No matching tools found.',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textColor(context),
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (searchResponse != null &&
                              searchResponse.suggestedToolNames.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              'Similar tools:',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 6,
                              runSpacing: 6,
                              children: searchResponse.suggestedToolNames
                                  .map(
                                    (name) => ActionChip(
                                      label: Text(
                                        name,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      onPressed: () =>
                                          _applySearchImmediately(name),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                          if (searchResponse != null &&
                              searchResponse
                                  .alternativeKeywords
                                  .isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              'Try keywords:',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 6,
                              runSpacing: 6,
                              children: searchResponse.alternativeKeywords
                                  .map(
                                    (kw) => ActionChip(
                                      label: Text(
                                        kw,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      onPressed: () =>
                                          _applySearchImmediately(kw),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                          if (searchResponse != null &&
                              searchResponse.relatedCategories.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              'Related categories: ${searchResponse.relatedCategories.join(' • ')}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            onPressed: () =>
                                _clearSearchAndFilters(clearCategory: true),
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('Clear Search'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryColor(context),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${smartResults.length} matching ${smartResults.length == 1 ? 'tool' : 'tools'}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                            Text(
                              'Instant local index',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.textMutedColor(context),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ...() {
                          final widgets = <Widget>[];
                          String? lastHeading;
                          for (final res in displayedSmartResults) {
                            final heading = _sectionHeadingForTool(res.tool);
                            if (heading != lastHeading) {
                              lastHeading = heading;
                              widgets.add(
                                Padding(
                                  padding: const EdgeInsets.only(
                                    top: 6,
                                    bottom: 6,
                                  ),
                                  child: Text(
                                    heading,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.1,
                                      color: isDark
                                          ? AppColors.darkTextSecondary
                                          : AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              );
                            }
                            widgets.add(
                              SmartSearchResultCard(
                                title: res.tool.title,
                                description: res.tool.subtitle,
                                categoryName: res.tool.categoryName,
                                icon: res.tool.icon,
                                accentColor: res.tool.color,
                                isOnline: res.isOnline,
                                isFavorite: _favoriteToolTitles.contains(
                                  res.tool.title,
                                ),
                                matchReason: res.matchReason,
                                highlightTerms: res.matchedTerms.isNotEmpty
                                    ? res.matchedTerms
                                    : _searchQuery
                                          .trim()
                                          .split(RegExp(r'\s+'))
                                          .where((t) => t.isNotEmpty)
                                          .toList(),
                                onOpenTool: res.tool.onTap,
                                onToggleFavorite: () =>
                                    _toggleFavorite(res.tool.title),
                              ),
                            );
                          }
                          return widgets;
                        }(),
                        if (!_showAllSearchResults && smartResults.length > 5)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: OutlinedButton.icon(
                              onPressed: () {
                                setState(() => _showAllSearchResults = true);
                              },
                              icon: const Icon(Icons.expand_more_rounded),
                              label: Text(
                                'View all ${smartResults.length} results',
                              ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.primaryColor(
                                  context,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ] else if (categoryFilteredTools.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    vertical: 40,
                    horizontal: 20,
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.star_border_rounded,
                          size: 52,
                          color: AppColors.textMutedColor(context)
                              .withValues(alpha: 0.7),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No matching tools found.',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textColor(context),
                          ),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: () =>
                              _clearSearchAndFilters(clearCategory: true),
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Clear Search'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryColor(context),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                // Responsive Tool Cards Grid grouped with category headings
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _groupToolsPreservingOrder(categoryFilteredTools)
                        .asMap()
                        .entries
                        .map((entry) {
                          final isFirst = entry.key == 0;
                          final heading = entry.value.key;
                          final groupTools = entry.value.value;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: EdgeInsets.only(
                                  top: isFirst ? 0 : 18,
                                  bottom: 10,
                                ),
                                child: Text(
                                  heading,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.1,
                                    color: AppColors.textSecondaryColor(
                                      context,
                                    ),
                                  ),
                                ),
                              ),
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: crossAxisCount,
                                      crossAxisSpacing: 12,
                                      mainAxisSpacing: 12,
                                      mainAxisExtent: 220,
                                    ),
                                itemCount: groupTools.length,
                                itemBuilder: (ctx, idx) {
                                  final tool = groupTools[idx];
                                  return _buildToolCard(tool);
                                },
                              ),
                            ],
                          );
                        })
                        .toList(),
                  ),
                ),
              const SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }

  String _sectionHeadingForTool(PdfToolModel tool) {
    switch (tool.categoryName) {
      case 'Organize PDF':
        return 'ORGANIZE PDF';
      case 'Optimize PDF':
        return 'OPTIMIZE PDF';
      case 'Convert PDF':
        if (tool.title.startsWith('PDF to ') ||
            tool.title == 'Extract Images') {
          return 'CONVERT FROM PDF';
        }
        return 'CONVERT TO PDF';
      case 'Edit PDF':
        return 'EDIT PDF';
      case 'PDF Security':
        return 'PDF SECURITY';
      case 'AI Tools':
      case 'PDF Intelligence':
        return 'PDF INTELLIGENCE';
      default:
        return tool.categoryName.toUpperCase();
    }
  }

  List<MapEntry<String, List<PdfToolModel>>> _groupToolsPreservingOrder(
    List<PdfToolModel> tools,
  ) {
    final groups = <MapEntry<String, List<PdfToolModel>>>[];
    for (final tool in tools) {
      final heading = _sectionHeadingForTool(tool);
      if (groups.isNotEmpty && groups.last.key == heading) {
        groups.last.value.add(tool);
      } else {
        groups.add(MapEntry(heading, [tool]));
      }
    }
    return groups;
  }

  int _categoryCount(List<PdfToolModel> all, PdfToolCategory cat) {
    if (cat == PdfToolCategory.all) return all.length;
    if (cat == PdfToolCategory.favorites) return _favoriteToolTitles.length;
    return all.where((t) => t.category == cat).length;
  }

  Widget _buildCategoryChip({
    required String label,
    required PdfToolCategory category,
    required IconData icon,
  }) {
    final isSelected = _selectedCategory == category;
    final activePrimary = AppColors.primaryColor(context);
    final isDark = AppColors.isDarkMode(context);

    return InkWell(
      onTap: () {
        setState(() {
          _selectedCategory = category;
        });
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? activePrimary
              : AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? activePrimary : AppColors.borderColor(context),
          ),
          boxShadow: isDark
              ? null
              : (isSelected ? AppColors.primaryGlow : AppColors.subtleShadow),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: isSelected
                  ? Colors.white
                  : AppColors.textSecondaryColor(context),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                color: isSelected ? Colors.white : AppColors.textColor(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolCard(PdfToolModel tool) {
    final isFav = _favoriteToolTitles.contains(tool.title);
    final isDark = AppColors.isDarkMode(context);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: isDark ? null : AppColors.subtleShadow,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: tool.onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.all(14.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: tool.color.withValues(
                          alpha: isDark ? 0.18 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(tool.icon, color: tool.color, size: 22),
                    ),
                    InkWell(
                      onTap: () => _toggleFavorite(tool.title),
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.all(4.0),
                        child: Icon(
                          isFav
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                          size: 20,
                          color: isFav
                              ? AppColors.warning
                              : AppColors.textMutedColor(context),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  tool.title,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textColor(context),
                    letterSpacing: -0.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        tool.categoryName,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryColor(context),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: tool.badgeColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          tool.badge == 'ACTIVE LOCAL TOOL'
                              ? 'LOCAL'
                              : tool.badge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            color: tool.badgeColor,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: Text(
                    tool.subtitle,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textSecondaryColor(context),
                      height: 1.3,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Row(
                  children: [
                    Text(
                      tool.isActive ? 'Open Tool' : 'Learn More',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: tool.isActive
                            ? tool.color
                            : AppColors.textSecondaryColor(context),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 12,
                      color: tool.isActive
                          ? tool.color
                          : AppColors.textSecondaryColor(context),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
