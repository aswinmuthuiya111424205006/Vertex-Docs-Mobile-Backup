import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/storage/local_storage_service.dart';
import '../../../core/theme/jm_editor_theme.dart';
import '../../documents/models/document_model.dart';
import '../../documents/models/document_permission_model.dart';
import '../../documents/providers/document_provider.dart';
import '../../documents/services/document_permission_service.dart';
import '../../documents/widgets/manage_access_sheet.dart';
import '../../office/screens/office_editor_screen.dart';
import '../models/spreadsheet_models.dart';
import '../services/spreadsheet_export_service.dart';
import '../services/spreadsheet_import_service.dart';
import '../services/spreadsheet_service.dart';
import '../widgets/spreadsheet_context_menu.dart';
import '../widgets/spreadsheet_formatting_toolbar.dart';
import '../widgets/spreadsheet_formula_bar.dart';
import '../widgets/spreadsheet_grid.dart';
import '../widgets/spreadsheet_sheet_tabs.dart';

/// Operating mode for [SpreadsheetEditorScreen].
enum SpreadsheetMode { view, edit }

/// Google Sheets / Excel mobile-style interactive spreadsheet viewer & editor
/// supporting separate View Mode, Edit Mode, and Owner/Editor/Viewer access control.
class SpreadsheetEditorScreen extends StatefulWidget {
  final File? file;
  final DocumentModel? document;
  final String? title;
  final bool embeddedInTab;
  final bool isExternalFile;
  final String? shareToken;
  final SpreadsheetMode initialMode;
  final ValueChanged<bool>? onUnsavedChanged;

  const SpreadsheetEditorScreen({
    super.key,
    this.file,
    this.document,
    this.title,
    this.embeddedInTab = false,
    this.isExternalFile = false,
    this.shareToken,
    this.initialMode = SpreadsheetMode.view,
    this.onUnsavedChanged,
  });

  @override
  State<SpreadsheetEditorScreen> createState() =>
      _SpreadsheetEditorScreenState();
}

class _SpreadsheetEditorScreenState extends State<SpreadsheetEditorScreen> {
  SpreadsheetService? _service;
  late SpreadsheetMode _mode;
  DocumentRole _currentRole = DocumentRole.owner;
  DocumentPermissionsInfo? _permissionsInfo;

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isLegacyXls = false;
  String? _error;
  late String _fileName;

  double _zoomScale = 1.0;
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  List<({int row, int col})> _searchMatches = const [];
  int _searchMatchIndex = 0;

  CellSelectionRange _selection = const CellSelectionRange.single(0, 0);
  bool _isInlineCellEditing = false;

  final TextEditingController _formulaController = TextEditingController();
  final FocusNode _formulaFocusNode = FocusNode();
  final TextEditingController _inlineCellController = TextEditingController();
  final FocusNode _inlineCellFocusNode = FocusNode();

  bool get _isExternal {
    if (widget.isExternalFile) return true;
    final id = widget.document?.id ?? '';
    return id.startsWith('ext_');
  }

  String? get _cloudDocumentId {
    if (_isExternal) return null;
    final id = widget.document?.id;
    if (id == null || id.isEmpty) return null;
    return id;
  }

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _fileName =
        widget.title ??
        widget.document?.fileName ??
        widget.file?.path.split(RegExp(r'[\\/]')).last ??
        'Untitled.xlsx';

    if (widget.document?.permissionRole != null) {
      _currentRole = DocumentRole.fromString(widget.document!.permissionRole);
    } else if (_isExternal || widget.document == null) {
      _currentRole = DocumentRole.owner;
    }

