from typing import List, Optional
from pydantic import BaseModel, Field


class PageExtract(BaseModel):
    page_number: int
    text: str
    token_count: int
    has_text: bool


class ExtractionResponse(BaseModel):
    file_name: str
    page_count: int
    total_characters: int
    ocr_required: bool
    pages: List[PageExtract]


class ChunkItem(BaseModel):
    chunk_index: int
    page_number: int
    heading: Optional[str] = None
    content: str
    token_count: int
    is_ocr: bool = False
    embedding: Optional[List[float]] = None
    embedding_model: Optional[str] = None
    embedding_provider: Optional[str] = None


class IngestionResponse(BaseModel):
    document_id: str
    user_id: str
    page_count: int
    total_chunks: int
    ocr_required: bool
    chunks: List[ChunkItem]
    embedding_model: Optional[str] = None
    embedding_provider: Optional[str] = None


class ChunkCandidate(BaseModel):
    id: str
    chunk_index: int
    page_number: int
    heading: Optional[str] = None
    content: str
    embedding_json: Optional[str] = None
    embedding_model: Optional[str] = None
    embedding_provider: Optional[str] = None


class Citation(BaseModel):
    page: int
    snippet: str
    confidence: float = Field(ge=0.0, le=1.0)


class RagQueryRequest(BaseModel):
    conversation_id: str
    document_id: str
    question: str = Field(min_length=1, max_length=4000)
    chunks: List[ChunkCandidate] = Field(default_factory=list)


class RagQueryResponse(BaseModel):
    answer: str
    citations: List[Citation] = Field(default_factory=list)
    model_name: str
    provider: Optional[str] = None
    tokens_used: int
    grounded: bool
    retrieved_chunk_count: int


class ReembedRequest(BaseModel):
    document_id: str
    chunks: List[ChunkCandidate] = Field(default_factory=list)


class ReembedResponse(BaseModel):
    document_id: str
    total_reembedded: int
    embedding_model: str
    embedding_provider: str
    dimension: int
    chunks: List[ChunkItem]


class OcrRequest(BaseModel):
    document_id: str
    force_ocr: bool = False
    language: str = "eng+tam"


class OcrResponse(BaseModel):
    document_id: str
    text: str
    page_count: int
    chunks: List[ChunkItem]


class SummarizeRequest(BaseModel):
    document_id: str
    summary_type: str = "EXECUTIVE"
    max_tokens: int = 1000
    text: Optional[str] = None


class SummarizeResponse(BaseModel):
    document_id: str
    summary: str
    summary_type: str
    tokens_used: int


class TranslateRequest(BaseModel):
    document_id: str
    source_language: str = "en"
    target_language: str = "ta"
    text: Optional[str] = None


class TranslateResponse(BaseModel):
    document_id: str
    translated_text: str
    source_language: str
    target_language: str
    tokens_used: int
