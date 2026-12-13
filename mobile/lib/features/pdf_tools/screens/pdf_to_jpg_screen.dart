import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;

import '../../../core/constants/app_colors.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/file_utils.dart';
import '../../../core/widgets/universal_operation_success_screen.dart';
import '../../documents/models/document_model.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

/// PDF to JPG / PNG Conversion Screen with responsive layout and JM Doxs Green Branding.
///
/// Follows the official JM Doxs visual identity:
/// - Deep Black: #020B07
/// - Forest Green: #003B20
/// - Emerald Green: #00A844
/// - Neon Green: #39FF14
/// - Soft White: #F7FAF8
/// - White: #FFFFFF
class PdfToJpgScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const PdfToJpgScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<PdfToJpgScreen> createState() => _PdfToJpgScreenState();
}

class _PdfToJpgScreenState extends State<PdfToJpgScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  String _format = 'jpg';
  int _quality = 85;
  bool _asZip = true;
  bool _isProcessing = false;
  String _processingStep = 'Rendering document raster pages...';
  double _processingProgress = 0.0;
  String? _errorMessage;
  PdfToJpgResult? _result;

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      if (widget.initialFile!.existsSync()) {
        final size = widget.initialFile!.lengthSync();
        int count = 1;
        try {
          final doc = sf.PdfDocument(
            inputBytes: widget.initialFile!.readAsBytesSync(),
          );
          count = doc.pages.count;
          doc.dispose();
        } catch (_) {}
        _selectedFile = widget.initialFile;
        _fileName = widget.initialFileName ?? 'Document.pdf';
        _sourceLabel = 'Local Vault';
        _fileSize = size;
        _pageCount = count;
      } else {
        _loadFile(
          widget.initialFile!,
          widget.initialFileName ?? 'Document.pdf',
          'Local Vault',
        );
      }
    }
  }

  @override
  void didUpdateWidget(covariant PdfToJpgScreen oldWidget) {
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

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
      _result = null;
    });

    final size = await file.length();
    final pages = await LocalPdfService.getPageCount(file);

    if (mounted) {
      setState(() {
        _fileSize = size;
        _pageCount = pages;
      });
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF to Convert to Images',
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

  Future<void> _executeConversion() async {
    if (_selectedFile == null) return;

    setState(() {
      _isProcessing = true;
      _processingStep = 'Exporting pages to ${_format.toUpperCase()}...';
      _processingProgress = 0.35;
      _errorMessage = null;
    });

    try {
      final docProvider = context.read<DocumentProvider>();
      final res = await LocalPdfService.pdfToJpg(
        _selectedFile!,
        format: _format,
        quality: _quality,
        asZip: _asZip,
        deleteTempImagesAfterZip: _asZip,
        currentUsedBytes: docProvider.actualVaultUsageBytes,
        onProgress: (prog, step) {
          if (mounted) {
            setState(() {
              _processingProgress = prog;
              _processingStep = step;
            });
          }
        },
      );

      if (!mounted) return;

      DocumentModel? docModel;
      final now = DateTime.now();
      final userId = docProvider.currentUserId;

      if (_asZip && res.zipFile != null) {
        final zipFile = res.zipFile!;
        final zipName = zipFile.path.split(RegExp(r'[\\/]')).last;
        final zipLength = zipFile.existsSync() ? zipFile.lengthSync() : 0;
        final zipChecksum =
            res.zipChecksumSha256 ??
            await LocalStorageService.calculateSha256(zipFile);

        docModel = DocumentModel(
          id: 'local-img-${now.microsecondsSinceEpoch}',
          title: zipName.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), ''),
          fileName: zipName,
          originalFileName: zipName,
          storedFileName: zipName,
          fileExtension: 'zip',
          mimeType: 'application/zip',
          fileSizeBytes: zipLength,
          checksumSha256: zipChecksum,
          storagePath: zipFile.path,
          createdAt: now,
          updatedAt: now,
          importedAt: now,
          syncStatus: SyncStatus.localOnly,
          userId: userId,
        );
        await docProvider.addDocument(docModel);
      } else if (res.imageFiles.isNotEmpty) {
        for (int i = 0; i < res.imageFiles.length; i++) {
          final imgFile = res.imageFiles[i];
          final fileName = imgFile.path.split(RegExp(r'[\\/]')).last;
          final baseName = fileName.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '');
          final fileLength = imgFile.existsSync() ? imgFile.lengthSync() : 0;
          final checksum =
              res.imageChecksums[imgFile.path] ??
              await LocalStorageService.calculateSha256(imgFile);

          final entryDoc = DocumentModel(
            id: 'local-img-${now.microsecondsSinceEpoch}-$i',
            title: baseName,
            fileName: fileName,
            originalFileName: fileName,
            storedFileName: fileName,
            fileExtension: _format,
            mimeType: _format == 'png' ? 'image/png' : 'image/jpeg',
            fileSizeBytes: fileLength,
            checksumSha256: checksum,
            storagePath: imgFile.path,
            createdAt: now,
            updatedAt: now,
            importedAt: now,
            syncStatus: SyncStatus.localOnly,
            userId: userId,
          );
          await docProvider.addDocument(entryDoc);
          docModel ??= entryDoc;
        }
      }

      if (!mounted) return;
      setState(() {
        _result = res;
        _isProcessing = false;
      });

      if (docModel != null) {
        await UniversalOperationSuccessScreen.show(
          context,
          document: docModel,
          operationName: 'PDF to ${_format.toUpperCase()}',
          successTitle: 'Images Converted Successfully!',
          successDescription:
              'Extracted ${res.totalImages} pages into high-resolution ${_format.toUpperCase()} images.',
          originalFileName: _fileName,
          originalFileSizeBytes: _fileSize,
          pageCount: _pageCount,
          imageCount: res.totalImages,
          securityNote: 'Preserved locally in your private JM Doxs Vault',
          customMetrics: {
            'Format': _format.toUpperCase(),
            'Quality': '$_quality%',
            'Extracted Images': '${res.totalImages}',
            'Archive': _asZip ? 'ZIP Archive' : 'Direct Images',
          },
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().replaceFirst('Exception: ', '');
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
        title: 'PDF to JPG',
        subtitle: 'Extract pages to crisp, high-resolution images',
      ),
      bottomNavigationBar: _selectedFile != null
          ? _buildStickyBottomActionBar()
          : null,
      body: Stack(
        children: [
          SingleChildScrollView(
            // 120px bottom padding ensures the last card is never covered by the sticky button
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_selectedFile == null)
                  _buildPickFileCard()
                else ...[
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'Document.pdf',
                    fileSize: _fileSize,
                    pageCount: _pageCount,
                    sourceLabel: _sourceLabel,
                    onChangeFile: _pickFile,
                  ),
                  const SizedBox(height: 16),

                  // Image Extraction Profile Card
                  _buildExtractionProfileCard(),
                  const SizedBox(height: 16),

                  // Export Format, Quality & ZIP Options Card
                  _buildExportOptionsCard(),
                  const SizedBox(height: 16),

                  if (_errorMessage != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.error.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: AppColors.error.withValues(alpha: 0.4),
                        ),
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
                                color: AppColors.error,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  if (_result != null) _buildResultCard(),
                ],
              ],
            ),
          ),

          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Converting to Images',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  /// Empty State Hero Card with JM Doxs Green branding
  Widget _buildPickFileCard() {
    return GestureDetector(
      onTap: _pickFile,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.borderColor(context), width: 1.5),
          boxShadow: AppColors.subtleShadow,
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: AppColors.primarySoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.picture_as_pdf_rounded,
                size: 36,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Select PDF Document',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Extract individual pages into crisp, high-resolution JPG or PNG images with ZIP packaging.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondaryColor(context),
                height: 1.35,
              ),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.forestGreen,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, color: Colors.white, size: 18),
                  SizedBox(width: 6),
                  Text(
                    'Choose PDF File',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Responsive Image Extraction Profile Card
  Widget _buildExtractionProfileCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.analytics_outlined,
                  size: 16,
                  color: AppColors.forestGreen,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Image Extraction Profile',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textColor(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final isVeryNarrow = constraints.maxWidth < 320;
              if (isVeryNarrow) {
                return Column(
                  children: [
                    _buildProfileTile(
                      icon: Icons.pages_rounded,
                      label: 'Total Pages',
                      value: '$_pageCount pages',
                    ),
                    const SizedBox(height: 8),
                    _buildProfileTile(
                      icon: Icons.data_usage_rounded,
                      label: 'Source Size',
                      value: FileUtils.formatBytes(_fileSize),
                    ),
                    const SizedBox(height: 8),
                    _buildProfileTile(
                      icon: Icons.photo_size_select_actual_rounded,
                      label: 'Target Format',
                      value: '${_format.toUpperCase()} ($_quality%)',
                    ),
                  ],
                );
              } else {
                return Row(
                  children: [
                    Expanded(
                      child: _buildProfileTile(
                        icon: Icons.pages_rounded,
                        label: 'Total Pages',
                        value: '$_pageCount',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildProfileTile(
                        icon: Icons.data_usage_rounded,
                        label: 'Source Size',
                        value: FileUtils.formatBytes(_fileSize),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildProfileTile(
                        icon: Icons.photo_size_select_actual_rounded,
                        label: 'Format',
                        value: _format.toUpperCase(),
                      ),
                    ),
                  ],
                );
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildProfileTile({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      constraints: const BoxConstraints(minHeight: 70),
      decoration: BoxDecoration(
        color: AppColors.surfaceMutedColor(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppColors.borderColor(context).withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: AppColors.primary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: AppColors.textColor(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Responsive Export Options Card (Vertically stacked on mobile, side-by-side on tablet)
  Widget _buildExportOptionsCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tune_rounded, color: AppColors.primary, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Export Format & Quality',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: AppColors.textColor(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Responsive Dropdowns: Stacks on mobile (< 500px), side-by-side on tablet
          LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 500;
              if (isCompact) {
                return Column(
                  children: [
                    _buildFormatDropdown(),
                    const SizedBox(height: 14),
                    _buildQualityDropdown(),
                  ],
                );
              } else {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _buildFormatDropdown()),
                    const SizedBox(width: 16),
                    Expanded(child: _buildQualityDropdown()),
                  ],
                );
              }
            },
          ),
          const SizedBox(height: 16),

          // ZIP Archive Option (Non-overlapping, green toggle)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceMutedColor(context),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppColors.borderColor(context).withValues(alpha: 0.7),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.archive_outlined,
                    size: 20,
                    color: AppColors.forestGreen,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Package All Images into ZIP',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppColors.textColor(context),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Bundles all extracted pages into a single compressed archive for quick sharing.',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.textSecondaryColor(context),
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Switch.adaptive(
                  value: _asZip,
                  activeTrackColor: AppColors.primary,
                  activeThumbColor: AppColors.forestGreen,
                  onChanged: (v) => setState(() => _asZip = v),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormatDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Image Format',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondaryColor(context),
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          initialValue: _format,
          isExpanded: true,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: AppColors.forestGreen,
          ),
          decoration: InputDecoration(
            prefixIcon: const Icon(
              Icons.image_outlined,
              color: AppColors.primary,
              size: 20,
            ),
            filled: true,
            fillColor: AppColors.inputFillColor(context),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.borderColor(context)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.borderColor(context)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.primary, width: 2),
            ),
          ),
          items: [
            DropdownMenuItem(
              value: 'jpg',
              child: Text(
                'JPG (Smaller file size, compressed)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textColor(context),
                ),
              ),
            ),
            DropdownMenuItem(
              value: 'png',
              child: Text(
                'PNG (High quality, lossless raster)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textColor(context),
                ),
              ),
            ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _format = v);
          },
        ),
      ],
    );
  }

  Widget _buildQualityDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Image Quality',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.textSecondaryColor(context),
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<int>(
          initialValue: _quality,
          isExpanded: true,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: AppColors.forestGreen,
          ),
          decoration: InputDecoration(
            prefixIcon: const Icon(
              Icons.tune_rounded,
              color: AppColors.primary,
              size: 20,
            ),
            filled: true,
            fillColor: AppColors.inputFillColor(context),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.borderColor(context)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.borderColor(context)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.primary, width: 2),
            ),
          ),
          items: [
            DropdownMenuItem(
              value: 70,
              child: Text(
                'Standard (70% - Compact web size)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textColor(context),
                ),
              ),
            ),
            DropdownMenuItem(
              value: 85,
              child: Text(
                'High (85% - Recommended clarity)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textColor(context),
                ),
              ),
            ),
            DropdownMenuItem(
              value: 100,
              child: Text(
                'Maximum (100% - Pixel-perfect raster)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textColor(context),
                ),
              ),
            ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _quality = v);
          },
        ),
      ],
    );
  }

  /// Sticky Bottom Action Bar with responsive text, summary, and SafeArea
  Widget _buildStickyBottomActionBar() {
    final labelText = _pageCount > 0
        ? 'Convert $_pageCount ${_pageCount == 1 ? "Page" : "Pages"} to ${_format.toUpperCase()}'
        : 'Convert PDF to ${_format.toUpperCase()}';

    final summaryText =
        '$_pageCount ${_pageCount == 1 ? "page" : "pages"}  •  ${_format.toUpperCase()} ($_quality%)  •  ${_asZip ? "ZIP Archive" : "Direct Images"}';

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        border: Border(
          top: BorderSide(color: AppColors.borderColor(context), width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            offset: const Offset(0, -4),
            blurRadius: 16,
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  summaryText,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondaryColor(context),
                  ),
                ),
              ),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: !_isProcessing ? _executeConversion : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: AppColors.disabledBackground,
                    disabledForegroundColor: AppColors.disabledForeground,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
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
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            ),
                            SizedBox(width: 10),
                            Flexible(
                              child: Text(
                                'Converting Pages...',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.image_rounded,
                              size: 20,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                labelText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// On-page Result Card after conversion
  Widget _buildResultCard() {
    final res = _result!;
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: AppColors.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Extracted ${res.totalImages} ${_format.toUpperCase()} Image${res.totalImages == 1 ? "" : "s"}',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: AppColors.textColor(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (res.zipFile != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceMutedColor(context),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.folder_zip_outlined,
                    size: 20,
                    color: AppColors.forestGreen,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      res.zipFile!.path.split(RegExp(r'[\\/]')).last,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textColor(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.forestGreen,
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () {
                      SharePlus.instance.share(
                        ShareParams(
                          files: [XFile(res.zipFile!.path)],
                          text: 'Sharing converted image archive from JM Doxs',
                        ),
                      );
                    },
                    icon: const Icon(Icons.share_outlined, size: 16),
                    label: const Text(
                      'Share ZIP',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (res.imageFiles.isNotEmpty) ...[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.forestGreen,
                  side: const BorderSide(color: AppColors.borderStrong),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  final xFiles = res.imageFiles
                      .map((f) => XFile(f.path))
                      .toList();
                  SharePlus.instance.share(
                    ShareParams(
                      files: xFiles,
                      text:
                          'Sharing ${res.totalImages} converted ${_format.toUpperCase()} images from JM Doxs',
                    ),
                  );
                },
                icon: const Icon(Icons.share_outlined, size: 18),
                label: Text(
                  'Share All ${res.totalImages} Images',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
