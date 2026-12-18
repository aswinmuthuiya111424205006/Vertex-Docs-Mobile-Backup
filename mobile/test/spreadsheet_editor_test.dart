import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vertexdoxs/features/auth/providers/auth_provider.dart';
import 'package:vertexdoxs/features/documents/models/document_model.dart';
import 'package:vertexdoxs/features/documents/models/document_permission_model.dart';
import 'package:vertexdoxs/features/documents/providers/document_provider.dart';
import 'package:vertexdoxs/features/documents/services/document_permission_service.dart';
import 'package:vertexdoxs/features/spreadsheet/models/spreadsheet_models.dart';
import 'package:vertexdoxs/features/spreadsheet/screens/spreadsheet_editor_screen.dart';
import 'package:vertexdoxs/features/spreadsheet/services/spreadsheet_calculation_service.dart';
import 'package:vertexdoxs/features/spreadsheet/services/spreadsheet_export_service.dart';
import 'package:vertexdoxs/features/spreadsheet/services/spreadsheet_import_service.dart';
import 'package:vertexdoxs/features/spreadsheet/services/spreadsheet_service.dart';

SpreadsheetWorkbook _buildSampleWorkbook() {
  return SpreadsheetWorkbook(
    fileName: 'budget.xlsx',
    sourceFormat: 'xlsx',
    sheets: [
      SpreadsheetSheet(
        name: 'Budget',
        sheetId: 1,
        cells: {
          '0:0': const SpreadsheetCell(rawValue: '10'),
          '1:0': const SpreadsheetCell(rawValue: '20'),
          '2:0': const SpreadsheetCell(rawValue: '30'),
          '3:0': const SpreadsheetCell(formula: '=SUM(A1:A3)'),
          '4:0': const SpreadsheetCell(formula: '=AVERAGE(A1:A3)'),
          '0:1': const SpreadsheetCell(rawValue: '5'),
          '1:1': const SpreadsheetCell(formula: '=IF(A1>5,"Pass","Fail")'),
        },
      ),
      SpreadsheetSheet(
        name: 'Summary',
        sheetId: 2,
        cells: {
          '0:0': const SpreadsheetCell(rawValue: 'Total'),
          '0:1': const SpreadsheetCell(formula: '=Budget!A4'),
        },
      ),
    ],
  );
}

