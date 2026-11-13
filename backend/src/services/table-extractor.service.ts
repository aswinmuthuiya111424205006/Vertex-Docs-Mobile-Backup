import { TableBlockNode, TableRowNode, TableCellNode, TextRun, BoundingBox } from "../types/document-ir.types";
import { RawTextLine } from "./layout-xycut.service";

export interface CandidateGridRow {
  y0: number;
  y1: number;
  cells: RawTextLine[];
}

export class TableExtractorService {
  /**
   * Detects and extracts structured tables from lines.
   * Clusters lines sharing the same vertical Y baseline into rows,
   * detects multi-cell alignment, and constructs TableBlockNodes.
   */
  public static extractTables(
    lines: RawTextLine[],
    pageNum: number,
    pageWidth: number
  ): {
    tables: TableBlockNode[];
    nonTableLines: RawTextLine[];
  } {
    if (lines.length < 4) {
      return { tables: [], nonTableLines: lines };
    }

    // 1. Group lines by horizontal baseline Y elevation (within 3.5 pt)
    const sortedByY = [...lines].sort((a, b) => a.bbox.y0 - b.bbox.y0);
    const gridRows: CandidateGridRow[] = [];
    let currentRowCells: RawTextLine[] = [sortedByY[0]];

    for (let i = 1; i < sortedByY.length; i++) {
      const prev = sortedByY[i - 1];
      const curr = sortedByY[i];
      const deltaY = Math.abs(curr.bbox.y0 - prev.bbox.y0);

      if (deltaY <= 3.5) {
        currentRowCells.push(curr);
      } else {
        // Sort cells in this row left-to-right
        currentRowCells.sort((a, b) => a.bbox.x0 - b.bbox.x0);
        gridRows.push({
          y0: Math.min(...currentRowCells.map((c) => c.bbox.y0)),
          y1: Math.max(...currentRowCells.map((c) => c.bbox.y1)),
          cells: currentRowCells,
        });
        currentRowCells = [curr];
      }
    }

    if (currentRowCells.length > 0) {
      currentRowCells.sort((a, b) => a.bbox.x0 - b.bbox.x0);
      gridRows.push({
        y0: Math.min(...currentRowCells.map((c) => c.bbox.y0)),
        y1: Math.max(...currentRowCells.map((c) => c.bbox.y1)),
        cells: currentRowCells,
      });
    }

    // 2. Identify candidate multi-column rows (rows with >= 2 distinct horizontal cells)
    // and cluster contiguous multi-column rows into tables
    const tableGroups: CandidateGridRow[][] = [];
    let currentTableGroup: CandidateGridRow[] = [];

    for (let i = 0; i < gridRows.length; i++) {
      const row = gridRows[i];
      const isMultiCellRow = row.cells.length >= 2;

      if (isMultiCellRow) {
        if (currentTableGroup.length === 0) {
          currentTableGroup.push(row);
        } else {
          const prevRow = currentTableGroup[currentTableGroup.length - 1];
          const gapY = row.y0 - prevRow.y1;

          // Check row continuity: vertical gap <= 28 pt and similar cell count or aligned columns
          if (gapY >= -2.0 && gapY <= 28.0 && Math.abs(row.cells.length - prevRow.cells.length) <= 2) {
            currentTableGroup.push(row);
          } else {
            if (currentTableGroup.length >= 2) {
              tableGroups.push(currentTableGroup);
            }
            currentTableGroup = [row];
          }
        }
      } else {
        if (currentTableGroup.length >= 2) {
          tableGroups.push(currentTableGroup);
        }
        currentTableGroup = [];
      }
    }

    if (currentTableGroup.length >= 2) {
      tableGroups.push(currentTableGroup);
    }

    // 3. Reconstruct each table group into a formal TableBlockNode
    const tables: TableBlockNode[] = [];
    const tableLineSet = new Set<RawTextLine>();
    let tableCounter = 1;

    for (const group of tableGroups) {
      const maxCols = Math.max(...group.map((r) => r.cells.length));
      if (maxCols < 2 || group.length < 2) continue;

      // Distinguish data tables from multi-column running prose (e.g. 2-column articles):
      // If average words per cell > 6.0 or average text length > 40 chars, it is a multi-column article, not a table.
      const cellWordCounts = group.flatMap((r) => r.cells.map((c) => c.text.split(/\s+/).filter(Boolean).length));
      const avgWordsPerCell = cellWordCounts.reduce((a, b) => a + b, 0) / (cellWordCounts.length || 1);
      const cellCharLengths = group.flatMap((r) => r.cells.map((c) => c.text.trim().length));
      const avgCharsPerCell = cellCharLengths.reduce((a, b) => a + b, 0) / (cellCharLengths.length || 1);

      if (avgWordsPerCell > 6.0 || avgCharsPerCell > 40.0) {
        // Multi-column text flow: leave lines for XY-Cut segmentation
        continue;
      }

      // Mark lines as part of table
      for (const r of group) {
        for (const c of r.cells) {
          tableLineSet.add(c);
        }
      }

      // Collect all column X start coordinates across rows to establish column boundaries
      const allXStarts: number[] = [];
      for (const r of group) {
        for (const c of r.cells) {
          allXStarts.push(c.bbox.x0);
        }
      }
      allXStarts.sort((a, b) => a - b);

      const distinctCols: number[] = [];
      for (const x of allXStarts) {
        if (distinctCols.length === 0 || x - distinctCols[distinctCols.length - 1] > 24.0) {
          distinctCols.push(x);
        }
      }

      const columnCount = Math.max(maxCols, distinctCols.length);

      const x0 = Math.min(...group.flatMap((r) => r.cells.map((c) => c.bbox.x0)));
      const y0 = Math.min(...group.map((r) => r.y0));
      const x1 = Math.max(...group.flatMap((r) => r.cells.map((c) => c.bbox.x1)));
      const y1 = Math.max(...group.map((r) => r.y1));

      const tableWidth = x1 - x0;
      const avgColWidth = tableWidth / columnCount;
      const columnWidthsPt = new Array(columnCount).fill(avgColWidth);

      const tableRows: TableRowNode[] = [];

      for (let r = 0; r < group.length; r++) {
        const row = group[r];
        const isHeaderRow = r === 0;
        const cells: TableCellNode[] = [];

        for (let c = 0; c < columnCount; c++) {
          const cellLine = row.cells[c];
          const cellText = cellLine ? cellLine.text.trim() : "";
          const cellBbox: BoundingBox = cellLine
            ? { ...cellLine.bbox }
            : {
                x0: x0 + c * avgColWidth,
                y0: row.y0,
                x1: x0 + (c + 1) * avgColWidth,
                y1: row.y1,
              };

          cells.push({
            id: `cell-p${pageNum}-t${tableCounter}-r${r}-c${c}`,
            rowIndex: r,
            columnIndex: c,
            rowSpan: 1,
            colSpan: 1,
            bbox: cellBbox,
            text: cellText,
            runs: cellLine ? cellLine.runs : [],
            isHeader: isHeaderRow,
            backgroundColorHex: isHeaderRow ? "#F3F4F6" : undefined,
          });
        }

        tableRows.push({
          rowIndex: r,
          isHeaderRow,
          cells,
        });
      }

      tables.push({
        id: `tbl-p${pageNum}-${tableCounter++}`,
        type: "table",
        readingIndex: 0,
        confidence: 0.95,
        bbox: { x0, y0, x1, y1 },
        rowCount: tableRows.length,
        columnCount,
        columnWidthsPt,
        rows: tableRows,
        hasExplicitBorders: false,
      });
    }

    // Filter out lines that were consumed by tables
    const nonTableLines = lines.filter((l) => !tableLineSet.has(l));

    return { tables, nonTableLines };
  }
}
