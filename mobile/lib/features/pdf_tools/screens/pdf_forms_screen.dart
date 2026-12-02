import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_colors.dart';
import '../../documents/providers/document_provider.dart';
import '../services/local_pdf_service.dart';
import '../widgets/document_picker_hero_card.dart';
import '../widgets/fixed_bottom_action_bar.dart';
import '../widgets/local_vault_pdf_picker_modal.dart';
import '../widgets/operation_insight_card.dart';
import '../widgets/pdf_file_picker_header.dart';
import '../widgets/pdf_source_selection_sheet.dart';
import '../widgets/pdf_success_result_sheet.dart';
import '../widgets/processing_progress_overlay.dart';
import '../widgets/tool_app_bar.dart';

class PdfFormsScreen extends StatefulWidget {
  final File? initialFile;
  final String? initialFileName;

  const PdfFormsScreen({super.key, this.initialFile, this.initialFileName});

  @override
  State<PdfFormsScreen> createState() => _PdfFormsScreenState();
}

class _PdfFormsScreenState extends State<PdfFormsScreen> {
  File? _selectedFile;
  String? _fileName;
  int _fileSize = 0;
  int _pageCount = 0;
  String _sourceLabel = 'Phone Storage';

  final List<PdfFormFieldModel> _fields = [];
  final Map<String, TextEditingController> _textControllers = {};
  final Map<String, dynamic> _formValues = {};
  bool _flatten = false;

  bool _isLoadingFields = false;
  bool _isProcessing = false;
  String _processingStep = 'Inspecting interactive form fields...';
  double _processingProgress = 0.0;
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
  void dispose() {
    for (final c in _textControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
      _fields.clear();
      _formValues.clear();
      for (final c in _textControllers.values) {
        c.dispose();
      }
      _textControllers.clear();
      _isLoadingFields = true;
    });

    final size = await file.length();
    final pages = await LocalPdfService.getPageCount(file);

