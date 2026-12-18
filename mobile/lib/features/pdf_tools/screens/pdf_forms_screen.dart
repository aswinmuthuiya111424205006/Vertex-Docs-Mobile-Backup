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

enum _PdfFormScreenMode { fill, designer }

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

  _PdfFormScreenMode _mode = _PdfFormScreenMode.fill;
  int _designerPage = 1;

  final List<PdfFormFieldModel> _fields = [];
  final List<PdfFormFieldModel> _newFields = [];
  final Map<String, TextEditingController> _textControllers = {};
  final Map<String, dynamic> _formValues = {};
  bool _flatten = false;

  bool _isLoadingFields = false;
  bool _isProcessing = false;
  String _processingStep = 'Inspecting interactive form fields...';
  double _processingProgress = 0.0;
  String? _errorMessage;

  List<PdfFormFieldModel> get _allFields => [..._fields, ..._newFields];

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _selectedFile = widget.initialFile;
      _fileName = widget.initialFileName ?? 'Document.pdf';
      _sourceLabel = 'Local Vault';
      _isLoadingFields = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.initialFile != null) {
          _loadFile(
            widget.initialFile!,
            widget.initialFileName ?? 'Document.pdf',
            'Local Vault',
          );
        }
      });
    }
  }

  @override
  void dispose() {
    for (final c in _textControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool _isTextLikeType(PdfFormFieldType type) {
    return type == PdfFormFieldType.text ||
        type == PdfFormFieldType.multilineText ||
        type == PdfFormFieldType.date;
  }

  Future<void> _loadFile(File file, String name, String source) async {
    setState(() {
      _selectedFile = file;
      _fileName = name;
      _sourceLabel = source;
      _errorMessage = null;
      _fields.clear();
      _newFields.clear();
      _formValues.clear();
      _designerPage = 1;
      _mode = _PdfFormScreenMode.fill;
      for (final c in _textControllers.values) {
        c.dispose();
      }
      _textControllers.clear();
      _isLoadingFields = true;
    });

    final size = file.existsSync() ? file.lengthSync() : await file.length();
    final pages = await LocalPdfService.getPageCount(file);

    try {
      final inspectResult = await LocalPdfService.inspectFormFields(file);
      if (mounted) {
        setState(() {
          _fileSize = size;
          _pageCount = pages > 0 ? pages : 1;
          _fields.addAll(inspectResult.fields);
          for (final f in inspectResult.fields) {
            _formValues[f.name] = f.value;
            if (_isTextLikeType(f.type)) {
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

  void _addDesignerField(PdfFormFieldType type) {
    final prefix = switch (type) {
      PdfFormFieldType.text => 'text_field',
      PdfFormFieldType.multilineText => 'multiline_field',
      PdfFormFieldType.checkbox => 'checkbox_field',
      PdfFormFieldType.dropdown => 'dropdown_field',
      PdfFormFieldType.date => 'date_field',
      PdfFormFieldType.signature => 'signature_field',
      _ => 'form_field',
    };

    int nextNum = 1;
    final existingNames = _allFields.map((e) => e.name).toSet();
    while (existingNames.contains('${prefix}_$nextNum')) {
      nextNum++;
    }
    final fieldName = '${prefix}_$nextNum';

    final fieldsOnPage =
        _allFields.where((f) => f.pageNumber == _designerPage).length;
    final yOffset = (80.0 + (fieldsOnPage * 48.0)).clamp(60.0, 720.0);
    final width = type == PdfFormFieldType.checkbox ? 24.0 : 220.0;
    final height = switch (type) {
      PdfFormFieldType.multilineText => 64.0,
      PdfFormFieldType.checkbox => 24.0,
      PdfFormFieldType.signature => 54.0,
      _ => 28.0,
    };

    final dynamic defaultVal = switch (type) {
      PdfFormFieldType.checkbox => false,
      PdfFormFieldType.dropdown => 'Option 1',
      PdfFormFieldType.date => DateTime.now().toIso8601String().split('T').first,
      _ => '',
    };

    final newField = PdfFormFieldModel(
      name: fieldName,
      type: type,
      value: defaultVal,
      options: type == PdfFormFieldType.dropdown
          ? ['Option 1', 'Option 2', 'Option 3']
          : null,
      pageNumber: _designerPage,
      bounds: Rect.fromLTWH(60, yOffset, width, height),
      isNewlyAdded: true,
    );

    setState(() {
      _newFields.add(newField);
      _formValues[fieldName] = defaultVal;
      if (_isTextLikeType(type)) {
        _textControllers[fieldName] = TextEditingController(
          text: defaultVal?.toString() ?? '',
        );
      }
    });
  }

  void _removeNewField(int newIndex) {
    final target = _newFields[newIndex];
    setState(() {
      _newFields.removeAt(newIndex);
      _formValues.remove(target.name);
      _textControllers.remove(target.name)?.dispose();
    });
  }

  void _renameNewField(int newIndex, String updatedName) {
    final clean = updatedName.trim();
    if (clean.isEmpty) return;
    final old = _newFields[newIndex];
    if (clean == old.name) return;
    if (_allFields.any((f) => f.name == clean)) return;

    setState(() {
      _newFields[newIndex] = old.copyWith(name: clean);
      final oldVal = _formValues.remove(old.name);
      _formValues[clean] = oldVal;
      final ctrl = _textControllers.remove(old.name);
      if (ctrl != null) {
        _textControllers[clean] = ctrl;
      }
    });
  }

  Future<void> _editFieldPropertiesDialog(int newIndex) async {
    final field = _newFields[newIndex];
    final nameCtrl = TextEditingController(text: field.name);
    final rect = field.bounds ?? const Rect.fromLTWH(60, 100, 200, 28);
    final xCtrl = TextEditingController(text: rect.left.toStringAsFixed(0));
    final yCtrl = TextEditingController(text: rect.top.toStringAsFixed(0));
    final wCtrl = TextEditingController(text: rect.width.toStringAsFixed(0));
    final hCtrl = TextEditingController(text: rect.height.toStringAsFixed(0));
    final optsCtrl = TextEditingController(
      text: (field.options ?? ['Option 1', 'Option 2', 'Option 3']).join(', '),
    );
    int pageNum = field.pageNumber;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text('Edit "${field.name}"'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Field Name'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: xCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'X (pt)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: yCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Y (pt)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: wCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Width'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: hCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Height'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: pageNum.clamp(1, _pageCount > 0 ? _pageCount : 1),
                  decoration: const InputDecoration(labelText: 'Target Page'),
                  items: List.generate(
                    _pageCount > 0 ? _pageCount : 1,
                    (i) => DropdownMenuItem(
                      value: i + 1,
                      child: Text('Page ${i + 1}'),
                    ),
                  ),
                  onChanged: (v) {
                    if (v != null) setDlgState(() => pageNum = v);
                  },
                ),
                if (field.type == PdfFormFieldType.dropdown) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: optsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Dropdown Options (comma-separated)',
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                _renameNewField(newIndex, nameCtrl.text);
                final updated = _newFields[newIndex];
                final parsedRect = Rect.fromLTWH(
                  double.tryParse(xCtrl.text) ?? rect.left,
                  double.tryParse(yCtrl.text) ?? rect.top,
                  double.tryParse(wCtrl.text) ?? rect.width,
                  double.tryParse(hCtrl.text) ?? rect.height,
                );
                final parsedOpts = field.type == PdfFormFieldType.dropdown
                    ? optsCtrl.text
                          .split(',')
                          .map((e) => e.trim())
                          .where((e) => e.isNotEmpty)
                          .toList()
                    : updated.options;
                setState(() {
                  _newFields[newIndex] = updated.copyWith(
                    pageNumber: pageNum,
                    bounds: parsedRect,
                    options: parsedOpts,
                  );
                });
                Navigator.pop(ctx);
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    xCtrl.dispose();
    yCtrl.dispose();
    wCtrl.dispose();
    hCtrl.dispose();
    optsCtrl.dispose();
  }

  Future<void> _executeFillForm() async {
    if (_selectedFile == null) return;

    // Collect values from text controllers
    for (final entry in _textControllers.entries) {
      _formValues[entry.key] = entry.value.text;
    }

    setState(() {
      _isProcessing = true;
      _processingStep = _newFields.isNotEmpty
          ? 'Embedding ${_newFields.length} new fields & saving form...'
          : 'Populating ${_fields.length} form field values...';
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
        newFields: _newFields,
        flatten: _flatten,
        outputTitle: _newFields.isNotEmpty
            ? '${_fileName?.replaceAll('.pdf', '')}_Form'
            : '${_fileName?.replaceAll('.pdf', '')}_Filled',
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
            : 'Interactive form fields and values saved; fields remain editable.',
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
    final totalFieldsCount = _allFields.length;
    final hasAnyFields = totalFieldsCount > 0;

    return Scaffold(
      backgroundColor: AppColors.backgroundColor(context),
      appBar: const ToolAppBar(
        title: 'PDF Forms',
        subtitle: 'Design, fill, complete, and flatten interactive AcroForms',
      ),
      bottomNavigationBar: (_selectedFile != null &&
              (_mode == _PdfFormScreenMode.designer || hasAnyFields))
          ? FixedBottomActionBar(
              label: _mode == _PdfFormScreenMode.designer
                  ? 'Save Form & Fields'
                  : 'Save Completed Form',
              icon: Icons.check_circle_rounded,
              onPressed: (hasAnyFields && !_isProcessing)
                  ? _executeFillForm
                  : null,
              isLoading: _isProcessing,
              summaryText:
                  '$_pageCount pages • $totalFieldsCount field${totalFieldsCount == 1 ? '' : 's'} • ${_flatten ? "Flattened" : "Interactive"}',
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
                    title: 'Fill & Design PDF Forms',
                    subtitle:
                        'Auto-detect interactive AcroForm fields or design new text, checkbox, dropdown, date, and signature fields on any PDF.',
                    primaryButtonLabel: 'Select PDF Form to Fill',
                    onSelectPressed: _pickFile,
                    highlightPills: const [
                      'AcroForm Auto-Detection',
                      'Visual Form Designer',
                      'Flatten to Non-Editable',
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
                  const SizedBox(height: 12),
                  _buildModeToggleBar(),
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
                          const SizedBox(height: 16),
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
                  else if (_mode == _PdfFormScreenMode.designer) ...[
                    _buildDesignerWorkspace(),
                    const SizedBox(height: 16),
                    _buildFlattenOptionCard(),
                  ] else if (!hasAnyFields)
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
                          value: '$totalFieldsCount',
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

  Widget _buildModeToggleBar() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.surfaceCardColor(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.borderColor(context)),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _mode = _PdfFormScreenMode.fill),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _mode == _PdfFormScreenMode.fill
                      ? AppColors.primary
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Center(
                  child: Text(
                    'Fill Form',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      color: _mode == _PdfFormScreenMode.fill
                          ? Colors.white
                          : AppColors.textColor(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _mode = _PdfFormScreenMode.designer),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: _mode == _PdfFormScreenMode.designer
                      ? AppColors.primary
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Center(
                  child: Text(
                    'Form Designer',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                      color: _mode == _PdfFormScreenMode.designer
                          ? Colors.white
                          : AppColors.textColor(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesignerWorkspace() {
    final safePageCount = _pageCount > 0 ? _pageCount : 1;
    final pageFields = _allFields
        .where((f) => f.pageNumber == _designerPage)
        .toList();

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
              Text(
                'Page $_designerPage of $safePageCount',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: AppColors.textColor(context),
                ),
              ),
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: _designerPage > 1
                        ? () => setState(() => _designerPage--)
                        : null,
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right_rounded),
                    onPressed: _designerPage < safePageCount
                        ? () => setState(() => _designerPage++)
                        : null,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Tap a field type to add it to Page $_designerPage:',
            style: TextStyle(
              fontSize: 12.5,
              color: AppColors.textSecondaryColor(context),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildPaletteChip(
                label: 'Text',
                icon: Icons.text_fields_rounded,
                onTap: () => _addDesignerField(PdfFormFieldType.text),
              ),
              _buildPaletteChip(
                label: 'Multiline',
                icon: Icons.notes_rounded,
                onTap: () => _addDesignerField(PdfFormFieldType.multilineText),
              ),
              _buildPaletteChip(
                label: 'Checkbox',
                icon: Icons.check_box_rounded,
                onTap: () => _addDesignerField(PdfFormFieldType.checkbox),
              ),
              _buildPaletteChip(
                label: 'Dropdown',
                icon: Icons.arrow_drop_down_circle_rounded,
                onTap: () => _addDesignerField(PdfFormFieldType.dropdown),
              ),
              _buildPaletteChip(
                label: 'Date',
                icon: Icons.calendar_today_rounded,
                onTap: () => _addDesignerField(PdfFormFieldType.date),
              ),
              _buildPaletteChip(
                label: 'Signature',
                icon: Icons.draw_rounded,
                onTap: () => _addDesignerField(PdfFormFieldType.signature),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 8),
          Text(
            'Designed Fields on Page $_designerPage (${pageFields.length})',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13.5,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 8),
          if (pageFields.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No fields on this page yet. Tap any field type above to add one.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondaryColor(context),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: pageFields.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (ctx, i) {
                final f = pageFields[i];
                final newIdx = _newFields.indexOf(f);
                final b = f.bounds;
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.backgroundColor(context),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.borderColor(context)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              f.name,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                                color: AppColors.textColor(context),
                              ),
                            ),
                            Text(
                              '${f.type.name} • Page ${f.pageNumber}'
                              '${b != null ? ' • (${b.left.toInt()}, ${b.top.toInt()}) ${b.width.toInt()}×${b.height.toInt()}' : ''}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textSecondaryColor(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (newIdx >= 0) ...[
                        IconButton(
                          icon: const Icon(Icons.edit_rounded, size: 18),
                          tooltip: 'Edit field properties',
                          onPressed: () => _editFieldPropertiesDialog(newIdx),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: AppColors.error,
                          ),
                          tooltip: 'Remove field',
                          onPressed: () => _removeNewField(newIdx),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildPaletteChip({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return ActionChip(
      avatar: Icon(icon, size: 16, color: AppColors.primary),
      label: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 12.5,
          color: AppColors.textColor(context),
        ),
      ),
      backgroundColor: AppColors.lightPurple.withValues(alpha: 0.45),
      side: BorderSide(color: AppColors.primary.withValues(alpha: 0.3)),
      onPressed: onTap,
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
          const SizedBox(height: 12),
          Text(
            'No Interactive Form Fields Found',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15,
              color: AppColors.textColor(context),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'This PDF does not contain AcroForm interactive form fields yet. You can create new fillable fields using Form Designer or choose another form.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: AppColors.textSecondaryColor(context),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: _pickFile,
                icon: const Icon(Icons.folder_open_rounded, size: 18),
                label: const Text('Fill Existing Form'),
              ),
              FilledButton.icon(
                onPressed: () =>
                    setState(() => _mode = _PdfFormScreenMode.designer),
                icon: const Icon(Icons.add_box_rounded, size: 18),
                label: const Text('Create New Form Fields'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFormFieldsList() {
    final fields = _allFields;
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
                  const SizedBox(width: 8),
                  Text(
                    'Form Fields to Complete',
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
                  '${fields.length} total',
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
            itemCount: fields.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (ctx, i) => _buildFieldInput(fields[i]),
          ),
        ],
      ),
    );
  }

  Widget _buildFieldInput(PdfFormFieldModel field) {
    switch (field.type) {
      case PdfFormFieldType.text:
      case PdfFormFieldType.date:
        return TextField(
          style: TextStyle(color: AppColors.textColor(context)),
          controller: _textControllers[field.name],
          decoration: InputDecoration(
            labelText: field.name,
            hintText: field.type == PdfFormFieldType.date
                ? 'YYYY-MM-DD'
                : null,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
        );

      case PdfFormFieldType.multilineText:
        return TextField(
          style: TextStyle(color: AppColors.textColor(context)),
          controller: _textControllers[field.name],
          maxLines: 3,
          minLines: 2,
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

      case PdfFormFieldType.signature:
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.borderColor(context)),
          ),
          child: Row(
            children: [
              const Icon(Icons.draw_rounded, size: 18, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${field.name} (Signature Placeholder • Page ${field.pageNumber})',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textColor(context),
                  ),
                ),
              ),
            ],
          ),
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
