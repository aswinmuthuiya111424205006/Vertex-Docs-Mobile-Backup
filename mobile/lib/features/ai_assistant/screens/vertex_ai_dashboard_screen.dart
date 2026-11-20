import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/theme/app_radius.dart';
import '../../../core/utils/file_utils.dart';
import '../../../shared/widgets/app_skeleton.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../pdf_intelligence/screens/ai_document_history_screen.dart';
import '../../pdf_intelligence/screens/ai_pdf_summarizer_screen.dart';
import '../../pdf_intelligence/screens/pdf_to_markdown_screen.dart';
import '../../pdf_intelligence/screens/pdf_translator_screen.dart';
import '../../pdf_tools/widgets/local_vault_pdf_picker_modal.dart';
import 'ai_chat_screen.dart';

class VertexAiDashboardScreen extends StatefulWidget {
  final DocumentModel? initialDocument;

  const VertexAiDashboardScreen({
    super.key,
    this.initialDocument,
  });

  @override
  State<VertexAiDashboardScreen> createState() =>
      _VertexAiDashboardScreenState();
}

class _VertexAiDashboardScreenState extends State<VertexAiDashboardScreen> {
  DocumentModel? _selectedDocument;
  String? _pickedLocalPath;
  String? _pickedFileName;
  int _pickedFileSize = 0;
  int _pickedPageCount = 1;

  final AiAvailabilityStatus _aiStatus = AiAvailabilityStatus.ready;

  @override
  void initState() {
    super.initState();
    if (widget.initialDocument != null) {
      _selectDocument(widget.initialDocument!);
    }
  }

  void _selectDocument(DocumentModel doc) {
    setState(() {
      _selectedDocument = doc;
      _pickedLocalPath = doc.storagePath;
      _pickedFileName = doc.fileName.isNotEmpty ? doc.fileName : doc.title;
      _pickedFileSize = doc.fileSizeBytes;
      _pickedPageCount = 1;
    });
  }