    try {
      final inspectResult = await LocalPdfService.inspectFormFields(file);
      if (mounted) {
        setState(() {
          _fileSize = size;
          _pageCount = pages;
          _fields.addAll(inspectResult.fields);
          for (final f in inspectResult.fields) {
            _formValues[f.name] = f.value;
            if (f.type == PdfFormFieldType.text) {
              _textControllers[f.name] = TextEditingController(
                text: f.value?.toString() ?? '',
              );
            }
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () =>
              _errorMessage = 'Failed to inspect form fields: ${e.toString()}',
        );
      }
    } finally {
      if (mounted) setState(() => _isLoadingFields = false);
    }
  }

  Future<void> _pickFile() async {
    final choice = await PdfSourceSelectionSheet.show(
      context,
      title: 'Select PDF Document',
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

  Future<void> _executeFillForm() async {
    if (_selectedFile == null) return;

    // Collect values from text controllers
    for (final entry in _textControllers.entries) {
      _formValues[entry.key] = entry.value.text;
    }

    setState(() {
      _isProcessing = true;
      _processingStep = 'Populating ${_fields.length} form field values...';
      _processingProgress = 0.3;
      _errorMessage = null;
    });

    try {
      if (_flatten) {
        setState(() {
          _processingStep =
              'Flattening form into non-editable graphics stream...';
          _processingProgress = 0.7;
        });
      }

      final result = await LocalPdfService.fillPdfForm(
        file: _selectedFile!,
        fieldValues: _formValues,
        flatten: _flatten,
        outputTitle: '${_fileName?.replaceAll('.pdf', '')}_Filled',
      );

      setState(() {
        _processingStep = 'Saving to Local Vault...';
        _processingProgress = 0.95;
      });

      if (!mounted) return;
      context.read<DocumentProvider>().addDocument(result.document);

      await PdfSuccessResultSheet.show(
        context,
        document: result.document,
        pageCount: result.pageCount,
        toolTitle: 'Form Saved',
        customNote: _flatten
            ? 'Form values saved and flattened into permanent non-editable graphics.'
            : 'Interactive form values populated; form fields remain editable.',
      );
    } catch (e) {
      if (mounted) {
        setState(
          () => _errorMessage = e.toString().replaceAll('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: const ToolAppBar(
        title: 'PDF Forms',
        subtitle: 'Fill, complete, and flatten interactive AcroForms',
      ),
      bottomNavigationBar: (_selectedFile != null && _fields.isNotEmpty)
          ? FixedBottomActionBar(
              label: 'Save Completed Form',
              icon: Icons.check_circle_rounded,
              onPressed: !_isProcessing ? _executeFillForm : null,
              isLoading: _isProcessing,
              summaryText:
                  '$_pageCount pages • ${_fields.length} field${_fields.length == 1 ? '' : 's'} • ${_flatten ? "Flattened" : "Interactive"}',
            )
          : null,
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_selectedFile == null)
                  DocumentPickerHeroCard(
                    icon: Icons.assignment_turned_in_rounded,
                    title: 'Fill PDF Forms',
                    subtitle: 'Auto-detect interactive AcroForm fields, checkboxes, text boxes, and dropdown menus with one-touch flattening.',
                    primaryButtonLabel: 'Select PDF Form to Fill',
                    onSelectPressed: _pickFile,
                    highlightPills: const [
                      'AcroForm Auto-Detection',
                      'Flatten to Non-Editable',
                      '100% On-Device',
                    ],
                  ),
                if (_selectedFile != null) ...[
                  PdfFilePickerHeader(
                    file: _selectedFile!,
                    fileName: _fileName ?? 'Document.pdf',
                    fileSize: _fileSize,
                    pageCount: _pageCount,
                    sourceLabel: _sourceLabel,
                    onChangeFile: _pickFile,
                  ),
                  const SizedBox(height: 16),
                  if (_isLoadingFields)
                    Container(
                      padding: const EdgeInsets.all(32),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceCardColor(context),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.borderColor(context),
                        ),
                        boxShadow: AppColors.subtleShadow,
                      ),
                      child: Column(
                        children: [
                          CircularProgressIndicator(color: AppColors.primary),
                          SizedBox(height: 16),
                          Text(
                            'Inspecting AcroForm fields...',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondaryColor(context),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (_fields.isEmpty)
                    _buildNoFieldsNotice()
                  else ...[
                    OperationInsightCard(
                      title: 'Form Structure Profile',
                      metrics: [
                        InsightMetricItem(
                          icon: Icons.pages_rounded,
                          label: 'Total Pages',
                          value: '$_pageCount',
                        ),
                        InsightMetricItem(
                          icon: Icons.assignment_turned_in_rounded,
                          label: 'Fields Found',
                          value: '${_fields.length}',
                        ),
                        InsightMetricItem(
                          icon: Icons.layers_clear_rounded,
                          label: 'Flattening',
                          value: _flatten ? 'Enabled' : 'Disabled',
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _buildFormFieldsList(),
                    const SizedBox(height: 16),
                    _buildFlattenOptionCard(),
                  ],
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
              ],
            ),
          ),
          if (_isProcessing)
            ProcessingProgressOverlay(
              title: 'Saving Form',
              currentStep: _processingStep,
              progress: _processingProgress,
            ),
        ],
      ),
    );
  }

  Widget _buildNoFieldsNotice() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Column(
        children: [
          Icon(Icons.info_outline_rounded, color: AppColors.primary, size: 36),
          SizedBox(height: 12),
          Text(
            'No Interactive Form Fields Found',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15,
              color: AppColors.textColor(context),
            ),
          ),
          SizedBox(height: 6),
          Text(
            'This PDF does not contain AcroForm interactive form fields. You can add text, annotations, or stamps using the "Edit PDF" tool instead.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondaryColor(context),
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormFieldsList() {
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
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.dynamic_form_rounded,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Detected Form Fields',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                      color: AppColors.textColor(context),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.lightPurple,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${_fields.length} detected',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _fields.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (ctx, i) => _buildFieldInput(_fields[i]),
          ),
        ],
      ),
    );
  }

  Widget _buildFieldInput(PdfFormFieldModel field) {
    switch (field.type) {
      case PdfFormFieldType.text:
        return TextField(
          style: TextStyle(color: AppColors.textColor(context)),
          controller: _textControllers[field.name],
          decoration: InputDecoration(
            labelText: field.name,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
        );

      case PdfFormFieldType.checkbox:
        return Material(
          color: Colors.transparent,
          child: CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              field.name,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textColor(context),
              ),
            ),
            value: _formValues[field.name] == true,
            activeColor: AppColors.primary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(4),
            ),
            onChanged: (val) {
              setState(() => _formValues[field.name] = val ?? false);
            },
          ),
        );

      case PdfFormFieldType.dropdown:
        final options = field.options ?? [];
        final currentVal = _formValues[field.name]?.toString();
        final selectedVal = options.contains(currentVal)
            ? currentVal
            : (options.isNotEmpty ? options.first : null);

        return DropdownButtonFormField<String>(
          initialValue: selectedVal,
          decoration: InputDecoration(
            labelText: field.name,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
          items: options
              .map((opt) => DropdownMenuItem(value: opt, child: Text(opt)))
              .toList(),
          onChanged: (val) {
            if (val != null) setState(() => _formValues[field.name] = val);
          },
        );

      case PdfFormFieldType.radio:
        final options = field.options ?? [];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              field.name,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: AppColors.textColor(context),
              ),
            ),
            ...options.map((opt) {
              final isSelected = _formValues[field.name]?.toString() == opt;
              return InkWell(
                onTap: () => setState(() => _formValues[field.name] = opt),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 4,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isSelected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        size: 20,
                        color: isSelected
                            ? AppColors.primary
                            : AppColors.textSecondaryColor(context),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        opt,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        );

      default:
        return Text(
          '${field.name} (${field.type.name})',
          style: TextStyle(
            fontSize: 13,
            color: AppColors.textSecondaryColor(context),
          ),
        );
    }
  }

  Widget _buildFlattenOptionCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderColor(context)),
        boxShadow: AppColors.subtleShadow,
      ),
      child: Material(
        color: Colors.transparent,
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            'Flatten Form Fields',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14.5,
              color: AppColors.textColor(context),
            ),
          ),
          subtitle: Text(
            'Makes entered form values permanent and non-editable for official submission & archiving.',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
          value: _flatten,
          activeThumbColor: AppColors.primary,
          onChanged: (val) => setState(() => _flatten = val),
        ),
      ),
    );
  }
}
