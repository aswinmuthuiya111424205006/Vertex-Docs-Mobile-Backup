import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/operation_insight_card.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/processing_progress_overlay.dart';

class HtmlToPdfScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const HtmlToPdfScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<HtmlToPdfScreen> createState() => _HtmlToPdfScreenState();
}

class _HtmlToPdfScreenState extends State<HtmlToPdfScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _htmlInputController = TextEditingController(
    text: '<h1>Document Title</h1>\n<p>Enter your HTML code with headings, paragraphs, and styles here.</p>\n<ul>\n  <li>Standard Typography</li>\n  <li>Page Breaks Supported</li>\n</ul>',
  );

  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;

  String _pageSize = 'a4';
  String _orientation = 'portrait';
  bool _isProcessing = false;
  String _processingStep = 'Parsing HTML markup...';
  double _processingProgress = 0.0;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    if (widget.initialFile != null) {
      _loadFile(widget.initialFile!, widget.initialFileName ?? 'Page.html');
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _htmlInputController.dispose();
    super.dispose();
  }

  Future<void> _loadFile(File file, String name) async {
    final size = await file.length();
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _fileSize = size;
      _errorMessage = null;
    });
  }

  Future<void> _pickHtmlFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['html', 'htm'],
    );
    if (files.isNotEmpty && files.first.path != null) {
      final f = File(files.first.path!);
      await _loadFile(f, files.first.name);
    }
  }

  Future<void> _executeConversion() async {
    setState(() {
      _isProcessing = true;
      _processingStep = 'Sanitizing HTML markup and blocking SSRF...';
      _processingProgress = 0.3;
      _errorMessage = null;
    });

    try {
      final isCodeTab = _tabController.index == 1;
      final htmlContent = isCodeTab
          ? _htmlInputController.text
          : (_selectedFile != null ? await _selectedFile!.readAsString() : '');

      if (htmlContent.trim().isEmpty) {
        throw Exception('Please select an HTML file or enter HTML markup.');
      }

      final title = isCodeTab
          ? 'Web_Export'
          : (_fileName?.replaceAll(
                  RegExp(r'\.(html|htm)$', caseSensitive: false),
                  '',
                ) ??
                'Web_Document');

      setState(() {
        _processingStep = 'Rendering DOM elements to PDF page buffers...';
        _processingProgress = 0.7;
      });

      final result = await LocalPdfService.htmlToPdf(
        htmlContent,
        isRawHtml: true,
        pageSize: _pageSize,
        orientation: _orientation,
        outputTitle: title,
      );

      setState(() {
        _processingStep = 'Saving to Local Vault...';
        _processingProgress = 0.95;
      });

      if (mounted) {
        context.read<DocumentProvider>().addDocument(result.document);
        setState(() => _isProcessing = false);

        PdfSuccessResultSheet.show(
          context,
          document: result.document,
          pageCount: result.pageCount,
          toolTitle: 'HTML to PDF Converted',
          customNote:
              'Web markup rendered to PDF (${_pageSize.toUpperCase()}, $_orientation)',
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
      appBar: AppBar(
        backgroundColor: AppColors.darkNavy,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'HTML to PDF',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 18,
                color: Colors.white,
              ),
            ),
            SizedBox(height: 2),
            Text(
              'Convert web markup or HTML files to PDF',
              style: TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: AppColors.primary,
          indicatorWeight: 3,
          labelStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
          ),
          tabs: const [
            Tab(
              icon: Icon(Icons.upload_file_rounded, size: 18),
              text: 'Upload File',
            ),
            Tab(icon: Icon(Icons.code_rounded, size: 18), text: 'Raw HTML'),
          ],
        ),
      ),
      bottomNavigationBar: FixedBottomActionBar(
        label: 'Render HTML to PDF',
        icon: Icons.picture_as_pdf_rounded,
        onPressed: !_isProcessing ? _executeConversion : null,
        isLoading: _isProcessing,
        summaryText:
            '${_pageSize.toUpperCase()} • ${_orientation.toUpperCase()}',
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 240,
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      // Tab 1: Upload HTML file
                      if (_selectedFile == null)
                        _buildPickFileCard()
                      else
                        PdfFilePickerHeader(
                          file: _selectedFile!,
                          fileName: _fileName ?? 'Document.html',
                          fileSize: _fileSize,
                          pageCount: 1,
                          sourceLabel: 'HTML Document',
                          onChangeFile: _pickHtmlFile,
                        ),

                      // Tab 2: Raw HTML editor
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceCardColor(context),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppColors.borderColor(context),
                          ),
                          boxShadow: AppColors.subtleShadow,
                        ),
                        child: TextField(
                          controller: _htmlInputController,
                          maxLines: null,
                          expands: true,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                          ),
                          decoration: const InputDecoration(
                            hintText: 'Paste HTML code here...',
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                OperationInsightCard(
                  title: 'Page Layout Options',
                  metrics: [
                    InsightMetricItem(
                      icon: Icons.aspect_ratio_rounded,
                      label: 'Page Size',
                      value: _pageSize.toUpperCase(),
                    ),
                    InsightMetricItem(
                      icon: Icons.screen_rotation_rounded,
                      label: 'Orientation',
                      value: _orientation.toUpperCase(),
                    ),
                    const InsightMetricItem(
                      icon: Icons.security_rounded,
                      label: 'SSRF Defense',
                      value: 'Strict On-Device',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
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
                      Text(
                        'Page Rendering Options',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                          color: AppColors.textColor(context),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _pageSize,
                              decoration: InputDecoration(
                                labelText: 'Paper Size',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'a4',
                                  child: Text('A4 Standard'),
                                ),
                                DropdownMenuItem(
                                  value: 'letter',
                                  child: Text('US Letter'),
                                ),
                              ],
                              onChanged: (v) => setState(() => _pageSize = v!),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: _orientation,
                              decoration: InputDecoration(
                                labelText: 'Orientation',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: 'portrait',
                                  child: Text('Portrait'),
                                ),
                                DropdownMenuItem(
                                  value: 'landscape',
                                  child: Text('Landscape'),
                                ),
                              ],
                              onChanged: (v) =>
                                  setState(() => _orientation = v!),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (_errorMessage != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.error.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.error),
                    ),
                    child: Text(
                      _errorMessage!,
                      style: const TextStyle(
                        color: AppColors.error,
                        fontSize: 13,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Rendering HTML to PDF',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildPickFileCard() {
    return GestureDetector(
      onTap: _pickHtmlFile,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
        decoration: BoxDecoration(
          color: AppColors.surfaceCardColor(context),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.borderColor(context), width: 1.5),
          boxShadow: AppColors.subtleShadow,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.html_rounded,
                size: 32,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Select HTML File',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.textColor(context),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Tap to select a .html or .htm file',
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
