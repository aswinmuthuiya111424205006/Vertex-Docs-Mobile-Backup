"""
Layout-Aware PDF Translation Engine using PyMuPDF (MuPDF + HarfBuzz).

Preserves original PDF page dimensions, margins, images, diagrams, tables,
borders, background colors, headers/footers, and text block coordinates while
rendering translated Unicode text (Tamil, Hindi, Telugu, Malayalam, Kannada,
Bengali, Marathi, Gujarati, Arabic, CJK, Latin) with OpenType shaping.
"""

from __future__ import annotations

import base64
import html
import json
import sys
from typing import Any, Dict, List, Optional, Tuple

import pymupdf


def _int_color_to_hex(color_int: int) -> str:
    r = (color_int >> 16) & 0xFF
    g = (color_int >> 8) & 0xFF
    b = color_int & 0xFF
    return f"#{r:02x}{g:02x}{b:02x}"


def _sample_bg_rgb(page: pymupdf.Page, rect: pymupdf.Rect) -> Tuple[float, float, float]:
    """Samples the corner background color around a block; falls back to white."""
    try:
        clip = pymupdf.Rect(
            max(page.rect.x0, rect.x0),
            max(page.rect.y0, rect.y0),
            min(page.rect.x1, rect.x0 + 4),
            min(page.rect.y1, rect.y0 + 4),
        )
        if clip.width <= 0 or clip.height <= 0:
            return (1.0, 1.0, 1.0)
        pix = page.get_pixmap(dpi=36, clip=clip, alpha=False)
        if pix.width > 0 and pix.height > 0:
            r, g, b = pix.pixel(0, 0)[:3]
            return (r / 255.0, g / 255.0, b / 255.0)
    except Exception:
        pass
    return (1.0, 1.0, 1.0)


def _infer_alignment(block_bbox: Tuple[float, float, float, float], page_width: float) -> str:
    x0, _, x1, _ = block_bbox
    block_center = (x0 + x1) / 2.0
    page_center = page_width / 2.0
    width = x1 - x0
    if width < page_width * 0.75 and abs(block_center - page_center) < 18.0 and x0 > page_width * 0.15:
        return "center"
    if x0 > page_width * 0.55 and x1 > page_width * 0.85 and width < page_width * 0.35:
        return "right"
    return "left"


def _build_block_html(
    text: str,
    font_size: float,
    color_hex: str,
    is_bold: bool,
    is_italic: bool,
    alignment: str,
    is_rtl: bool,
) -> str:
    escaped = html.escape(text).replace("\n", "<br/>")
    weight = "700" if is_bold else "400"
    style = "italic" if is_italic else "normal"
    direction = "rtl" if is_rtl else "ltr"
    return (
        f'<div dir="{direction}" style="font-family: sans-serif; '
        f'font-size: {font_size:.2f}pt; font-weight: {weight}; '
        f'font-style: {style}; color: {color_hex}; '
        f'text-align: {alignment}; line-height: 1.25; margin: 0; padding: 0;">'
        f'{escaped}</div>'
    )


def _story_fits(html_str: str, rect: pymupdf.Rect) -> bool:
    try:
        story = pymupdf.Story(html=html_str)
        more, _ = story.place(pymupdf.Rect(0, 0, rect.width, rect.height))
        return more == 0
    except Exception:
        return True