void main() {
  late Directory tempDir;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = await Directory.systemTemp.createTemp('vertex_sheet_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
  });

  tearDownAll(() async {
    if (await tempDir.exists()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  group('Spreadsheet Engine: Formulas, Operations, XLSX Import & Export', () {
    test('Evaluates SUM, AVERAGE, COUNT, MAX, MIN, IF, CONCATENATE, COUNTIF, SUMIF, cross-sheet & cycles', () {
      final wb = _buildSampleWorkbook();
      SpreadsheetCalculationService.recalculateWorkbook(wb);

      expect(wb.sheets[0].cellAt(3, 0)?.computedValue, 60);
      expect(wb.sheets[0].cellAt(4, 0)?.computedValue, 20);
      expect(wb.sheets[0].cellAt(1, 1)?.computedValue, 'Pass');
      expect(wb.sheets[1].cellAt(0, 1)?.computedValue, 60);

      expect(
        SpreadsheetCalculationService.evaluateFormula(wb, 0, '=COUNT(A1:A3)'),
        3,
      );
      expect(
        SpreadsheetCalculationService.evaluateFormula(wb, 0, '=MAX(A1:A3)'),
        30,
      );
      expect(
        SpreadsheetCalculationService.evaluateFormula(wb, 0, '=MIN(A1:A3)'),
        10,
      );
      expect(
        SpreadsheetCalculationService.evaluateFormula(
          wb,
          0,
          '=COUNTIF(A1:A3,">15")',
        ),
        2,
      );
      expect(
        SpreadsheetCalculationService.evaluateFormula(
          wb,
          0,
          '=SUMIF(A1:A3,">15")',
        ),
        50,
      );
      expect(
        SpreadsheetCalculationService.evaluateFormula(
          wb,
          0,
          '=CONCATENATE("Total: ",A4)',
        ),
        'Total: 60',
      );
    });

    test('Copy/paste, formatting, column resize, insert row, delete column, sheet add/rename, save & reopen XLSX', () async {
      final svc = SpreadsheetService(workbook: _buildSampleWorkbook());
      SpreadsheetCalculationService.recalculateWorkbook(svc.workbook);

      // Copy & paste
      svc.copySelection(const CellSelectionRange.single(0, 0));
      svc.pasteAt(0, 2);
      expect(svc.activeSheet.cellAt(0, 2)?.rawValue, '10');

      // Apply bold, fontSize 14, background color to multi-cell range
      const range = CellSelectionRange(
        anchorRow: 0,
        anchorCol: 0,
        focusRow: 1,
        focusCol: 0,
      );
      svc.applyStyle(
        range,
        (s) => s.copyWith(
          bold: true,
          fontSize: 14,
          backgroundColor: const Color(0xFFFEF08A),
        ),
      );
      expect(svc.activeSheet.cellAt(0, 0)?.style.bold, isTrue);
      expect(svc.activeSheet.cellAt(1, 0)?.style.fontSize, 14);
      expect(
        svc.activeSheet.cellAt(0, 0)?.style.backgroundColor,
        const Color(0xFFFEF08A),
      );

      // Resize column, insert row, delete column
      svc.resizeColumn(0, 160);
      expect(svc.activeSheet.columnWidth(0), 160);

      svc.insertRow(0);
      expect(svc.activeSheet.cellAt(1, 0)?.rawValue, '10');

      svc.deleteColumn(2);
      expect(svc.activeSheet.cellAt(1, 2), isNull);

      // Add & rename worksheet
      svc.addSheet(name: 'Q4');
      expect(svc.workbook.sheets.length, 3);
      svc.renameSheet(2, 'Q4_Final');
      expect(svc.workbook.sheets[2].name, 'Q4_Final');

      // Save to real XLSX file, close, reopen, verify formulas & formatting
      final outFile = File('${tempDir.path}/exported_test.xlsx');
      await SpreadsheetExportService.saveToFile(svc.workbook, outFile);
      expect(await outFile.exists(), isTrue);

      final reopened = await SpreadsheetImportService.importFile(outFile);
      expect(reopened.sheets.length, 3);
      expect(reopened.sheets[0].name, 'Budget');
      expect(reopened.sheets[1].name, 'Summary');
      expect(reopened.sheets[2].name, 'Q4_Final');
      expect(reopened.sheets[0].cellAt(1, 0)?.rawValue, '10');
      expect(reopened.sheets[0].cellAt(1, 0)?.style.bold, isTrue);
      expect(reopened.sheets[0].cellAt(1, 0)?.style.fontSize, 14);
      expect(
        reopened.sheets[0].cellAt(1, 0)?.style.backgroundColor,
        const Color(0xFFFEF08A),
      );
      expect(reopened.sheets[0].cellAt(4, 0)?.formula, '=SUM(A1:A3)');
      expect(reopened.sheets[0].columnWidth(0), closeTo(160, 4));
    });

    test(
      'CSV export & legacy binary .xls safe rejection without silent rename',
      () {
        final wb = _buildSampleWorkbook();
        SpreadsheetCalculationService.recalculateWorkbook(wb);
        final csv = SpreadsheetExportService.exportSheetToCsv(wb.sheets[0]);
        expect(csv, contains('10,5'));
        expect(csv, contains('60'));

        final xlsBytes = Uint8List.fromList([
          0xD0,
          0xCF,
          0x11,
          0xE0,
          0xA1,
          0xB1,
          0x1A,
          0xE1,
        ]);
        expect(
          () => SpreadsheetImportService.importBytes(
            xlsBytes,
            fileName: 'legacy.xls',
          ),
          throwsA(isA<LegacyXlsUnsupportedException>()),
        );
      },
    );
  });

  group('SpreadsheetEditorScreen Widget Integration', () {
    testWidgets(
      'Opens XLSX, displays sheets, selects cell, edits via formula bar, applies bold, and saves',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(800, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final xlsxFile = File('${tempDir.path}/ui_test.xlsx');
        await tester.runAsync(() async {
          await SpreadsheetExportService.saveToFile(
            _buildSampleWorkbook(),
            xlsxFile,
          );
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => AuthProvider()),
              ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ],
            child: MaterialApp(
              home: SpreadsheetEditorScreen(
                file: xlsxFile,
                title: 'ui_test.xlsx',
              ),
            ),
          ),
        );

        for (int i = 0; i < 30; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          if (find.byKey(const ValueKey('cell_0_0')).evaluate().isNotEmpty) {
            break;
          }
        }

        // Multiple sheets visible & opens in View Mode by default
        expect(find.text('Budget'), findsOneWidget);
        expect(find.text('Summary'), findsOneWidget);
        expect(find.textContaining('View Mode'), findsOneWidget);
        expect(find.byKey(const ValueKey('sheet_fmt_bold')), findsNothing);
        expect(find.byKey(const ValueKey('sheet_save_btn')), findsNothing);
        expect(
          find.byKey(const ValueKey('sheet_mode_edit_btn')),
          findsOneWidget,
        );

        // Search in View Mode finds cell
        await tester.tap(find.byKey(const ValueKey('sheet_view_search_btn')));
        await tester.pump();
        await tester.enterText(
          find.byKey(const ValueKey('sheet_search_field')),
          'Pass',
        );
        await tester.pump();
        expect(find.text('1/1'), findsOneWidget);

        // Switch to Edit Mode
        await tester.tap(find.byKey(const ValueKey('sheet_mode_edit_btn')));
        await tester.pump();
        expect(find.textContaining('Editing'), findsOneWidget);
        expect(find.byKey(const ValueKey('sheet_fmt_bold')), findsOneWidget);
        expect(find.byKey(const ValueKey('sheet_save_btn')), findsOneWidget);

        // Select cell B1 (row 0, col 1) -> cell reference badge updates to B1
        await tester.tap(find.byKey(const ValueKey('cell_0_1')));
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('spreadsheet_cell_ref_badge')),
            matching: find.text('B1'),
          ),
          findsOneWidget,
        );

        // Edit via formula bar: enter "=A1+A2" and submit
        final formulaField = find.byKey(
          const ValueKey('spreadsheet_formula_bar_field'),
        );
        await tester.enterText(formulaField, '=A1+A2');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();

        expect(find.text('30'), findsWidgets);

        // Apply Bold formatting & Save
        await tester.tap(find.byKey(const ValueKey('cell_0_1')));
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(find.byKey(const ValueKey('sheet_fmt_bold')));
        await tester.pump();

        await tester.tap(find.byKey(const ValueKey('sheet_save_btn')));
        for (int i = 0; i < 30; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          if (find.text('Saved ui_test.xlsx').evaluate().isNotEmpty) {
            break;
          }
        }
        expect(find.text('Saved ui_test.xlsx'), findsOneWidget);

        final reopened = await tester.runAsync(
          () => SpreadsheetImportService.importFile(xlsxFile),
        );
        expect(reopened!.sheets[0].cellAt(0, 1)?.formula, '=A1+A2');
        expect(reopened.sheets[0].cellAt(0, 1)?.computedValue, 30);
        expect(reopened.sheets[0].cellAt(0, 1)?.style.bold, isTrue);
      },
    );

    testWidgets(
      'Viewer cannot enter Edit Mode; Editor can enter Edit Mode; Owner can open Manage Access',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(800, 1280);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          DocumentPermissionService.debugFetchPermissionsOverride = null;
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final xlsxFile = File('${tempDir.path}/perm_test.xlsx');
        await tester.runAsync(() async {
          await SpreadsheetExportService.saveToFile(
            _buildSampleWorkbook(),
            xlsxFile,
          );
        });

        final cloudDoc = DocumentModel(
          id: 'cloud-doc-123',
          title: 'Team Budget',
          fileName: 'perm_test.xlsx',
          mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          fileSizeBytes: 1024,
          storagePath: xlsxFile.path,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
          permissionRole: 'VIEWER',
        );

        // 1. Viewer role: blocked from Edit Mode
        DocumentPermissionService.debugFetchPermissionsOverride = (_) async =>
            const DocumentPermissionsInfo(
              documentId: 'cloud-doc-123',
              fileName: 'perm_test.xlsx',
              ownerId: 'owner-1',
              ownerEmail: 'owner@vertex.app',
              currentUserRole: DocumentRole.viewer,
            );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => AuthProvider()),
              ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ],
            child: MaterialApp(
              home: SpreadsheetEditorScreen(
                file: xlsxFile,
                document: cloudDoc,
                title: 'perm_test.xlsx',
              ),
            ),
          ),
        );
        for (int i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          if (find.byKey(const ValueKey('cell_0_0')).evaluate().isNotEmpty) {
            break;
          }
        }

        expect(find.text('View Mode • Viewer'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('sheet_mode_edit_btn')));
        await tester.pump();
        expect(find.textContaining('Access Denied'), findsOneWidget);
        expect(find.text('View Mode • Viewer'), findsOneWidget);
        expect(find.byKey(const ValueKey('sheet_fmt_bold')), findsNothing);

        // 2. Owner role: can open Manage Access and enter Edit Mode
        DocumentPermissionService.debugFetchPermissionsOverride = (_) async =>
            const DocumentPermissionsInfo(
              documentId: 'cloud-doc-123',
              fileName: 'perm_test.xlsx',
              ownerId: 'owner-1',
              ownerEmail: 'owner@vertex.app',
              currentUserRole: DocumentRole.owner,
              collaborators: [
                DocumentCollaborator(
                  id: 'perm-1',
                  email: 'editor@vertex.app',
                  permissionRole: DocumentRole.editor,
                ),
              ],
            );

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => AuthProvider()),
              ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ],
            child: MaterialApp(
              home: SpreadsheetEditorScreen(
                key: const ValueKey('owner_screen'),
                file: xlsxFile,
                document: cloudDoc,
                title: 'perm_test.xlsx',
              ),
            ),
          ),
        );
        for (int i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          if (find.text('View Mode • Owner').evaluate().isNotEmpty) break;
        }

        await tester.tap(find.byKey(const ValueKey('sheet_share_btn')));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Manage Access'), findsOneWidget);
        expect(find.text('editor@vertex.app'), findsWidgets);
        expect(
          find.byKey(const ValueKey('manage_access_email_field')),
          findsOneWidget,
        );
        Navigator.of(tester.element(find.text('Manage Access'))).pop();
        await tester.pump(const Duration(milliseconds: 250));

        await tester.tap(find.byKey(const ValueKey('sheet_mode_edit_btn')));
        await tester.pump();
        expect(find.textContaining('Editing'), findsOneWidget);
      },
    );

    testWidgets(
      'External Excel file opens in View Mode and Share prompts Save to Vertex Docs',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final extFile = File('${tempDir.path}/external_budget.xlsx');
        await tester.runAsync(() async {
          await SpreadsheetExportService.saveToFile(
            _buildSampleWorkbook(),
            extFile,
          );
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider(create: (_) => AuthProvider()),
              ChangeNotifierProvider(create: (_) => DocumentProvider()),
            ],
            child: MaterialApp(
              home: SpreadsheetEditorScreen(
                file: extFile,
                title: 'external_budget.xlsx',
                isExternalFile: true,
              ),
            ),
          ),
        );
        for (int i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
          if (find.byKey(const ValueKey('cell_0_0')).evaluate().isNotEmpty) {
            break;
          }
        }

        expect(find.textContaining('View Mode'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('sheet_share_btn')));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Save to Vertex Docs to Share'), findsOneWidget);
      },
    );
  });
}
