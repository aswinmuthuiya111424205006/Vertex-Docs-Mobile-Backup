import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../services/pdf_share_engine.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/page_range_selector_widget.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

enum ShareMode { entireDocument, selectedPages }

/// Screen providing secure Android native PDF sharing and selective page extraction.
class SharePdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const SharePdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<SharePdfScreen> createState() => _SharePdfScreenState();
}

class _SharePdfScreenState extends State<SharePdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 1;
  String _sourceLabel = 'Phone Storage';

  ShareMode _shareMode = ShareMode.entireDocument;
  final TextEditingController _pageRangeController = TextEditingController();
  List<int> _selectedPageNumbers = [];
  final TextEditingController _messageController = TextEditingController(
    text: 'Sharing secure PDF via Vertex Docs Mobile.',
  );

  bool _saveCopyInVault = false;
  bool _isProcessing = false;
  String _statusMessage = '';

  @override
  void initState() {
    super.initState();
    // Run background cleanup for expired shares
    PdfShareEngine.cleanupTemporarySharedFiles();

    if (widget.initialFile != null) {
      _loadFile(
        widget.initialFile!,
        widget.initialFileName ?? 'Document.pdf',
        'Local Vault',
      );
    }
  }

  @override
  void dispose() {
    _pageRangeController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _fileSize = file.existsSync() ? file.lengthSync() : 0;
      _selectedPageNumbers.clear();
      _pageRangeController.clear();
    });

    try {
      final bytes = await file.readAsBytes();
      final doc = sf.PdfDocument(inputBytes: bytes);
      setState(() {
        _pageCount = doc.pages.count > 0 ? doc.pages.count : 1;
      });
      doc.dispose();
    } catch (_) {
      setState(() => _pageCount = 1);
    }
  }

  Future<void> _chooseFileSource() async {
    final choice = await PdfSourceSelectionSheet.show(context);
    if (!mounted || choice == null) return;

    if (choice == PdfSourceChoice.localVault) {
      final doc = await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => const LocalVaultPdfPickerModal(),
      );
      if (doc != null && doc.storagePath != null) {
        _loadFile(File(doc.storagePath!), doc.title, 'Local Vault');
      }
    } else if (choice == PdfSourceChoice.deviceStorage) {
      final res = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (res.isNotEmpty && res.first.path != null) {
        final f = File(res.first.path!);
        _loadFile(f, res.first.name, 'Phone Storage');
      }
    }
  }

  Future<void> _executeShare() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _statusMessage = 'Preparing document for sharing...';
    });

    try {
      if (_shareMode == ShareMode.entireDocument) {
        // Direct native sharing of the entire document
        final result = await PdfShareEngine.sharePdf(
          file: _selectedFile!,
          subject: _fileName,
          textMessage: _messageController.text.trim(),
        );

        setState(() => _isProcessing = false);

        if (!mounted) return;
        if (result.status == ShareResultStatus.success) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Document shared successfully.'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } else {
        // Extract selected pages first
        if (_selectedPageNumbers.isEmpty) {
          throw ArgumentError('Please select at least one page to share.');
        }

        setState(() => _statusMessage = 'Extracting selected pages...');
        final export = await PdfShareEngine.extractPagesForSharing(
          sourceFile: _selectedFile!,
          pageNumbers: _selectedPageNumbers,
          saveToVault: _saveCopyInVault,
        );

        setState(() => _statusMessage = 'Opening Android Share Sheet...');
        await PdfShareEngine.sharePdf(
          file: export.exportedFile,
          subject: '${_fileName ?? "Document"}_selected_pages',
          textMessage: _messageController.text.trim(),
        );

        setState(() => _isProcessing = false);

        if (!mounted) return;

        if (_saveCopyInVault && export.document != null) {
          PdfSuccessResultSheet.show(
            context,
            document: export.document!,
            pageCount: export.pageCount,
            toolTitle: 'Share PDF',
            customNote:
                'Extracted ${export.pageCount} pages and saved copy to Vault.',
          );
        }
      }
    } catch (e) {
      setState(() => _isProcessing = false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sharing failed: $e'),
          backgroundColor: AppColors.error,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceColor(context),
      appBar: ToolAppBar(
        title: 'Share PDF',
        subtitle: 'Secure native Android sharing & page extraction',
        actions: [
          IconButton(
            icon: const Icon(Icons.folder_open_rounded),
            tooltip: 'Select Source File',
            onPressed: _chooseFileSource,
          ),
        ],
      ),
      body: Stack(
        children: [
          if (_selectedFile == null)
            Padding(
              padding: const EdgeInsets.all(20),
              child: DocumentPickerHeroCard(
                icon: Icons.share_rounded,
                title: 'Select PDF to Share',
                subtitle: 'Share full documents or extract specific page ranges securely through the native Android system share sheet with complete privacy.',
                onSelectPressed: _chooseFileSource,
              ),
            )
          else
            ListView(
              padding: const EdgeInsets.only(bottom: 100),
              children: [
                PdfFilePickerHeader(
                  file: _selectedFile!,
                  fileName: _fileName ?? '',
                  fileSize: _fileSize,
                  pageCount: _pageCount,
                  sourceLabel: _sourceLabel,
                  onChangeFile: _chooseFileSource,
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildSecurityBadge(),
                      const SizedBox(height: 16),
                      _buildShareModeSelector(),
                      const SizedBox(height: 16),
                      if (_shareMode == ShareMode.selectedPages) ...[
                        _buildPageSelectorCard(),
                        const SizedBox(height: 16),
                      ],
                      _buildMessageCard(),
                    ],
                  ),
                ),
              ],
            ),
          if (_selectedFile != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: FixedBottomActionBar(
                label: _shareMode == ShareMode.entireDocument
                    ? 'Share Document Now'
                    : 'Share Selected Pages (${_selectedPageNumbers.length})',
                icon: Icons.share_rounded,
                onPressed:
                    (_shareMode == ShareMode.entireDocument ||
                        _selectedPageNumbers.isNotEmpty)
                    ? _executeShare
                    : null,
              ),
            ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Processing Share',
              currentStep: _statusMessage,
              progress: 0.5,
            ),
        ],
      ),
    );
  }

  Widget _buildSecurityBadge() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF3E8FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFD8B4FE)),
      ),
      child: Row(
        children: const [
          Icon(Icons.shield_rounded, color: AppColors.primary, size: 24),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'Zero Public Links: Shares directly via Android native intent using temporary content URIs. Your private document is never uploaded to public servers.',
              style: TextStyle(
                fontSize: 12,
                color: Color(0xFF581C87),
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShareModeSelector() {
    return Card(
      elevation: 0,
      color: AppColors.surfaceCardColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.borderColor(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Share Scope',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: () =>
                  setState(() => _shareMode = ShareMode.entireDocument),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      _shareMode == ShareMode.entireDocument
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: _shareMode == ShareMode.entireDocument
                          ? AppColors.primary
                          : Colors.grey,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Entire Document',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            'Share all $_pageCount pages in their original format',
                            style: TextStyle(
                              color: Colors.grey.shade600,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(),
            InkWell(
              onTap: () => setState(() => _shareMode = ShareMode.selectedPages),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      _shareMode == ShareMode.selectedPages
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: _shareMode == ShareMode.selectedPages
                          ? AppColors.primary
                          : Colors.grey,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Extract & Share Selected Pages',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            'Create a temporary lightweight PDF containing only chosen pages',
                            style: TextStyle(
                              color: Colors.grey.shade600,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPageSelectorCard() {
    return Card(
      elevation: 0,
      color: AppColors.surfaceCardColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.borderColor(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Select Pages to Share',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            PageRangeSelectorWidget(
              totalPages: _pageCount,
              controller: _pageRangeController,
              onSelectionChanged: (pages) {
                setState(() => _selectedPageNumbers = pages);
              },
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              activeThumbColor: AppColors.primary,
              title: const Text('Save extracted pages into Vault'),
              subtitle: const Text(
                'Keep a permanent copy of the extracted sub-document',
              ),
              value: _saveCopyInVault,
              onChanged: (v) => setState(() => _saveCopyInVault = v),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageCard() {
    return Card(
      elevation: 0,
      color: AppColors.surfaceCardColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.borderColor(context)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Accompanying Message',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            TextField(
              style: TextStyle(color: AppColors.textColor(context)),
              controller: _messageController,
              maxLines: 2,
              decoration: const InputDecoration(
                hintText: 'Add an optional note for the recipient...',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