def _fit_html_to_region(
    text: str,
    base_rect: pymupdf.Rect,
    max_y1: float,
    orig_size: float,
    color_hex: str,
    is_bold: bool,
    is_italic: bool,
    alignment: str,
    is_rtl: bool,
) -> Tuple[pymupdf.Rect, str, Optional[str]]:
    """
    Finds the best (rect, html, adjustment_note) that fits translated text cleanly
    without cutting off content or colliding with adjacent blocks.
    """
    # 1. Try exact original rect & font size
    html_orig = _build_block_html(
        text, orig_size, color_hex, is_bold, is_italic, alignment, is_rtl
    )
    if _story_fits(html_orig, base_rect):
        return base_rect, html_orig, None

    # 2. Try controlled vertical expansion into available whitespace at original font size
    expanded_y1 = max(base_rect.y1, min(max_y1, base_rect.y1 + max(24.0, base_rect.height * 0.85)))
    expanded_rect = pymupdf.Rect(base_rect.x0, base_rect.y0, base_rect.x1, expanded_y1)
    if expanded_y1 > base_rect.y1 and _story_fits(html_orig, expanded_rect):
        return expanded_rect, html_orig, "expanded_height"

    # 3. Try gentle font-size step-down inside expanded_rect (never below 6.5pt)
    for factor in (0.90, 0.82, 0.74):
        candidate_size = max(6.5, orig_size * factor)
        html_scaled = _build_block_html(
            text, candidate_size, color_hex, is_bold, is_italic, alignment, is_rtl
        )
        if _story_fits(html_scaled, expanded_rect):
            return expanded_rect, html_scaled, f"font_scaled_{candidate_size:.1f}pt"

    # Fallback: insert_htmlbox will gracefully auto-fit within expanded_rect
    min_size = max(6.5, orig_size * 0.72)
    html_min = _build_block_html(
        text, min_size, color_hex, is_bold, is_italic, alignment, is_rtl
    )
    return expanded_rect, html_min, f"auto_fit_{min_size:.1f}pt"


def extract_layout_blocks(
    pdf_bytes: bytes,
    selected_pages: Optional[List[int]] = None,
) -> Dict[str, Any]:
    """
    Extracts coordinate-aware text blocks from every target page in reading order.
    """
    doc = pymupdf.open(stream=pdf_bytes, filetype="pdf")
    try:
        total_pages = doc.page_count
        target_pages = (
            [p for p in selected_pages if 1 <= p <= total_pages]
            if selected_pages
            else list(range(1, total_pages + 1))
        )

        pages_out: List[Dict[str, Any]] = []
        blocks_out: List[Dict[str, Any]] = []

        for page_num in target_pages:
            page = doc.load_page(page_num - 1)
            page_rect = page.rect
            text_dict = page.get_text("dict", flags=pymupdf.TEXTFLAGS_TEXT)
            raw_blocks = text_dict.get("blocks", [])

            page_blocks: List[Dict[str, Any]] = []
            for b in raw_blocks:
                if b.get("type", 0) != 0:
                    continue
                bbox = b.get("bbox")
                if not bbox or len(bbox) != 4:
                    continue

                lines = b.get("lines", [])
                line_texts: List[str] = []
                sizes: List[float] = []
                colors: List[int] = []
                bold_votes = 0
                italic_votes = 0
                span_count = 0

                for line in lines:
                    spans = line.get("spans", [])
                    span_parts: List[str] = []
                    for sp in spans:
                        t = sp.get("text", "")
                        if t:
                            span_parts.append(t)
                            sizes.append(float(sp.get("size", 11.0)))
                            colors.append(int(sp.get("color", 0)))
                            flags = int(sp.get("flags", 0))
                            if flags & 16:
                                bold_votes += 1
                            if flags & 2:
                                italic_votes += 1
                            span_count += 1
                    joined_line = "".join(span_parts).strip()
                    if joined_line:
                        line_texts.append(joined_line)

                block_text = "\n".join(line_texts).strip()
                if not block_text:
                    continue

                avg_size = sum(sizes) / len(sizes) if sizes else 11.0
                dom_color = colors[0] if colors else 0
                is_bold = span_count > 0 and (bold_votes / span_count) >= 0.5
                is_italic = span_count > 0 and (italic_votes / span_count) >= 0.5
                alignment = _infer_alignment(tuple(bbox), page_rect.width)
                bg_rgb = _sample_bg_rgb(page, pymupdf.Rect(bbox))

                page_blocks.append(
                    {
                        "id": f"p{page_num}_b{len(page_blocks)}",
                        "pageNumber": page_num,
                        "bbox": [round(float(v), 2) for v in bbox],
                        "text": block_text,
                        "fontSize": round(avg_size, 2),
                        "isBold": is_bold,
                        "isItalic": is_italic,
                        "colorHex": _int_color_to_hex(dom_color),
                        "alignment": alignment,
                        "bgRgb": [round(c, 3) for c in bg_rgb],
                    }
                )

            page_blocks.sort(key=lambda item: (round(item["bbox"][1] / 8.0), item["bbox"][0]))

            pages_out.append(
                {
                    "pageNumber": page_num,
                    "width": round(float(page_rect.width), 2),
                    "height": round(float(page_rect.height), 2),
                    "blockCount": len(page_blocks),
                    "isScanned": len(page_blocks) == 0,
                }
            )
            blocks_out.extend(page_blocks)

        return {
            "totalPages": total_pages,
            "pages": pages_out,
            "blocks": blocks_out,
        }
    finally:
        doc.close()


