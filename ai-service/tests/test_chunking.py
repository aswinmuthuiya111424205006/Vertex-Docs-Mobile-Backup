from app.schemas.models import PageExtract
from app.services.chunking import (
    chunker,
    create_document_chunks,
    extract_primary_heading,
    split_large_block,
)


def test_extract_primary_heading():
    text = "Some intro line\n# Section Title\nMore text"
    heading = extract_primary_heading(text)
    assert heading == "Section Title"

    assert extract_primary_heading("No heading here") is None


def test_split_large_block():
    large_text = ". ".join([f"Sentence number {i} with several descriptive words" for i in range(50)])
    blocks = split_large_block(large_text, max_tokens=100)
    assert len(blocks) > 1
    for block in blocks:
        assert len(block) > 0


def test_chunker_provenance_and_boundaries():
    pages = [
        PageExtract(
            page_number=1,
            text="# Introduction\n\nVertex Docs provides offline vault storage.",
            token_count=15,
            has_text=True,
        ),
        PageExtract(
            page_number=2,
            text="# Architecture\n\nThe AI microservice uses FastAPI and PyMuPDF.",
            token_count=15,
            has_text=True,
        ),
    ]

    chunks = chunker.chunk_pages(pages, target_tokens=500)
    assert len(chunks) == 2
    assert chunks[0].page_number == 1
    assert "<!-- page: 1 -->" in chunks[0].content
    assert chunks[0].heading == "Introduction"

    assert chunks[1].page_number == 2
    assert "<!-- page: 2 -->" in chunks[1].content
    assert chunks[1].heading == "Architecture"