    _loadWorkbookAndPermissions();
  }

  @override
  void dispose() {
    _service?.removeListener(_onServiceChanged);
    _service?.dispose();
    _searchController.dispose();
    _formulaController.dispose();
    _formulaFocusNode.dispose();
    _inlineCellController.dispose();
    _inlineCellFocusNode.dispose();
    super.dispose();
  }

  void _onServiceChanged() {
    if (!mounted) return;
    widget.onUnsavedChanged?.call(_service?.hasUnsavedChanges ?? false);
    _syncFormulaBarFromSelection();
    setState(() {});
  }

  Future<void> _loadWorkbookAndPermissions() async {
    setState(() {
      _isLoading = true;
      _error = null;
      _isLegacyXls = false;
    });

    try {
      // 1. Load backend permissions if this is a cloud-backed Vertex Docs document
      final cloudId = _cloudDocumentId;
      if (cloudId != null) {
        try {
          final info = await DocumentPermissionService.getPermissions(
            cloudId,
            shareToken: widget.shareToken,
          );
          _permissionsInfo = info;
          _currentRole = info.currentUserRole;
        } catch (_) {
          // Offline fallback: retain permissionRole from DocumentModel if present
        }
      }

      if (_currentRole == DocumentRole.none) {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _error = 'Access denied. You do not have permission to view this spreadsheet.';
          });
        }
        return;
      }

      // Enforce View Mode if user lacks edit rights
      if (!_currentRole.canEdit) {
        _mode = SpreadsheetMode.view;
      }

      // 2. Load workbook bytes
      SpreadsheetWorkbook wb;
      if (widget.file != null && await widget.file!.exists()) {
        final bytes = await widget.file!.readAsBytes();
        final name = _fileName;
        wb = await compute(
          (args) => SpreadsheetImportService.importBytes(
            args.bytes,
            fileName: args.name,
          ),
          (bytes: bytes, name: name),
        );
      } else {
        wb = SpreadsheetWorkbook(
          fileName: _fileName,
          sourceFormat: 'xlsx',
          sheets: [SpreadsheetSheet(name: 'Sheet1', sheetId: 1)],
        );
      }

      _service?.removeListener(_onServiceChanged);
      _service?.dispose();
      _service = SpreadsheetService(workbook: wb)
        ..addListener(_onServiceChanged);
      _syncFormulaBarFromSelection();
      if (mounted) {
        setState(() => _isLoading = false);
      }
    } on LegacyXlsUnsupportedException catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isLegacyXls = true;
          _error = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = 'Unable to open spreadsheet: $e';
        });
      }
    }
  }

  void _enterEditMode() {
    if (!_currentRole.canEdit) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Access Denied: You have Viewer permission only and cannot edit this spreadsheet.',
          ),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    setState(() {
      _mode = SpreadsheetMode.edit;
      _isSearching = false;
    });
  }

  void _exitEditMode() {
    if (_isInlineCellEditing) {
      _commitInlineCellEdit();
    }
    _formulaFocusNode.unfocus();
    setState(() => _mode = SpreadsheetMode.view);
  }

  void _syncFormulaBarFromSelection() {
    final svc = _service;
    if (svc == null) return;
    final cell = svc.activeSheet.cellAt(
      _selection.anchorRow,
      _selection.anchorCol,
    );
    final text = cell?.formulaBarText ?? '';
    if (_formulaController.text != text && !_formulaFocusNode.hasFocus) {
      _formulaController.text = text;
    }
  }

  void _onSelectionChanged(CellSelectionRange next) {
    if (_isInlineCellEditing) {
      _commitInlineCellEdit();
    }
    setState(() {
      _selection = next;
    });
    _syncFormulaBarFromSelection();
  }

  void _startInlineCellEdit(int row, int col) {
    if (_mode == SpreadsheetMode.view || !_currentRole.canEdit) return;
    final svc = _service;
    if (svc == null) return;
    final cell = svc.activeSheet.cellAt(row, col);
    final text = cell?.formulaBarText ?? '';
    setState(() {
      _selection = CellSelectionRange.single(row, col);
      _isInlineCellEditing = true;
      _inlineCellController.text = text;
      _inlineCellController.selection = TextSelection.collapsed(
        offset: text.length,
      );
      _formulaController.text = text;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inlineCellFocusNode.requestFocus();
    });
  }

  void _commitInlineCellEdit({String? overrideText}) {
    final svc = _service;
    if (svc == null || !_isInlineCellEditing) return;
    final val = overrideText ?? _inlineCellController.text;
    svc.setCellInput(_selection.anchorRow, _selection.anchorCol, val);
    _inlineCellFocusNode.unfocus();
    setState(() {
      _isInlineCellEditing = false;
    });
  }

  void _onInlineSubmitted(String val) {
    _commitInlineCellEdit(overrideText: val);
    final nextRow = (_selection.anchorRow + 1).clamp(
      0,
      (_service?.activeSheet.virtualRowCount ?? 100) - 1,
    );
    _onSelectionChanged(
      CellSelectionRange.single(nextRow, _selection.anchorCol),
    );
  }

  void _onTabNext() {
    _commitInlineCellEdit();
    final nextCol = (_selection.anchorCol + 1).clamp(
      0,
      (_service?.activeSheet.virtualColCount ?? 26) - 1,
    );
    _onSelectionChanged(
      CellSelectionRange.single(_selection.anchorRow, nextCol),
    );
  }

  void _onFormulaSubmitted(String val) {
    if (_mode == SpreadsheetMode.view || !_currentRole.canEdit) return;
    final svc = _service;
    if (svc == null) return;
    svc.setCellInput(_selection.anchorRow, _selection.anchorCol, val);
    _formulaFocusNode.unfocus();
    final nextRow = (_selection.anchorRow + 1).clamp(
      0,
      svc.activeSheet.virtualRowCount - 1,
    );
    _onSelectionChanged(
      CellSelectionRange.single(nextRow, _selection.anchorCol),
    );
  }

  Future<void> _copyActiveCellToClipboard() async {
    final cell = _service?.activeSheet.cellAt(
      _selection.anchorRow,
      _selection.anchorCol,
    );
    final text = cell?.displayText ?? '';
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Copied ${_selection.referenceLabel} to clipboard'),
          duration: const Duration(seconds: 1),
        ),
      );
    }
  }

  void _runSearch(String query) {
    final svc = _service;
    if (svc == null) return;
    final q = query.trim().toLowerCase();
    if (q.isEmpty) {
      setState(() {
        _searchMatches = const [];
        _searchMatchIndex = 0;
      });
      return;
    }
    final matches = <({int row, int col})>[];
    for (final entry in svc.activeSheet.cells.entries) {
      final disp = entry.value.displayText.toLowerCase();
      final form = (entry.value.formula ?? '').toLowerCase();
      if (disp.contains(q) || form.contains(q)) {
        final parts = entry.key.split(':');
        if (parts.length == 2) {
          final r = int.tryParse(parts[0]);
          final c = int.tryParse(parts[1]);
          if (r != null && c != null) matches.add((row: r, col: c));
        }
      }
    }
    matches.sort((a, b) {
      final rCmp = a.row.compareTo(b.row);
      return rCmp != 0 ? rCmp : a.col.compareTo(b.col);
    });
    setState(() {
      _searchMatches = matches;
      _searchMatchIndex = 0;
    });
    if (matches.isNotEmpty) {
      _onSelectionChanged(
        CellSelectionRange.single(matches.first.row, matches.first.col),
      );
    }
  }

  void _stepSearchMatch(int delta) {
    if (_searchMatches.isEmpty) return;
    final next = (_searchMatchIndex + delta) % _searchMatches.length;
    final resolved = next < 0 ? _searchMatches.length - 1 : next;
    setState(() => _searchMatchIndex = resolved);
    final m = _searchMatches[resolved];
    _onSelectionChanged(CellSelectionRange.single(m.row, m.col));
  }

  Future<void> _saveWorkbook({bool saveAs = false, bool asCsv = false}) async {
    final svc = _service;
    if (svc == null || _isSaving) return;

    if (!saveAs && !asCsv && !_currentRole.canEdit) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Access Denied: Viewers cannot save changes to the original file.',
          ),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_isInlineCellEditing) {
      _commitInlineCellEdit();
    }

    setState(() => _isSaving = true);
    try {
      File targetFile;
      if (!saveAs && !asCsv && widget.file != null && !_isExternal) {
        final origExt = widget.file!.path.toLowerCase();
        if (origExt.endsWith('.csv') && svc.workbook.sheets.length > 1) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'CSV supports only the active sheet without formatting. Use Save As (.xlsx) to keep all sheets.',
                ),
              ),
            );
          }
        }
        targetFile = widget.file!;
        await SpreadsheetExportService.saveToFile(
          svc.workbook,
          targetFile,
          asCsv: origExt.endsWith('.csv'),
        );

        // Sync back to Cloud Vault if this is a cloud-backed document
        final cloudId = _cloudDocumentId;
        if (cloudId != null) {
          try {
            await DocumentPermissionService.updateDocumentContent(
              documentId: cloudId,
              file: targetFile,
              shareToken: widget.shareToken,
            );
          } catch (_) {
            // Local file saved; cloud sync may fail if offline
          }
        }
      } else {
        final vaultDir = await LocalStorageService.getLocalVaultDirectory();
        final ext = asCsv ? 'csv' : 'xlsx';
        final base = _fileName.replaceFirst(
          RegExp(r'\.(xlsx|xls|csv)$', caseSensitive: false),
          '',
        );
        targetFile = LocalStorageService.resolveUniqueVaultFile(
          vaultDir,
          '$base.$ext',
        );
        await SpreadsheetExportService.saveToFile(
          svc.workbook,
          targetFile,
          asCsv: asCsv,
        );
      }

      svc.markSaved();
      if (mounted) {
        try {
          await context.read<DocumentProvider>().loadDocuments();
        } catch (_) {}
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Saved ${targetFile.path.split(RegExp(r'[\\/]')).last}',
            ),
            backgroundColor: JmEditorTheme.forestGreen,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Save failed: $e'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _openManageAccess() async {
    final cloudId = _cloudDocumentId;
    if (cloudId == null) {
      final importNow = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Save to Vertex Docs to Share'),
          content: const Text(
            'This file has not been saved to Vertex Docs Cloud Vault yet. Save a copy to Vertex Docs first to initialize ownership and manage sharing permissions.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: JmEditorTheme.forestGreen,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save to Vertex Docs'),
            ),
          ],
        ),
      );
      if (importNow == true) {
        await _saveWorkbook(saveAs: true);
      }
      return;
    }

    await ManageAccessSheet.show(
      context,
      documentId: cloudId,
      fileName: _fileName,
      initialInfo: _permissionsInfo,
      onPermissionsUpdated: (updated) {
        if (mounted) {
          setState(() {
            _permissionsInfo = updated;
            _currentRole = updated.currentUserRole;
            if (!_currentRole.canEdit) {
              _mode = SpreadsheetMode.view;
            }
          });
        }
      },
    );
  }

  Future<void> _shareWorkbook() async {
    final svc = _service;
    if (svc == null) return;
    final tmpDir = await Directory.systemTemp.createTemp('vertex_sheet_share_');
    final base = _fileName.replaceFirst(
      RegExp(r'\.(xlsx|xls|csv)$', caseSensitive: false),
      '',
    );
    final outFile = File('${tmpDir.path}/$base.xlsx');
    await SpreadsheetExportService.saveToFile(svc.workbook, outFile);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(outFile.path)], text: _fileName),
    );
  }

  Future<void> _renameFileDialog() async {
    if (_mode == SpreadsheetMode.view) return;
    final ctrl = TextEditingController(text: _fileName);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Spreadsheet'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Filename.xlsx'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (res != null && res.isNotEmpty && mounted) {
      setState(() => _fileName = res);
    }
  }

  Future<void> _showFormulaPicker() async {
    const formulas = <({String fn, String template, String desc})>[
      (fn: 'SUM', template: '=SUM(A1:A10)', desc: 'Add values in range'),
      (fn: 'AVERAGE', template: '=AVERAGE(A1:A10)', desc: 'Average of range'),
      (fn: 'COUNT', template: '=COUNT(A1:A10)', desc: 'Count numeric cells'),
      (
        fn: 'COUNTA',
        template: '=COUNTA(A1:A10)',
        desc: 'Count non-empty cells',
      ),
      (fn: 'MAX', template: '=MAX(A1:A10)', desc: 'Maximum value'),
      (fn: 'MIN', template: '=MIN(A1:A10)', desc: 'Minimum value'),
      (
        fn: 'IF',
        template: '=IF(A1>50,"Pass","Fail")',
        desc: 'Conditional branch',
      ),
      (
        fn: 'CONCATENATE',
        template: '=CONCATENATE(A1," ",B1)',
        desc: 'Join text values',
      ),
      (
        fn: 'COUNTIF',
        template: '=COUNTIF(A1:A10,">10")',
        desc: 'Conditional count',
      ),
      (fn: 'SUMIF', template: '=SUMIF(A1:A10,">10")', desc: 'Conditional sum'),
    ];

    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Text(
                'Insert Formula (fx)',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            for (final f in formulas)
              ListTile(
                title: Text(
                  f.fn,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('${f.template}  •  ${f.desc}'),
                onTap: () => Navigator.of(ctx).pop(f.template),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      _formulaController.text = picked;
      _formulaController.selection = TextSelection.collapsed(
        offset: picked.length,
      );
      _formulaFocusNode.requestFocus();
    }
  }

  Future<void> _promptNumericDialog({
    required String title,
    required double initial,
    required ValueChanged<double> onApply,
  }) async {
    final ctrl = TextEditingController(text: initial.toInt().toString());
    final res = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(double.tryParse(ctrl.text)),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (res != null) onApply(res);
  }

  Future<void> _promptTextDialog({
    required String title,
    required String initial,
    required ValueChanged<String> onApply,
  }) async {
    final ctrl = TextEditingController(text: initial);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (res != null) onApply(res);
  }

  void _openColumnMenu(int col) {
    if (_mode == SpreadsheetMode.view) return;
    final svc = _service;
    if (svc == null) return;
    SpreadsheetContextMenu.showColumnMenu(
      context,
      col: col,
      onInsertLeft: () => svc.insertColumn(col),
      onDeleteCol: () => svc.deleteColumn(col),
      onResizeCol: () => _promptNumericDialog(
        title: 'Column ${SpreadsheetCoord.colIndexToLetters(col)} Width (px)',
        initial: svc.activeSheet.columnWidth(col),
        onApply: (w) => svc.resizeColumn(col, w),
      ),
      onHideCol: () => svc.toggleHideColumn(col),
      onUnhideAllCols: svc.unhideAllColumns,
      onFreezeUpToCol: () =>
          svc.setFrozenPanes(rows: svc.activeSheet.frozenRows, cols: col + 1),
      onSortAsc: () => svc.sortByColumn(col, ascending: true),
      onSortDesc: () => svc.sortByColumn(col, ascending: false),
      onFilterCol: () => _promptTextDialog(
        title: 'Filter Column ${SpreadsheetCoord.colIndexToLetters(col)}',
        initial: '',
        onApply: (q) => svc.filterByColumn(col, q),
      ),
    );
  }

  void _openRowMenu(int row) {
    if (_mode == SpreadsheetMode.view) return;
    final svc = _service;
    if (svc == null) return;
    SpreadsheetContextMenu.showRowMenu(
      context,
      row: row,
      onInsertAbove: () => svc.insertRow(row),
      onDeleteRow: () => svc.deleteRow(row),
      onResizeRow: () => _promptNumericDialog(
        title: 'Row ${row + 1} Height (px)',
        initial: svc.activeSheet.rowHeight(row),
        onApply: (h) => svc.resizeRow(row, h),
      ),
      onHideRow: () => svc.toggleHideRow(row),
      onUnhideAllRows: svc.unhideAllRows,
      onFreezeUpToRow: () =>
          svc.setFrozenPanes(rows: row + 1, cols: svc.activeSheet.frozenCols),
    );
  }

  @override
  Widget build(BuildContext context) {
    final svc = _service;
    final isViewMode = _mode == SpreadsheetMode.view;
    final activeStyle =
        svc?.activeSheet
            .cellAt(_selection.anchorRow, _selection.anchorCol)
            ?.style ??
        const SpreadsheetCellStyle();

    return Scaffold(
      backgroundColor: Colors.white,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopToolbar(svc, isViewMode),
            if (isViewMode && _isSearching) _buildSearchBar(),
            if (_isLoading)
              const Expanded(
                child: Center(
                  child: CircularProgressIndicator(
                    color: JmEditorTheme.forestGreen,
                  ),
                ),
              )
            else if (_error != null)
              Expanded(child: _buildErrorState())
            else if (svc != null) ...[
              Expanded(
                child: SpreadsheetGrid(
                  sheet: svc.activeSheet,
                  selection: _selection,
                  readOnly: isViewMode,
                  zoomScale: _zoomScale,
                  isInlineEditing: !isViewMode && _isInlineCellEditing,
                  inlineController: _inlineCellController,
                  inlineFocusNode: _inlineCellFocusNode,
                  onSelectionChanged: _onSelectionChanged,
                  onStartInlineEdit: _startInlineCellEdit,
                  onInlineChanged: (val) => _formulaController.text = val,
                  onInlineSubmitted: _onInlineSubmitted,
                  onTabNext: _onTabNext,
                  onResizeColumn: svc.resizeColumn,
                  onResizeRow: svc.resizeRow,
                  onColumnMenu: _openColumnMenu,
                  onRowMenu: _openRowMenu,
                ),
              ),
              SpreadsheetFormulaBar(
                cellRefLabel: _selection.referenceLabel,
                readOnly: isViewMode,
                controller: _formulaController,
                focusNode: _formulaFocusNode,
                onChanged: (val) {
                  if (!isViewMode && _isInlineCellEditing) {
                    _inlineCellController.text = val;
                  }
                },
                onSubmitted: _onFormulaSubmitted,
                onInsertFormulaTap: _showFormulaPicker,
                onCopyCell: _copyActiveCellToClipboard,
              ),
              if (!isViewMode)
                SpreadsheetFormattingToolbar(
                  activeStyle: activeStyle,
                  canMerge: !_selection.isSingleCell,
                  canPaste: svc.hasClipboard,
                  onToggleBold: () => svc.applyStyle(
                    _selection,
                    (s) => s.copyWith(bold: !s.bold),
                  ),
                  onToggleItalic: () => svc.applyStyle(
                    _selection,
                    (s) => s.copyWith(italic: !s.italic),
                  ),
                  onToggleUnderline: () => svc.applyStyle(
                    _selection,
                    (s) => s.copyWith(underline: !s.underline),
                  ),
                  onFontSizeChanged: (sz) => svc.applyStyle(
                    _selection,
                    (s) => s.copyWith(fontSize: sz),
                  ),
                  onFontColorChanged: (c) => svc.applyStyle(
                    _selection,
                    (s) => s.copyWith(fontColor: c),
                  ),
                  onBgColorChanged: (c) => svc.applyStyle(
                    _selection,
                    (s) => c == null
                        ? s.copyWith(clearBackgroundColor: true)
                        : s.copyWith(backgroundColor: c),
                  ),
                  onHAlignChanged: (a) =>
                      svc.applyStyle(_selection, (s) => s.copyWith(hAlign: a)),
                  onVAlignChanged: (a) =>
                      svc.applyStyle(_selection, (s) => s.copyWith(vAlign: a)),
                  onToggleWrap: () => svc.applyStyle(
                    _selection,
                    (s) => s.copyWith(wrapText: !s.wrapText),
                  ),
                  onToggleBorder: () => svc.applyStyle(
                    _selection,
                    (s) => s.copyWith(hasBorder: !s.hasBorder),
                  ),
                  onToggleMerge: () => svc.toggleMergeSelection(_selection),
                  onNumberFormatChanged: (nf) => svc.applyStyle(
                    _selection,
                    (s) => s.copyWith(numberFormat: nf),
                  ),
                  onCopy: () => svc.copySelection(_selection),
                  onCut: () => svc.cutSelection(_selection),
                  onPaste: () =>
                      svc.pasteAt(_selection.anchorRow, _selection.anchorCol),
                ),
              SpreadsheetSheetTabs(
                sheets: svc.workbook.sheets,
                activeIndex: svc.workbook.activeSheetIndex,
                readOnly: isViewMode,
                onSelectSheet: (idx) {
                  svc.switchSheet(idx);
                  _onSelectionChanged(const CellSelectionRange.single(0, 0));
                },
                onAddSheet: () => svc.addSheet(),
                onRenameSheet: (idx) => _promptTextDialog(
                  title: 'Rename Sheet',
                  initial: svc.workbook.sheets[idx].name,
                  onApply: (name) => svc.renameSheet(idx, name),
                ),
                onDuplicateSheet: svc.duplicateSheet,
                onDeleteSheet: svc.deleteSheet,
                onReorderSheet: svc.reorderSheet,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: const BoxDecoration(
        color: Color(0xFFF9FAFB),
        border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('sheet_search_field'),
              controller: _searchController,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Search cells...',
                isDense: true,
                border: InputBorder.none,
              ),
              onChanged: _runSearch,
            ),
          ),
          if (_searchMatches.isNotEmpty)
            Text(
              '${_searchMatchIndex + 1}/${_searchMatches.length}',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 18),
            onPressed: () => _stepSearchMatch(-1),
          ),
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
            onPressed: () => _stepSearchMatch(1),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: () => setState(() => _isSearching = false),
          ),
        ],
      ),
    );
  }

  Widget _buildTopToolbar(SpreadsheetService? svc, bool isViewMode) {
    final saved = !(svc?.hasUnsavedChanges ?? false);
    final statusText = isViewMode
        ? 'View Mode • ${_currentRole.displayLabel}'
        : _isSaving
        ? 'Saving...'
        : saved
        ? 'Editing • Saved'
        : 'Editing • Unsaved';

    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
      ),
      child: Row(
        children: [
          if (!widget.embeddedInTab)
            IconButton(
              icon: Icon(
                isViewMode ? Icons.arrow_back_rounded : Icons.check_rounded,
                size: 20,
                color: isViewMode ? Colors.black87 : JmEditorTheme.forestGreen,
              ),
              tooltip: isViewMode ? 'Back' : 'Done Editing',
              onPressed: () {
                if (!isViewMode) {
                  _exitEditMode();
                } else {
                  Navigator.of(context).pop();
                }
              },
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: JmEditorTheme.forestGreen,
              borderRadius: BorderRadius.circular(5),
            ),
            child: const Text(
              'SHEETS',
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                letterSpacing: 0.4,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: GestureDetector(
              onTap: _renameFileDialog,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF111827),
                    ),
                  ),
                  Text(
                    statusText,
                    key: const ValueKey('sheet_mode_status_label'),
                    style: TextStyle(
                      fontSize: 10,
                      color: isViewMode
                          ? Colors.black54
                          : saved
                          ? JmEditorTheme.emerald
                          : Colors.orange[700],
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isViewMode) ...[
            IconButton(
              key: const ValueKey('sheet_view_search_btn'),
              icon: const Icon(Icons.search_rounded, size: 19),
              tooltip: 'Search',
              onPressed: () => setState(() => _isSearching = !_isSearching),
            ),
            IconButton(
              key: const ValueKey('sheet_view_zoom_out_btn'),
              icon: const Icon(Icons.zoom_out_rounded, size: 19),
              tooltip: 'Zoom Out',
              onPressed: () => setState(
                () => _zoomScale = (_zoomScale - 0.15).clamp(0.7, 1.8),
              ),
            ),
            IconButton(
              key: const ValueKey('sheet_view_zoom_in_btn'),
              icon: const Icon(Icons.zoom_in_rounded, size: 19),
              tooltip: 'Zoom In',
              onPressed: () => setState(
                () => _zoomScale = (_zoomScale + 0.15).clamp(0.7, 1.8),
              ),
            ),
            IconButton(
              key: const ValueKey('sheet_share_btn'),
              icon: const Icon(
                Icons.person_add_alt_1_outlined,
                size: 19,
                color: JmEditorTheme.forestGreen,
              ),
              tooltip: 'Share / Manage Access',
              onPressed: _openManageAccess,
            ),
            TextButton.icon(
              key: const ValueKey('sheet_mode_edit_btn'),
              style: TextButton.styleFrom(
                foregroundColor: _currentRole.canEdit
                    ? JmEditorTheme.forestGreen
                    : Colors.black38,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
              ),
              icon: const Icon(Icons.edit_outlined, size: 17),
              label: const Text(
                'Edit',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              onPressed: _enterEditMode,
            ),
          ] else ...[
            IconButton(
              key: const ValueKey('sheet_undo_btn'),
              icon: const Icon(Icons.undo_rounded, size: 19),
              tooltip: 'Undo',
              onPressed: (svc?.canUndo ?? false) ? svc!.undo : null,
            ),
            IconButton(
              key: const ValueKey('sheet_redo_btn'),
              icon: const Icon(Icons.redo_rounded, size: 19),
              tooltip: 'Redo',
              onPressed: (svc?.canRedo ?? false) ? svc!.redo : null,
            ),
            PopupMenuButton<String>(
              key: const ValueKey('sheet_add_menu_btn'),
              icon: const Icon(Icons.add_rounded, size: 21),
              tooltip: 'Insert',
              onSelected: (v) {
                if (svc == null) return;
                switch (v) {
                  case 'row':
                    svc.insertRow(_selection.anchorRow);
                    break;
                  case 'col':
                    svc.insertColumn(_selection.anchorCol);
                    break;
                  case 'sheet':
                    svc.addSheet();
                    break;
                  case 'fx':
                    _showFormulaPicker();
                    break;
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'row', child: Text('Insert Row Above')),
                PopupMenuItem(value: 'col', child: Text('Insert Column Left')),
                PopupMenuItem(value: 'fx', child: Text('Insert Formula (fx)')),
                PopupMenuItem(value: 'sheet', child: Text('Add New Worksheet')),
              ],
            ),
            IconButton(
              key: const ValueKey('sheet_share_btn'),
              icon: const Icon(
                Icons.person_add_alt_1_outlined,
                size: 19,
                color: JmEditorTheme.forestGreen,
              ),
              tooltip: 'Share / Manage Access',
              onPressed: _openManageAccess,
            ),
            IconButton(
              key: const ValueKey('sheet_save_btn'),
              icon: const Icon(
                Icons.save_outlined,
                size: 20,
                color: JmEditorTheme.forestGreen,
              ),
              tooltip: 'Save',
              onPressed: _isSaving ? null : () => _saveWorkbook(),
            ),
          ],
          PopupMenuButton<String>(
            key: const ValueKey('sheet_more_btn'),
            icon: const Icon(Icons.more_vert_rounded, size: 20),
            onSelected: (v) {
              if (v == 'save_as') _saveWorkbook(saveAs: true);
              if (v == 'export_csv') _saveWorkbook(saveAs: true, asCsv: true);
              if (v == 'share_file') _shareWorkbook();
              if (v == 'manage_access') _openManageAccess();
              if (v == 'sort_asc' && !isViewMode) {
                svc?.sortByColumn(_selection.anchorCol, ascending: true);
              }
              if (v == 'sort_desc' && !isViewMode) {
                svc?.sortByColumn(_selection.anchorCol, ascending: false);
              }
              if (v == 'unfreeze' && !isViewMode) {
                svc?.setFrozenPanes(rows: 0, cols: 0);
              }
              if (v == 'clear_filter' && !isViewMode) {
                svc?.filterByColumn(_selection.anchorCol, null);
              }
              if (v == 'collabora' && widget.file != null) {
                final doc =
                    widget.document ??
                    DocumentModel(
                      id: 'sheet_${DateTime.now().microsecondsSinceEpoch}',
                      title: _fileName,
                      fileName: _fileName,
                      fileExtension: 'xlsx',
                      mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                      fileSizeBytes: widget.file!.existsSync()
                          ? widget.file!.lengthSync()
                          : 0,
                      storagePath: widget.file!.path,
                      createdAt: DateTime.now(),
                      updatedAt: DateTime.now(),
                    );
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        OfficeEditorScreen(document: doc, file: widget.file!),
                  ),
                );
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'manage_access',
                child: Text('Manage Access'),
              ),
              const PopupMenuItem(
                value: 'save_as',
                child: Text('Save As (.xlsx)'),
              ),
              const PopupMenuItem(
                value: 'export_csv',
                child: Text('Export as CSV'),
              ),
              const PopupMenuItem(
                value: 'share_file',
                child: Text('Share Workbook'),
              ),
              if (!isViewMode) ...const [
                PopupMenuDivider(),
                PopupMenuItem(
                  value: 'sort_asc',
                  child: Text('Sort Column A → Z'),
                ),
                PopupMenuItem(
                  value: 'sort_desc',
                  child: Text('Sort Column Z → A'),
                ),
                PopupMenuItem(
                  value: 'clear_filter',
                  child: Text('Clear Row Filter'),
                ),
                PopupMenuItem(
                  value: 'unfreeze',
                  child: Text('Unfreeze Rows/Cols'),
                ),
              ],
              const PopupMenuItem(
                value: 'collabora',
                child: Text('Open in Collabora Online'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _isLegacyXls
                  ? Icons.table_chart_outlined
                  : Icons.lock_outline_rounded,
              size: 48,
              color: JmEditorTheme.forestGreen,
            ),
            const SizedBox(height: 12),
            Text(
              _error ?? 'Unable to open file.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: Color(0xFF374151)),
            ),
            if (_isLegacyXls && widget.file != null) ...[
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: JmEditorTheme.forestGreen,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.cloud_outlined),
                label: const Text('Open in Collabora Online'),
                onPressed: () {
                  final doc =
                      widget.document ??
                      DocumentModel(
                        id: 'xls_${DateTime.now().microsecondsSinceEpoch}',
                        title: _fileName,
                        fileName: _fileName,
                        fileExtension: 'xls',
                        mimeType: 'application/vnd.ms-excel',
                        fileSizeBytes: widget.file!.existsSync()
                            ? widget.file!.lengthSync()
                            : 0,
                        storagePath: widget.file!.path,
                        createdAt: DateTime.now(),
                        updatedAt: DateTime.now(),
                      );
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute(
                      builder: (_) =>
                          OfficeEditorScreen(document: doc, file: widget.file!),
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