def render_translated_pdf(
    pdf_bytes: bytes,
    translated_blocks: List[Dict[str, Any]],
    is_rtl: bool = False,
) -> Dict[str, Any]:
    """
    Overlays translated text onto the original PDF in each block's exact coordinate region
    while preserving original images, graphics, tables, borders, and page dimensions.
    Uses PyMuPDF's insert_htmlbox (MuPDF + HarfBuzz) for proper Tamil/Indic shaping.
    """
    doc = pymupdf.open(stream=pdf_bytes, filetype="pdf")
    adjustments: List[Dict[str, Any]] = []

    try:
        blocks_by_page: Dict[int, List[Dict[str, Any]]] = {}
        for blk in translated_blocks:
            pnum = int(blk.get("pageNumber", 1))
            blocks_by_page.setdefault(pnum, []).append(blk)

        for page_num, page_blocks in blocks_by_page.items():
            if not (1 <= page_num <= doc.page_count):
                continue
            page = doc.load_page(page_num - 1)
            page_rect = page.rect

            sorted_blocks = sorted(
                page_blocks,
                key=lambda b: (float(b["bbox"][1]), float(b["bbox"][0])),
            )

            # 1. Redact original text blocks while keeping all images and vector graphics intact
            for blk in sorted_blocks:
                x0, y0, x1, y1 = [float(v) for v in blk["bbox"]]
                redact_rect = pymupdf.Rect(x0, y0, x1, y1) & page_rect
                if redact_rect.width <= 1 or redact_rect.height <= 1:
                    continue
                bg = blk.get("bgRgb") or [1.0, 1.0, 1.0]
                fill = (float(bg[0]), float(bg[1]), float(bg[2]))
                page.add_redact_annot(redact_rect, fill=fill)

            page.apply_redactions(images=0, graphics=0)

            # 2. Measure and render translated text into each coordinate region
            for idx, blk in enumerate(sorted_blocks):
                translated_text = str(
                    blk.get("translatedText") or blk.get("text") or ""
                ).strip()
                if not translated_text:
                    continue

                x0, y0, x1, y1 = [float(v) for v in blk["bbox"]]
                orig_size = max(6.5, float(blk.get("fontSize", 11.0)))
                color_hex = str(blk.get("colorHex") or "#111827")
                is_bold = bool(blk.get("isBold", False))
                is_italic = bool(blk.get("isItalic", False))
                alignment = str(blk.get("alignment") or "left")
                if is_rtl and alignment == "left":
                    alignment = "right"

                max_y1 = page_rect.y1 - 12.0
                for nxt in sorted_blocks[idx + 1 :]:
                    nx0, ny0, nx1, _ = [float(v) for v in nxt["bbox"]]
                    if nx0 < x1 - 2.0 and nx1 > x0 + 2.0 and ny0 > y0 + 2.0:
                        max_y1 = min(max_y1, ny0 - 2.0)
                        break

                base_rect = pymupdf.Rect(
                    max(page_rect.x0 + 4.0, x0),
                    max(page_rect.y0 + 4.0, y0),
                    min(page_rect.x1 - 4.0, max(x1 + 4.0, x0 + 24.0)),
                    min(page_rect.y1 - 4.0, max(y1 + 3.0, y0 + orig_size * 1.45)),
                )

                target_rect, html_str, adjustment_note = _fit_html_to_region(
                    text=translated_text,
                    base_rect=base_rect,
                    max_y1=max_y1,
                    orig_size=orig_size,
                    color_hex=color_hex,
                    is_bold=is_bold,
                    is_italic=is_italic,
                    alignment=alignment,
                    is_rtl=is_rtl,
                )

                page.insert_htmlbox(target_rect, html_str, overlay=True)

                if adjustment_note:
                    adjustments.append(
                        {
                            "blockId": blk.get("id"),
                            "pageNumber": page_num,
                            "adjustment": adjustment_note,
                        }
                    )

        out_bytes = doc.tobytes(garbage=3, deflate=True)
        validation = validate_translated_pdf(pdf_bytes, out_bytes)
        return {
            "pdfBase64": base64.b64encode(out_bytes).decode("ascii"),
            "pageCount": doc.page_count,
            "adjustments": adjustments,
            "validation": validation,
        }
    finally:
        doc.close()


