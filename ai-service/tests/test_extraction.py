import io
import pymupdf
import pytest
from app.services.extraction import estimate_token_count, extract_pdf_pages


def create_sample_pdf_bytes() -> bytes:
    """Helper to generate a real 2-page PDF in memory."""
    doc = pymupdf.open()

    # Page 1
    page1 = doc.new_page()
    page1.insert_text(
        pymupdf.Point(50, 72),
        "# Project Overview\n\nVertex Docs is an enterprise-grade document management mobile application.",
        fontsize=12,
    )

    # Page 2
    page2 = doc.new_page()
    page2.insert_text(
        pymupdf.Point(50, 72),
        "# Security Policies\n\nAll documents are encrypted and tenant-isolated by user credentials.",
        fontsize=12,
    )

    pdf_bytes = doc.tobytes()
    doc.close()
    return pdf_bytes


def create_blank_pdf_bytes() -> bytes:
    """Helper to generate a blank PDF in memory."""
    doc = pymupdf.open()
    doc.new_page()
    pdf_bytes = doc.tobytes()
    doc.close()
    return pdf_bytes


def test_estimate_token_count():
    assert estimate_token_count("") == 0
    text = "This is a simple sentence for token estimation."
    tokens = estimate_token_count(text)
    assert 5 <= tokens <= 20


def test_extract_pdf_pages_valid():
    pdf_bytes = create_sample_pdf_bytes()
    result = extract_pdf_pages(pdf_bytes, "sample.pdf")

    assert result.page_count == 2
    assert result.file_name == "sample.pdf"
    assert result.ocr_required is False
    assert len(result.pages) == 2
    assert result.pages[0].page_number == 1
    assert "Vertex Docs" in result.pages[0].text
    assert result.pages[1].page_number == 2
    assert "Security Policies" in result.pages[1].text


def test_extract_blank_pdf_flags_ocr():
    pdf_bytes = create_blank_pdf_bytes()
    result = extract_pdf_pages(pdf_bytes, "blank.pdf")

    assert result.page_count == 1
    assert result.ocr_required is True