  Future<void> _pickFromDevice() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (files.isNotEmpty && files.first.path != null) {
        final path = files.first.path!;
        final name = files.first.name;
        final file = File(path);
        final size = await file.length();
        setState(() {
          _pickedLocalPath = path;
          _pickedFileName = name;
          _pickedFileSize = size;
          _pickedPageCount = 1;
          _selectedDocument = DocumentModel(
            id: 'temp_${DateTime.now().millisecondsSinceEpoch}',
            title: name.replaceAll('.pdf', ''),
            fileName: name,
            mimeType: 'application/pdf',
            fileSizeBytes: size,
            storagePath: path,
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );
        });
      }
    } catch (_) {}
  }

  Future<void> _pickFromLocalVault() async {
    final docs = await LocalVaultPdfPickerModal.show(context);
    if (docs != null && docs.isNotEmpty) {
      _selectDocument(docs.first);
    }
  }

  void _showHelpDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        title: const Row(
          children: [
            Icon(Icons.auto_awesome, color: AppColors.primary),
            SizedBox(width: 10),
            Text('About Vertex AI'),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Vertex AI is your intelligent document assistant. Powered by enterprise-grade document intelligence, it can:',
              style: TextStyle(fontSize: 14, height: 1.4),
            ),
            SizedBox(height: 12),
            Text('• Summarize large PDF files into actionable key points'),
            SizedBox(height: 6),
            Text('• Translate documents to Tamil, English, Hindi and more'),
            SizedBox(height: 6),
            Text('• Answer specific questions about your document'),
            SizedBox(height: 6),
            Text('• Convert structured documents into clean Markdown'),
            SizedBox(height: 12),
            Text(
              'Your documents remain secure within your private vault.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  void _navigateToSummarize() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AiPdfSummarizerScreen(
          initialDocument: _selectedDocument,
        ),
      ),
    );
  }

  void _navigateToTranslate() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PdfTranslatorScreen(
          initialDocument: _selectedDocument,
        ),
      ),
    );
  }

  void _navigateToMarkdown() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PdfToMarkdownScreen(
          initialDocument: _selectedDocument,
        ),
      ),
    );
  }

  void _navigateToChat([String? prompt]) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AiChatScreen(
          initialDocumentId: _selectedDocument?.id,
          initialDocumentTitle: _selectedDocument?.title ?? _pickedFileName,
          initialIsLocal: _selectedDocument?.isLocallyAvailable ?? true,
          initialLocalPath: _pickedLocalPath,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recentDocs = context.watch<DocumentProvider>().recentDocuments;
    final pdfRecent = recentDocs.where((d) => d.isPdf).toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Vertex AI'),
        actions: [
          IconButton(
            tooltip: 'AI Document History',
            icon: const Icon(Icons.history_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const AiDocumentHistoryScreen(),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Help',
            icon: const Icon(Icons.help_outline_rounded),
            onPressed: _showHelpDialog,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Friendly AI Greeting Banner
            _buildGreetingBanner(),
            const SizedBox(height: 20),

            // Document Selection Card
            _buildDocumentSelectionSection(pdfRecent),
            const SizedBox(height: 24),

            // AI Action Cards Section Title
            const Text(
              'What would you like to do?',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppColors.text,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 12),

            // 6 AI Action Cards
            _buildActionCard(
              title: 'Summarize My PDF',
              subtitle: 'Extract key points, executive overview & chapter breakdown',
              icon: Icons.summarize_rounded,
              gradientColors: [AppColors.primary, AppColors.deepPurple],
              tag: 'QUICK & DETAILED',
              onTap: _navigateToSummarize,
            ),
            const SizedBox(height: 12),

            _buildActionCard(
              title: 'Translate My Document',
              subtitle: 'Translate to Tamil, English, Hindi with Unicode accuracy',
              icon: Icons.translate_rounded,
              gradientColors: [const Color(0xFF0284C7), const Color(0xFF0369A1)],
              tag: 'TAMIL & MULTILINGUAL',
              onTap: _navigateToTranslate,
            ),
            const SizedBox(height: 12),

            _buildActionCard(
              title: 'Ask Questions About My PDF',
              subtitle: 'Interactive Q&A with citations pointing to exact pages',
              icon: Icons.question_answer_rounded,
              gradientColors: const [AppColors.forestGreen, AppColors.emeraldGreen],
              tag: 'CONVERSATIONAL',
              onTap: () => _navigateToChat(),
            ),
            const SizedBox(height: 12),

            _buildActionCard(
              title: 'Explain This PDF',
              subtitle: 'Get a clear, beginner-friendly explanation of complex topics',
              icon: Icons.lightbulb_outline_rounded,
              gradientColors: [const Color(0xFFD97706), const Color(0xFFB45309)],
              tag: 'SIMPLIFIED',
              onTap: () => _navigateToChat('Please explain this document in simple words.'),
            ),
            const SizedBox(height: 12),

            _buildActionCard(
              title: 'Convert PDF to Markdown',
              subtitle: 'Transform tables, headings, and text into clean .md format',
              icon: Icons.code_rounded,
              gradientColors: [const Color(0xFF0D9488), const Color(0xFF0F766E)],
              tag: 'STRUCTURED EXPORT',
              onTap: _navigateToMarkdown,
            ),
            const SizedBox(height: 12),

            _buildActionCard(
              title: 'Extract Important Information',
              subtitle: 'Find key dates, figures, parties, obligations, and facts',
              icon: Icons.fact_check_rounded,
              gradientColors: [const Color(0xFFE11D48), const Color(0xFFBE123C)],
              tag: 'KEY FINDINGS',
              onTap: () => _navigateToChat('Please extract all key dates, names, obligations, and figures from this document.'),
            ),
            const SizedBox(height: 28),
          ],
        ),
      ),
    );
  }

  Widget _buildGreetingBanner() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(AppRadius.card),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1817152D),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.auto_awesome, color: Colors.white, size: 14),
                    SizedBox(width: 5),
                    Text(
                      'Vertex AI Assistant',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              AppAiAvailabilityIndicator(
                status: _aiStatus,
                providerName: 'Active',
                isDark: true,
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            "Hello! I'm Vertex AI.",
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            "What would you like to do with your document today?",
            style: TextStyle(
              fontSize: 14,
              color: Colors.white.withValues(alpha: 0.9),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDocumentSelectionSection(List<DocumentModel> recentDocs) {
    final hasDoc = _selectedDocument != null || _pickedFileName != null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Selected Document',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              if (hasDoc)
                TextButton(
                  onPressed: () {
                    setState(() {
                      _selectedDocument = null;
                      _pickedLocalPath = null;
                      _pickedFileName = null;
                      _pickedFileSize = 0;
                    });
                  },
                  child: const Text('Clear', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
          const SizedBox(height: 10),

          if (hasDoc) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.lightPurple.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.picture_as_pdf_rounded, color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _pickedFileName ?? _selectedDocument?.title ?? 'Document.pdf',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${FileUtils.formatBytes(_pickedFileSize)} • $_pickedPageCount page',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 20),
                ],
              ),
            ),
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickFromLocalVault,
                    icon: const Icon(Icons.inventory_2_outlined, size: 16),
                    label: const Text('Local Vault'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _pickFromDevice,
                    icon: const Icon(Icons.upload_file_rounded, size: 16),
                    label: const Text('Browse Files'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ],
            ),
          ],

          // Quick Recent Documents Chips
          if (!hasDoc && recentDocs.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text(
              'Or choose from recent:',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: recentDocs.take(3).map((doc) {
                return ActionChip(
                  avatar: const Icon(Icons.picture_as_pdf_rounded, size: 14, color: AppColors.primary),
                  label: Text(
                    doc.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.text,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => _selectDocument(doc),
                  backgroundColor: AppColors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    side: const BorderSide(color: AppColors.border),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildActionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Color> gradientColors,
    required String tag,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.card),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: AppColors.border),
          boxShadow: AppColors.subtleShadow,
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: gradientColors,
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: gradientColors[0].withValues(alpha: 0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(icon, color: Colors.white, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.text,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: gradientColors[0].withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          tag,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: gradientColors[0],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textSecondary,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}