def validate_translated_pdf(orig_bytes: bytes, trans_bytes: bytes) -> Dict[str, Any]:
    """
    Visual & structural regression validator comparing original vs translated PDF.
    """
    orig_doc = pymupdf.open(stream=orig_bytes, filetype="pdf")
    trans_doc = pymupdf.open(stream=trans_bytes, filetype="pdf")
    try:
        page_count_match = orig_doc.page_count == trans_doc.page_count
        dimensions_match = True
        missing_glyph_pages: List[int] = []
        empty_pages: List[int] = []
        embedded_fonts: List[str] = []

        for i in range(min(orig_doc.page_count, trans_doc.page_count)):
            op = orig_doc.load_page(i)
            tp = trans_doc.load_page(i)
            if (
                abs(op.rect.width - tp.rect.width) > 1.0
                or abs(op.rect.height - tp.rect.height) > 1.0
            ):
                dimensions_match = False

            # Render both pages to ensure rasterization succeeds cleanly
            _ = op.get_pixmap(dpi=72)
            _ = tp.get_pixmap(dpi=72)

            txt = tp.get_text("text") or ""
            if "\ufffd" in txt:
                missing_glyph_pages.append(i + 1)
            if not txt.strip():
                empty_pages.append(i + 1)

            for font_entry in tp.get_fonts():
                fname = str(font_entry[3])
                if fname and fname not in embedded_fonts:
                    embedded_fonts.append(fname)

        return {
            "pageCountMatch": page_count_match,
            "originalPages": orig_doc.page_count,
            "translatedPages": trans_doc.page_count,
            "dimensionsMatch": dimensions_match,
            "missingGlyphPages": missing_glyph_pages,
            "emptyPages": empty_pages,
            "embeddedFonts": embedded_fonts,
            "passed": page_count_match and dimensions_match and len(missing_glyph_pages) == 0,
        }
    finally:
        orig_doc.close()
        trans_doc.close()


def _cli_main() -> None:
    raw = sys.stdin.read()
    payload = json.loads(raw)
    action = payload.get("action")
    pdf_bytes = base64.b64decode(payload["pdfBase64"])

    if action == "extract":
        result = extract_layout_blocks(
            pdf_bytes,
            selected_pages=payload.get("selectedPages"),
        )
    elif action == "render":
        result = render_translated_pdf(
            pdf_bytes,
            translated_blocks=payload.get("translatedBlocks", []),
            is_rtl=bool(payload.get("isRtl", False)),
        )
    else:
        raise ValueError(f"Unsupported action: {action}")

    sys.stdout.write(json.dumps(result))


if __name__ == "__main__":
    _cli_main()
