import os
import re
from typing import List
import pymupdf
import pymupdf4llm
from fastapi import HTTPException, status
from app.schemas.models import PageExtract, ExtractionResponse


def estimate_token_count(text: str) -> int:
    """Rough estimation of token count (~4 characters per token)."""
    if not text:
        return 0
    words = len(text.split())
    chars = len(text)
    # Balanced heuristic for English and technical text
    return max(1, int((words * 1.3 + chars / 4) / 2))


def extract_pdf_pages(file_bytes: bytes, file_name: str) -> ExtractionResponse:
    """
    Extracts text and layout-aware markdown from a PDF document using PyMuPDF and PyMuPDF4LLM.
    Strictly preserves page boundaries and 1-indexed page numbers.
    Detects scanned or image-only documents.
    """
    if not file_bytes:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Empty file payload provided.",
        )

    # Validate PDF signature
    if not file_bytes.startswith(b"%PDF-"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"File '{file_name}' does not have a valid PDF header signature.",
        )

    try:
        doc = pymupdf.open(stream=file_bytes, filetype="pdf")
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Failed to parse PDF document '{file_name}': {str(e)}",
        )

    page_count = len(doc)
    if page_count == 0:
        doc.close()
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"PDF document '{file_name}' contains zero pages.",
        )

    pages: List[PageExtract] = []
    total_chars = 0
    pages_with_usable_text = 0

    try:
        # Use PyMuPDF4LLM page chunks for layout-aware markdown
        chunk_data = pymupdf4llm.to_markdown(doc, page_chunks=True)

        for idx, page_info in enumerate(chunk_data):
            page_num = idx + 1
            raw_text = page_info.get("text", "")

            # Normalize whitespace while preserving line boundaries and unicode
            cleaned_text = re.sub(r"[ \t]+", " ", raw_text).strip()
            char_count = len(cleaned_text)
            total_chars += char_count

            has_usable_text = char_count >= 30
            if has_usable_text:
                pages_with_usable_text += 1

            tokens = estimate_token_count(cleaned_text)

            pages.append(
                PageExtract(
                    page_number=page_num,
                    text=cleaned_text,
                    token_count=tokens,
                    has_text=has_usable_text,
                )
            )

    except Exception:
        # Fallback to standard PyMuPDF page-by-page extraction if layout parser fails
        pages = []
        total_chars = 0
        pages_with_usable_text = 0

        for idx in range(page_count):
            page = doc[idx]
            page_num = idx + 1
            text = page.get_text("text").strip()
            char_count = len(text)
            total_chars += char_count

            has_usable_text = char_count >= 30
            if has_usable_text:
                pages_with_usable_text += 1

            pages.append(
                PageExtract(
                    page_number=page_num,
                    text=text,
                    token_count=estimate_token_count(text),
                    has_text=has_usable_text,
                )
            )
    finally:
        doc.close()

    # If the document has very little extractable text across pages, flag for OCR
    ocr_required = pages_with_usable_text == 0 or (total_chars / max(1, page_count)) < 25

    return ExtractionResponse(
        file_name=file_name,
        page_count=page_count,
        total_characters=total_chars,
        ocr_required=ocr_required,
        pages=pages,
    )


def extract_text_by_pages(file_path: str) -> ExtractionResponse:
    """Reads a file from disk and extracts pages."""
    with open(file_path, "rb") as f:
        file_bytes = f.read()
    return extract_pdf_pages(file_bytes, os.path.basename(file_path))

