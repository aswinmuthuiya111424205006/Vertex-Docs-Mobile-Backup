import os
import tempfile
from typing import List
from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile, status

from app.config import settings
from app.schemas.models import (
    ChunkItem,
    IngestionResponse,
    ReembedRequest,
    ReembedResponse,
)
from app.security.auth import verify_internal_secret
from app.services.chunking import chunker
from app.services.embeddings import get_embedding_provider
from app.services.extraction import extract_text_by_pages

router = APIRouter(tags=["Ingestion"])


@router.post("/ingest", response_model=IngestionResponse)
async def ingest_document(
    document_id: str = Form(..., min_length=1),
    file: UploadFile = File(...),
    user_id: str = Depends(verify_internal_secret),
):
    """
    Ingest a PDF document:
    1. Stream to safe tempfile with byte size quota validation.
    2. Extract structural markdown using PyMuPDF4LLM.
    3. Generate chunks preserving section headings and page provenance.
    4. Compute vector embeddings.
    5. Return structured chunks ready to be stored in PostgreSQL.
    """
    filename = file.filename or "document.pdf"
    if not filename.lower().endswith(".pdf"):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Only PDF documents are currently supported for AI ingestion.",
        )

    # Create temporary file
    temp_dir = tempfile.gettempdir()
    temp_fd, temp_path = tempfile.mkstemp(suffix=".pdf", dir=temp_dir)

    try:
        total_bytes = 0
        with os.fdopen(temp_fd, "wb") as f_out:
            chunk_size = 64 * 1024  # 64 KB
            first_chunk = True
            while True:
                chunk = await file.read(chunk_size)
                if not chunk:
                    break

                if first_chunk:
                    if not chunk.startswith(b"%PDF"):
                        raise HTTPException(
                            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                            detail="Invalid PDF file format. Missing PDF header.",
                        )
                    first_chunk = False

                total_bytes += len(chunk)
                if total_bytes > settings.MAX_FILE_SIZE_BYTES:
                    raise HTTPException(
                        status_code=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
                        detail=f"File exceeds maximum allowed size of {settings.MAX_FILE_SIZE_BYTES // (1024 * 1024)} MB.",
                    )
                f_out.write(chunk)

        # 2. Extract text with PyMuPDF4LLM
        try:
            extraction = extract_text_by_pages(temp_path)
        except Exception as e:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail=f"Failed to process and extract PDF text: {str(e)}",
            )

        # 3. Structural chunking
        chunks = chunker.chunk_pages(extraction.pages)

        # 4. Compute vector embeddings for all chunks with active provider
        embedder = get_embedding_provider()
        if chunks:
            chunk_texts = [c.content for c in chunks]
            embeddings = await embedder.embed_texts(chunk_texts)
            for i, chunk in enumerate(chunks):
                if i < len(embeddings):
                    chunk.embedding = embeddings[i]
                    chunk.embedding_model = embedder.model_name
                    chunk.embedding_provider = embedder.provider_name

        return IngestionResponse(
            document_id=document_id,
            user_id=user_id,
            page_count=extraction.page_count,
            total_chunks=len(chunks),
            ocr_required=extraction.ocr_required,
            chunks=chunks,
            embedding_model=embedder.model_name,
            embedding_provider=embedder.provider_name,
        )

    finally:
        if os.path.exists(temp_path):
            try:
                os.remove(temp_path)
            except OSError:
                pass


@router.post("/reembed", response_model=ReembedResponse)
async def reembed_document_chunks(
    request: ReembedRequest,
    user_id: str = Depends(verify_internal_secret),
):
    """
    Re-embed existing document chunks using the active embedding model.
    Guarantees that chunks are refreshed to match the active provider and dimension,
    preventing dimension mismatch and vector space contamination.
    """
    embedder = get_embedding_provider()
    if not request.chunks:
        return ReembedResponse(
            document_id=request.document_id,
            total_reembedded=0,
            embedding_model=embedder.model_name,
            embedding_provider=embedder.provider_name,
            dimension=embedder.dimension,
            chunks=[],
        )

    chunk_texts = [c.content for c in request.chunks]
    new_embeddings = await embedder.embed_texts(chunk_texts)

    updated_chunks: List[ChunkItem] = []
    for i, c in enumerate(request.chunks):
        updated_chunks.append(
            ChunkItem(
                chunk_index=c.chunk_index,
                page_number=c.page_number,
                heading=c.heading,
                content=c.content,
                token_count=len(c.content.split()),
                is_ocr=False,
                embedding=new_embeddings[i] if i < len(new_embeddings) else None,
                embedding_model=embedder.model_name,
                embedding_provider=embedder.provider_name,
            )
        )

    return ReembedResponse(
        document_id=request.document_id,
        total_reembedded=len(updated_chunks),
        embedding_model=embedder.model_name,
        embedding_provider=embedder.provider_name,
        dimension=embedder.dimension,
        chunks=updated_chunks,
    )
