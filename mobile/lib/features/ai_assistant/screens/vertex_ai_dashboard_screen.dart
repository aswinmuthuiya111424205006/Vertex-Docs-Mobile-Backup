import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/ai_agent_theme.dart';
import '../../documents/models/document_model.dart';
import '../../pdf_intelligence/screens/ai_pdf_summarizer_screen.dart';
import '../../pdf_intelligence/screens/pdf_translator_screen.dart';
import '../../pdf_tools/screens/pdf_tools_screen.dart';
import '../../pdf_tools/widgets/local_vault_pdf_picker_modal.dart';
import '../providers/ai_assistant_provider.dart';
import '../widgets/ai_agent_header.dart';
import '../widgets/ai_chat_input_card.dart';
import '../widgets/ai_hero_card.dart';
import '../widgets/ai_quick_suggestions.dart';
import '../widgets/ai_tool_grid_card.dart';
import '../widgets/all_tools_banner_card.dart';
import 'ai_chat_screen.dart';

/// Vertex Docs AI Agent Home Screen.
///
/// Production-grade AI Assistant screen adhering to the official
/// Vertex Docs green-and-white brand identity (#008F45 / #00552F / #00B956).
class VertexAiDashboardScreen extends StatefulWidget {
  final DocumentModel? initialDocument;
  final VoidCallback? onNavigateToTools;
  final VoidCallback? onBackToHome;
  final bool animateHero;

  const VertexAiDashboardScreen({
    super.key,
    this.initialDocument,
    this.onNavigateToTools,
    this.onBackToHome,
    this.animateHero = true,
  });

  @override
  State<VertexAiDashboardScreen> createState() =>
      _VertexAiDashboardScreenState();
}

class _VertexAiDashboardScreenState extends State<VertexAiDashboardScreen> {
  final TextEditingController _chatInputController = TextEditingController();

