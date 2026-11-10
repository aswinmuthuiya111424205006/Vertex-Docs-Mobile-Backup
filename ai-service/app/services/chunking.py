import re
from typing import List, Optional
from app.schemas.models import PageExtract, ChunkItem
from app.services.extraction import estimate_token_count


def extract_primary_heading(text: str) -> Optional[str]:
    """Finds the first markdown heading in a block of text."""
    for line in text.splitlines():
        trimmed = line.strip()
        if trimmed.startswith("#"):
            return re.sub(r"^#+\s*", "", trimmed)
    return None


def split_large_block(text: str, max_tokens: int = 700) -> List[str]:
    """Splits an oversized paragraph into sentences while respecting token limits."""
    sentences = re.split(r"(?<=[.!?])\s+", text)
    blocks: List[str] = []
    current_block: List[str] = []
    current_tokens = 0

    for sentence in sentences:
        s_tokens = estimate_token_count(sentence)
        if current_tokens + s_tokens > max_tokens and current_block:
            blocks.append(" ".join(current_block))
            current_block = [sentence]
            current_tokens = s_tokens
        else:
            current_block.append(sentence)
            current_tokens += s_tokens

    if current_block:
        blocks.append(" ".join(current_block))

    return blocks if blocks else [text]


def create_document_chunks(
    pages: List[PageExtract],
    target_tokens: int = 600,
    min_tokens: int = 50,
) -> List[ChunkItem]:
    """
    Partitions extracted document pages into structured semantic chunks (400–800 tokens).
    Retains page numbers, headings, and chunk indices.
    Prepends provenance marker <!-- page: X --> to ensure citation fidelity.
    """
    chunks: List[ChunkItem] = []
    chunk_index = 0

    for page in pages:
        if not page.text.strip():
            continue

        page_num = page.page_number
        paragraphs = page.text.split("\n\n")

        current_heading: Optional[str] = None
        accumulated_paragraphs: List[str] = []
        accumulated_tokens = 0

        for para in paragraphs:
            para = para.strip()
            if not para:
                continue

            heading_candidate = extract_primary_heading(para)
            if heading_candidate:
                current_heading = heading_candidate

            para_tokens = estimate_token_count(para)

            # If a single paragraph exceeds the maximum target, break it by sentences
            if para_tokens > 800:
                # Flush existing buffer
                if accumulated_paragraphs:
                    chunk_text = "\n\n".join(accumulated_paragraphs)
                    provenance_text = f"<!-- page: {page_num} -->\n{chunk_text}"
                    chunks.append(
                        ChunkItem(
                            chunk_index=chunk_index,
                            page_number=page_num,
                            heading=current_heading,
                            content=provenance_text,
                            token_count=accumulated_tokens,
                            is_ocr=False,
                        )
                    )
                    chunk_index += 1
                    accumulated_paragraphs = []
                    accumulated_tokens = 0

                # Add sub-blocks
                sub_blocks = split_large_block(para, max_tokens=target_tokens)
                for sub in sub_blocks:
                    sub_tok = estimate_token_count(sub)
                    provenance_text = f"<!-- page: {page_num} -->\n{sub}"
                    chunks.append(
                        ChunkItem(
                            chunk_index=chunk_index,
                            page_number=page_num,
                            heading=current_heading,
                            content=provenance_text,
                            token_count=sub_tok,
                            is_ocr=False,
                        )
                    )
                    chunk_index += 1
                continue

            # Check if adding this paragraph exceeds target chunk size
            if accumulated_tokens + para_tokens > target_tokens and accumulated_paragraphs:
                chunk_text = "\n\n".join(accumulated_paragraphs)
                provenance_text = f"<!-- page: {page_num} -->\n{chunk_text}"
                chunks.append(
                    ChunkItem(
                        chunk_index=chunk_index,
                        page_number=page_num,
                        heading=current_heading,
                        content=provenance_text,
                        token_count=accumulated_tokens,
                        is_ocr=False,
                    )
                )
                chunk_index += 1
                accumulated_paragraphs = [para]
                accumulated_tokens = para_tokens
            else:
                accumulated_paragraphs.append(para)
                accumulated_tokens += para_tokens

        # Flush remaining content for the page
        if accumulated_paragraphs:
            chunk_text = "\n\n".join(accumulated_paragraphs)
            provenance_text = f"<!-- page: {page_num} -->\n{chunk_text}"
            chunks.append(
                ChunkItem(
                    chunk_index=chunk_index,
                    page_number=page_num,
                    heading=current_heading,
                    content=provenance_text,
                    token_count=accumulated_tokens,
                    is_ocr=False,
                )
            )
            chunk_index += 1

    return chunks


class TextChunker:
    """Wrapper class for document chunking."""

    def __init__(self, target_tokens: int = 600, min_tokens: int = 50):
        self.target_tokens = target_tokens
        self.min_tokens = min_tokens

    def chunk_pages(
        self,
        pages: List[PageExtract],
        target_tokens: Optional[int] = None,
        min_tokens: Optional[int] = None,
    ) -> List[ChunkItem]:
        return create_document_chunks(
            pages,
            target_tokens=target_tokens or self.target_tokens,
            min_tokens=min_tokens or self.min_tokens,
        )


chunker = TextChunker()

