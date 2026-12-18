import base64
import pymupdf

from app.services.layout_pdf_translator import (
    extract_layout_blocks,
    render_translated_pdf,
    validate_translated_pdf,
)


def _create_sample_english_pdf() -> bytes:
    doc = pymupdf.open()

    # Page 1: A4 with heading, body paragraph, bordered table box, and diagram rect
    p1 = doc.new_page(width=595, height=842)
    p1.insert_text((50, 70), "Annual Financial Report 2026", fontsize=18, fontname="helv")
    p1.insert_text(
        (50, 120),
        "Revenue grew by 24 percent across cloud document services and AI tools.",
        fontsize=11,
        fontname="helv",
    )
    # Draw bordered table-like rectangle and diagram shape that must survive translation
    p1.draw_rect(pymupdf.Rect(50, 170, 540, 260), color=(0, 0.35, 0.15), width=1.5)
    p1.insert_text((65, 200), "Quarter 1 Revenue: 12.4M", fontsize=11, fontname="helv")
    p1.insert_text((300, 200), "Quarter 2 Revenue: 15.8M", fontsize=11, fontname="helv")

    # Page 2: Letter size to verify per-page dimension preservation
    p2 = doc.new_page(width=612, height=792)
    p2.insert_text((50, 80), "Chapter 2: Technical Architecture", fontsize=15, fontname="helv")
    p2.insert_text(
        (50, 130),
        "All documents are encrypted at rest and verified with SHA-256 checksums.",
        fontsize=11,
        fontname="helv",
    )

    return doc.tobytes()


def test_layout_aware_english_to_tamil_preserves_dimensions_graphics_and_fonts():
    orig_bytes = _create_sample_english_pdf()
    extracted = extract_layout_blocks(orig_bytes)

    assert extracted["totalPages"] == 2
    assert len(extracted["blocks"]) >= 4

    tamil_map = {
        "Annual Financial Report 2026": "ஆண்டு நிதி அறிக்கை 2026",
        "Revenue grew by 24 percent across cloud document services and AI tools.":
            "மேகக்கணி ஆவண சேவைகள் மற்றும் செயற்கை நுண்ணறிவு கருவிகளில் வருவாய் 24 சதவீதம் வளர்ந்தது.",
        "Quarter 1 Revenue: 12.4M": "காலாண்டு 1 வருவாய்: 12.4M",
        "Quarter 2 Revenue: 15.8M": "காலாண்டு 2 வருவாய்: 15.8M",
        "Chapter 2: Technical Architecture": "அத்தியாயம் 2: தொழில்நுட்ப கட்டமைப்பு",
        "All documents are encrypted at rest and verified with SHA-256 checksums.":
            "அனைத்து ஆவணங்களும் சேமிப்பில் குறியாக்கம் செய்யப்பட்டு SHA-256 சரிபார்ப்பு மூலம் உறுதிப்படுத்தப்படுகின்றன.",
    }

    translated_blocks = []
    for b in extracted["blocks"]:
        t = b["text"]
        for k, v in tamil_map.items():
            t = t.replace(k, v)
        translated_blocks.append({**b, "translatedText": t})

    rendered = render_translated_pdf(orig_bytes, translated_blocks)
    trans_bytes = base64.b64decode(rendered["pdfBase64"])
    val = rendered["validation"]

    assert val["pageCountMatch"] is True
    assert val["dimensionsMatch"] is True
    assert val["missingGlyphPages"] == []
    assert val["emptyPages"] == []
    assert val["passed"] is True
    assert any("Tamil" in f for f in val["embeddedFonts"]), val["embeddedFonts"]

    # Confirm original vector rectangle survived redaction on Page 1
    trans_doc = pymupdf.open(stream=trans_bytes, filetype="pdf")
    drawings = trans_doc.load_page(0).get_drawings()
    assert len(drawings) >= 1
    trans_doc.close()


def test_layout_aware_english_to_hindi_embeds_devanagari_font():
    orig_bytes = _create_sample_english_pdf()
    extracted = extract_layout_blocks(orig_bytes, selected_pages=[1])

    translated_blocks = [
        {**b, "translatedText": "वार्षिक वित्तीय रिपोर्ट 2026 - सभी विवरण सुरक्षित हैं।"}
        for b in extracted["blocks"]
    ]
    rendered = render_translated_pdf(orig_bytes, translated_blocks)
    val = rendered["validation"]

    assert val["passed"] is True
    assert val["missingGlyphPages"] == []
    assert any("Devanagari" in f for f in val["embeddedFonts"]), val["embeddedFonts"]


def test_validate_translated_pdf_detects_dimension_mismatch_and_empty_pages():
    orig_bytes = _create_sample_english_pdf()
    bad_doc = pymupdf.open()
    bad_doc.new_page(width=400, height=400)  # mismatched size + empty page
    bad_doc.new_page(width=612, height=792)
    bad_bytes = bad_doc.tobytes()

    val = validate_translated_pdf(orig_bytes, bad_bytes)
    assert val["passed"] is False
    assert val["dimensionsMatch"] is False
    assert 1 in val["emptyPages"]