  DocumentModel? _selectedDocument;
  String? _pickedLocalPath;
  String? _pickedFileName;
  int _pickedFileSize = 0;
  bool _isProcessingChat = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialDocument != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _selectDocument(widget.initialDocument!);
        }
      });
    }
  }

  @override
  void dispose() {
    _chatInputController.dispose();
    super.dispose();
  }

  void _selectDocument(DocumentModel doc) {
    setState(() {
      _selectedDocument = doc;
      _pickedLocalPath = doc.storagePath;
      _pickedFileName = doc.fileName.isNotEmpty ? doc.fileName : doc.title;
      _pickedFileSize = doc.fileSizeBytes;
    });

    // Sync with AiAssistantProvider
    context.read<AiAssistantProvider>().attachDocument(
      title: _pickedFileName ?? doc.title,
      id: doc.id,
      isLocal: doc.isLocallyAvailable,
      localPath: doc.storagePath,
      sizeBytes: doc.fileSizeBytes,
      mimeType: doc.mimeType,
    );
  }

  void _detachDocument() {
    setState(() {
      _selectedDocument = null;
      _pickedLocalPath = null;
      _pickedFileName = null;
      _pickedFileSize = 0;
    });
    context.read<AiAssistantProvider>().detachDocument();
  }

  Future<void> _pickFromLocalVault() async {
    final docs = await LocalVaultPdfPickerModal.show(context);
    if (docs != null && docs.isNotEmpty) {
      _selectDocument(docs.first);
    }
  }

  Future<void> _pickFromDevice() async {
    try {
      final pickedFiles = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (pickedFiles.isNotEmpty) {
        final platformFile = pickedFiles.first;
        if (platformFile.path == null) return;

        final path = platformFile.path!;
        final name = platformFile.name;
        final file = File(path);
        final size = await file.length();

        final doc = DocumentModel(
          id: 'temp_${DateTime.now().millisecondsSinceEpoch}',
          title: name.replaceAll('.pdf', ''),
          fileName: name,
          mimeType: 'application/pdf',
          fileSizeBytes: size,
          storagePath: path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );

        _selectDocument(doc);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to pick document: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _showDocumentSourceSheet({Function(DocumentModel)? onDocSelected}) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AiAgentTheme.cardSurface(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AiAgentTheme.border(context),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Select PDF Document',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: AiAgentTheme.primaryText(context),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Choose a PDF to analyze with Vertex AI',
                style: TextStyle(
                  fontSize: 13,
                  color: AiAgentTheme.secondaryText(context),
                ),
              ),
              const SizedBox(height: 18),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AiAgentTheme.lightGreen,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.inventory_2_outlined,
                    color: AiAgentTheme.primaryGreen,
                    size: 22,
                  ),
                ),
                title: Text(
                  'Local Vault',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AiAgentTheme.primaryText(context),
                  ),
                ),
                subtitle: Text(
                  'Select from saved local documents',
                  style: TextStyle(
                    fontSize: 12,
                    color: AiAgentTheme.secondaryText(context),
                  ),
                ),
                trailing: const Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 15,
                  color: AiAgentTheme.primaryGreen,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await _pickFromLocalVault();
                  if (_selectedDocument != null) {
                    onDocSelected?.call(_selectedDocument!);
                  }
                },
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AiAgentTheme.lightGreen,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.upload_file_rounded,
                    color: AiAgentTheme.primaryGreen,
                    size: 22,
                  ),
                ),
                title: Text(
                  'Browse Device Storage',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AiAgentTheme.primaryText(context),
                  ),
                ),
                subtitle: Text(
                  'Pick a file from downloads or phone memory',
                  style: TextStyle(
                    fontSize: 12,
                    color: AiAgentTheme.secondaryText(context),
                  ),
                ),
                trailing: const Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 15,
                  color: AiAgentTheme.primaryGreen,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  await _pickFromDevice();
                  if (_selectedDocument != null) {
                    onDocSelected?.call(_selectedDocument!);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showHelpDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AiAgentTheme.cardSurface(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: AiAgentTheme.border(context)),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                gradient: AiAgentTheme.glowGradient,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.auto_awesome,
                color: Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'About Vertex AI',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AiAgentTheme.primaryText(context),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Vertex Docs AI is your intelligent document assistant powered by enterprise-grade document intelligence:',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AiAgentTheme.primaryText(context),
              ),
            ),
            const SizedBox(height: 14),
            _buildHelpBullet('Summarize large PDFs into executive key points.'),
            _buildHelpBullet(
              'Translate documents to Tamil, English, and Hindi.',
            ),
            _buildHelpBullet('Conversational Q&A with page-level citations.'),
            _buildHelpBullet('Simplifies complex legal and technical topics.'),
            _buildHelpBullet('Converts PDFs into clean, structured Markdown.'),
            _buildHelpBullet(
              'Extracts critical dates, obligations, and figures.',
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AiAgentTheme.lightGreen,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.shield_rounded,
                    color: AiAgentTheme.primaryGreen,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Your documents remain private, secure, and encrypted.',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AiAgentTheme.deepEmerald,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: ElevatedButton.styleFrom(
              backgroundColor: AiAgentTheme.primaryGreen,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  Widget _buildHelpBullet(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '• ',
            style: TextStyle(
              color: AiAgentTheme.primaryGreen,
              fontWeight: FontWeight.bold,
            ),
          ),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                color: AiAgentTheme.secondaryText(context),
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==================== WORKFLOW NAVIGATION ====================

  void _navigateToSummarize() {
    if (_selectedDocument != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              AiPdfSummarizerScreen(initialDocument: _selectedDocument),
        ),
      );
    } else {
      _showDocumentSourceSheet(
        onDocSelected: (doc) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => AiPdfSummarizerScreen(initialDocument: doc),
            ),
          );
        },
      );
    }
  }

  void _navigateToTranslate() {
    if (_selectedDocument != null) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              PdfTranslatorScreen(initialDocument: _selectedDocument),
        ),
      );
    } else {
      _showDocumentSourceSheet(
        onDocSelected: (doc) {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => PdfTranslatorScreen(initialDocument: doc),
            ),
          );
        },
      );
    }
  }

  void _navigateToConvertPdf() {
    if (_selectedDocument != null) {
      _navigateToChat('Convert this PDF into Word.');
    } else {
      _showDocumentSourceSheet(
        onDocSelected: (_) {
          _navigateToChat('Convert this PDF into Word.');
        },
      );
    }
  }

  void _navigateToMergePdfs() {
    if (_selectedDocument != null) {
      _navigateToChat('I want to merge this PDF with another file.');
    } else {
      _showDocumentSourceSheet(
        onDocSelected: (_) {
          _navigateToChat('I want to merge this PDF with another file.');
        },
      );
    }
  }

  void _navigateToCompressPdf() {
    if (_selectedDocument != null) {
      _navigateToChat('Compress this PDF to reduce its file size.');
    } else {
      _showDocumentSourceSheet(
        onDocSelected: (_) {
          _navigateToChat('Compress this PDF to reduce its file size.');
        },
      );
    }
  }

  void _navigateToOcrExtract() {
    if (_selectedDocument != null) {
      _navigateToChat('Extract text and data from this scanned PDF using OCR.');
    } else {
      _showDocumentSourceSheet(
        onDocSelected: (_) {
          _navigateToChat(
            'Extract text and data from this scanned PDF using OCR.',
          );
        },
      );
    }
  }

  void _navigateToPdfSecurity() {
    if (_selectedDocument != null) {
      _navigateToChat('Protect this PDF with a password and encryption.');
    } else {
      _showDocumentSourceSheet(
        onDocSelected: (_) {
          _navigateToChat('Protect this PDF with a password and encryption.');
        },
      );
    }
  }

  void _navigateToChat([String? prompt]) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AiChatScreen(
          initialDocumentId: _selectedDocument?.id,
          initialDocumentTitle: _selectedDocument?.title ?? _pickedFileName,
          initialIsLocal: _selectedDocument?.isLocallyAvailable ?? true,
          initialLocalPath: _pickedLocalPath,
          initialPrompt: prompt,
        ),
      ),
    );
  }

  void _handleChatSubmit(String prompt) {
    final cleanPrompt = prompt.trim();
    if (cleanPrompt.isEmpty) return;

    setState(() {
      _isProcessingChat = true;
    });

    _chatInputController.clear();
    _navigateToChat(cleanPrompt);

    if (mounted) {
      setState(() {
        _isProcessingChat = false;
      });
    }
  }

  void _navigateToAllTools() {
    if (widget.onNavigateToTools != null) {
      widget.onNavigateToTools!();
    } else {
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const PdfToolsScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AiAgentTheme.background(context),
      body: SafeArea(
        child: Column(
          children: [
            // Clean Header
            AiAgentHeader(onBack: widget.onBackToHome, onHelp: _showHelpDialog),

            // Scrollable Content
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 8.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Premium Green Hero Section
                    AiHeroCard(animate: widget.animateHero),
                    const SizedBox(height: 10),

                    // AI Chat Input Card
                    AiChatInputCard(
                      controller: _chatInputController,
                      attachedDocument: _selectedDocument,
                      attachedFileName: _pickedFileName,
                      attachedFileSize: _pickedFileSize,
                      isSending: _isProcessingChat,
                      onAttachTap: _showDocumentSourceSheet,
                      onDetachTap: _detachDocument,
                      onMicTap: () => _navigateToChat(),
                      onSend: _handleChatSubmit,
                    ),
                    const SizedBox(height: 8),

                    // Quick Prompt Suggestions
                    AiQuickSuggestions(
                      onSummarize: _navigateToSummarize,
                      onTranslateTamil: _navigateToTranslate,
                      onExplainTopic: () => _navigateToChat(
                        'Please explain the core concepts of this document clearly.',
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Section Title: Quick-access Tools
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Quick-Access Tools',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AiAgentTheme.primaryText(context),
                            letterSpacing: -0.3,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AiAgentTheme.lightGreen,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            '6 TOOLS',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: AiAgentTheme.primaryGreen,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // 3-Column Tool Grid
                    GridView.count(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisCount: 3,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 1.05,
                      children: [
                        AiToolGridCard(
                          title: 'Convert PDF',
                          icon: Icons.transform_rounded,
                          accentColor: AiAgentTheme.primaryGreenColor(context),
                          onTap: _navigateToConvertPdf,
                        ),
                        AiToolGridCard(
                          title: 'Merge PDFs',
                          icon: Icons.call_merge_rounded,
                          accentColor: AiAgentTheme.primaryGreenColor(context),
                          onTap: _navigateToMergePdfs,
                        ),
                        AiToolGridCard(
                          title: 'Compress PDF',
                          icon: Icons.compress_rounded,
                          accentColor: AiAgentTheme.primaryGreenColor(context),
                          onTap: _navigateToCompressPdf,
                        ),
                        AiToolGridCard(
                          title: 'OCR & Extract',
                          icon: Icons.document_scanner_rounded,
                          accentColor: AiAgentTheme.primaryGreenColor(context),
                          onTap: _navigateToOcrExtract,
                        ),
                        AiToolGridCard(
                          title: 'Translate',
                          icon: Icons.translate_rounded,
                          accentColor: AiAgentTheme.primaryGreenColor(context),
                          onTap: _navigateToTranslate,
                        ),
                        AiToolGridCard(
                          title: 'PDF Security',
                          icon: Icons.security_rounded,
                          accentColor: AiAgentTheme.primaryGreenColor(context),
                          onTap: _navigateToPdfSecurity,
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    // All 74 Tools Integration Banner Shortcut
                    AllToolsBannerCard(
                      toolCount: 74,
                      onTap: _navigateToAllTools,
                    ),

                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
