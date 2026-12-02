import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/universal_operation_success_screen.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/tool_app_bar.dart';

/// Redact PDF Screen with strict JM Doxs Green Brand UI Consistency.
///
/// Follows the official JM Doxs visual identity:
/// - Deep Black: #020B07
/// - Forest Green: #003B20
/// - Emerald Green: #00A844
/// - Neon Green: #39FF14
/// - Soft White: #F7FAF8
/// - White: #FFFFFF
class RedactPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const RedactPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<RedactPdfScreen> createState() => _RedactPdfScreenState();
}

class _RedactPdfScreenState extends State<RedactPdfScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  String _redactionMode = 'text'; // 'text' | 'box'
  final _searchQueryController = TextEditingController();

  // Coordinate Box State
  int _targetPage = 1;
  double _x = 40;
  double _y = 100;
  double _width = 300;
  double _height = 30;

  bool _sanitizeMetadata = true;
  bool _isProcessing = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadFile(
        widget.initialFile!,
        widget.initialFileName ?? 'Document.pdf',
        'Local Vault',
      );
    }
  }

  @override
  void didUpdateWidget(covariant RedactPdfScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFile != oldWidget.initialFile &&
        widget.initialFile != null) {
      _loadFile(
        widget.initialFile!,
        widget.initialFileName ?? 'Document.pdf',
        'Local Vault',
      );
    }
  }

  @override
  void dispose() {
    _searchQueryController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
    });

    final size = await file.length();
    final pages = await LocalPdfService.getPageCount(file);
    if (mounted) {
      setState(() {
        _fileSize = size;
        _pageCount = pages;
        _targetPage = 1;
      });
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Redact',
    );
    if (choice == null || !mounted) return;

    if (choice == PdfSourceChoice.localVault) {
      final docs = await LocalVaultPdfPickerModal.show(context);
      if (docs != null && docs.isNotEmpty && docs.first.storagePath != null) {
        final f = File(docs.first.storagePath!);
        if (await f.exists()) {
          await _loadFile(f, docs.first.fileName, 'Local Vault');
        }
      }
    } else {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (files.isNotEmpty && files.first.path != null) {
        final f = File(files.first.path!);
        await _loadFile(f, files.first.name, 'Phone Storage');
      }
    }
  }

  Future<void> _confirmAndExecuteRedaction() async {
    if (_selectedFile == null) {
      setState(() => _errorMessage = 'Please select a PDF document first.');
      return;
    }

    if (_redactionMode == 'text' &&
        _searchQueryController.text.trim().isEmpty) {
      setState(() => _errorMessage = 'Please enter search text to redact.');
      return;
    }

    // Display permanent redaction confirmation with JM Doxs Green branding
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(Icons.shield_outlined, color: AppColors.forestGreen, size: 24),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Confirm Redaction',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: AppColors.textColor(context),
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Redaction is irreversible and permanent. Both visible raster pixels and underlying content stream characters are purged.',
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.textColor(context),
              ),
            ),
            SizedBox(height: 12),
            Text(
              'The original document is preserved. A sanitized copy will be saved to your Local Vault.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: TextStyle(
                color: AppColors.textSecondaryColor(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.forestGreen,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Proceed with Redaction',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      final outName =
          'Redacted_${_fileName?.replaceAll('.pdf', '') ?? 'document'}';
      List<RedactionBox>? boxes;
      String? query;

      if (_redactionMode == 'text') {
        query = _searchQueryController.text.trim();
      } else {
        boxes = [
          RedactionBox(
            pageNumber: _targetPage,
            x: _x,
            y: _y,
            width: _width,
            height: _height,
          ),
        ];
      }

      final result = await LocalPdfService.redactPdf(
        file: _selectedFile!,
        searchQuery: query,
        regions: boxes,
        sanitizeMetadata: _sanitizeMetadata,
        outputTitle: outName,
      );

      if (!mounted) return;
      context.read<DocumentProvider>().addDocument(result.document);

      setState(() {
        _isProcessing = false;
      });

      await UniversalOperationSuccessScreen.show(
        context,
        document: result.document,
        operationName: 'Redact PDF',
        successTitle: 'Redaction Completed Successfully!',
        successDescription:
            'Permanently removed ${result.redactedOccurrences} confidential occurrences and sanitized stream bytes.',
        originalFileName: _fileName,
        originalFileSizeBytes: _fileSize,
        pageCount: result.pageCount,
        securityNote: result.metadataSanitized
            ? 'Content stream purged & metadata sanitized'
            : 'Content stream purged',
        customMetrics: {
          'Redacted Items': '${result.redactedOccurrences}',
          'Mode': _redactionMode == 'text'
              ? 'Search & Redact'
              : 'Coordinate Box',
          'Metadata Sanitized': result.metadataSanitized ? 'Yes' : 'No',
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceAll('Exception: ', '');
          _isProcessing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      resizeToAvoidBottomInset: true,
      appBar: const ToolAppBar(
        title: 'Redact PDF',
        subtitle: 'Permanently blackout confidential text and areas',
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_selectedFile == null)
              _buildPickFileCard()
            else
              PdfFilePickerHeader(
                file: _selectedFile!,
                fileName: _fileName ?? 'Document.pdf',
                fileSize: _fileSize,
                pageCount: _pageCount,
                sourceLabel: _sourceLabel,
                onChangeFile: _pickFile,
              ),
            const SizedBox(height: 16),

            // Warning Notice Card (Strict JM Doxs Green Branding)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.borderStrong),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppColors.forestGreen.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.shield_outlined,
                      color: AppColors.forestGreen,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Irreversible Confidential Redaction',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: AppColors.forestGreen,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Permanently blacks out target areas and purges text bytes from PDF streams. Text cannot be copied or extracted.',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondaryColor(context),
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Mode Selector (Responsive Tabs without overflow)
            _buildResponsiveModeSelector(),
            const SizedBox(height: 16),

            // Mode Configuration Card
            _buildConfigurationCard(),
            const SizedBox(height: 16),

            // Metadata Sanitization Card
            _buildMetadataSanitizationCard(),
            const SizedBox(height: 16),

            if (_errorMessage != null)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.error),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: AppColors.error,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // Bottom space for comfortable scroll clearance
            const SizedBox(height: 20),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomActionBar(),
    );
  }

  /// Responsive Segmented Mode Selector (Zero overflow on all mobile widths)
  Widget _buildResponsiveModeSelector() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceMutedColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildModeTabItem(
              title: 'Search & Redact',
              icon: Icons.search_rounded,
              isSelected: _redactionMode == 'text',
              onTap: () => setState(() => _redactionMode = 'text'),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _buildModeTabItem(
              title: 'Coordinate Box',
              icon: Icons.crop_square_rounded,
              isSelected: _redactionMode == 'box',
              onTap: () => setState(() => _redactionMode = 'box'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeTabItem({
    required String title,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeInOut,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.forestGreen : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: AppColors.forestGreen.withValues(alpha: 0.18),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected
                    ? AppColors.neonGreen
                    : AppColors.textSecondaryColor(context),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                    color: isSelected
                        ? Colors.white
                        : AppColors.textSecondaryColor(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConfigurationCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: _redactionMode == 'text'
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.search_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Target Text Search Query',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: AppColors.textColor(context),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  style: TextStyle(color: AppColors.textColor(context)),
                  controller: _searchQueryController,
                  decoration: InputDecoration(
                    labelText: 'Text to Redact',
                    labelStyle: TextStyle(
                      color: AppColors.textSecondaryColor(context),
                    ),
                    hintText: 'e.g. Confidential, SSN, Account Number',
                    prefixIcon: const Icon(
                      Icons.format_strikethrough_rounded,
                      size: 20,
                      color: AppColors.primary,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: AppColors.primary,
                        width: 2,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: AppColors.borderColor(context),
                      ),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'All occurrences of this text across all pages will be permanently redacted.',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.crop_square_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Coordinate Redaction Bounds',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: AppColors.textColor(context),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Target Page',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMutedColor(context),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppColors.borderColor(context),
                        ),
                      ),
                      child: DropdownButton<int>(
                        value: _targetPage.clamp(
                          1,
                          _pageCount > 0 ? _pageCount : 1,
                        ),
                        underline: const SizedBox(),
                        isDense: true,
                        icon: const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          color: AppColors.forestGreen,
                        ),
                        items: List.generate(
                          _pageCount > 0 ? _pageCount : 1,
                          (index) => DropdownMenuItem(
                            value: index + 1,
                            child: Text(
                              'Page ${index + 1} of ${_pageCount > 0 ? _pageCount : 1}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                        onChanged: (val) {
                          if (val != null) setState(() => _targetPage = val);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'X Offset: ${_x.toInt()} pt',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondaryColor(context),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              activeTrackColor: AppColors.primary,
                              inactiveTrackColor: AppColors.borderColor(
                                context,
                              ),
                              thumbColor: AppColors.forestGreen,
                              overlayColor: AppColors.primary.withValues(
                                alpha: 0.15,
                              ),
                            ),
                            child: Slider(
                              value: _x,
                              min: 0,
                              max: 400,
                              onChanged: (v) => setState(() => _x = v),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Y Offset: ${_y.toInt()} pt',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondaryColor(context),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              activeTrackColor: AppColors.primary,
                              inactiveTrackColor: AppColors.borderColor(
                                context,
                              ),
                              thumbColor: AppColors.forestGreen,
                              overlayColor: AppColors.primary.withValues(
                                alpha: 0.15,
                              ),
                            ),
                            child: Slider(
                              value: _y,
                              min: 0,
                              max: 700,
                              onChanged: (v) => setState(() => _y = v),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Box Width: ${_width.toInt()} pt',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondaryColor(context),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              activeTrackColor: AppColors.primary,
                              inactiveTrackColor: AppColors.borderColor(
                                context,
                              ),
                              thumbColor: AppColors.forestGreen,
                              overlayColor: AppColors.primary.withValues(
                                alpha: 0.15,
                              ),
                            ),
                            child: Slider(
                              value: _width,
                              min: 40,
                              max: 500,
                              onChanged: (v) => setState(() => _width = v),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Box Height: ${_height.toInt()} pt',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondaryColor(context),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              activeTrackColor: AppColors.primary,
                              inactiveTrackColor: AppColors.borderColor(
                                context,
                              ),
                              thumbColor: AppColors.forestGreen,
                              overlayColor: AppColors.primary.withValues(
                                alpha: 0.15,
                              ),
                            ),
                            child: Slider(
                              value: _height,
                              min: 15,
                              max: 200,
                              onChanged: (v) => setState(() => _height = v),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _buildMetadataSanitizationCard() {
    return Material(
      color: AppColors.surfaceCardColor(context),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderColor(context)),
          boxShadow: AppColors.subtleShadow,
        ),
        child: SwitchListTile.adaptive(
          value: _sanitizeMetadata,
          contentPadding: EdgeInsets.zero,
          activeTrackColor: AppColors.primary,
          activeThumbColor: AppColors.forestGreen,
          secondary: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.verified_user_outlined,
              size: 20,
              color: AppColors.forestGreen,
            ),
          ),
          title: Text(
            'Sanitize Document Metadata',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: AppColors.textColor(context),
            ),
          ),
          subtitle: Text(
            'Wipes author, title, keywords, and creation tools to prevent metadata leakage.',
            style: TextStyle(
              fontSize: 11,
              color: AppColors.textSecondaryColor(context),
              height: 1.3,
            ),
          ),
          onChanged: (v) => setState(() => _sanitizeMetadata = v),
        ),
      ),
    );
  }

  Widget _buildBottomActionBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        border: Border(
          top: BorderSide(color: AppColors.borderColor(context), width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        child: SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _isProcessing ? null : _confirmAndExecuteRedaction,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.disabledBackground,
              disabledForegroundColor: AppColors.disabledForeground,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
            child: _isProcessing
                ? const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          'Purging & Sanitizing...',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  )
                : const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.format_strikethrough_rounded,
                        size: 20,
                        color: Colors.white,
                      ),
                      SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          'Apply Permanent Redaction',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildPickFileCard() {
    return GestureDetector(
      onTap: _pickFile,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.borderColor(context), width: 1.5),
          boxShadow: AppColors.subtleShadow,
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.format_strikethrough_rounded,
                size: 36,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Select PDF to Redact',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Choose from Phone Storage or Local Vault',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
