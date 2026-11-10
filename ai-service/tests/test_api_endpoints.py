import io
import json
import pymupdf
import pytest
from fastapi.testclient import TestClient
from app.main import app
from app.config import settings

client = TestClient(app)


def create_test_pdf_bytes() -> bytes:
    doc = pymupdf.open()
    page = doc.new_page()
    page.insert_text(
        pymupdf.Point(50, 72),
        "# Chapter 1: Introduction\n\nVertex Docs provides offline encryption and AI search.",
        fontsize=12,
    )
    b = doc.tobytes()
    doc.close()
    return b


def test_health_check():
    response = client.get("/health")
    assert response.status_code == 200
    data = response.json()
    assert data["status"] == "healthy"
    assert data["service"] == "vertex-docs-ai-service"


def test_ingest_endpoint_valid():
    pdf_bytes = create_test_pdf_bytes()
    files = {"file": ("manual.pdf", io.BytesIO(pdf_bytes), "application/pdf")}
    data = {"document_id": "doc-test-123"}
    headers = {
        "X-Internal-Secret": settings.INTERNAL_SERVICE_SECRET,
        "X-User-Id": "user-456",
    }

    response = client.post("/ingest", files=files, data=data, headers=headers)
    assert response.status_code == 200
    res_json = response.json()
    assert res_json["document_id"] == "doc-test-123"
    assert res_json["user_id"] == "user-456"
    assert res_json["page_count"] == 1
    assert res_json["total_chunks"] >= 1
    assert len(res_json["chunks"]) >= 1
    # Verify embedding is populated with active provider dimension
    assert res_json["chunks"][0]["embedding"] is not None
    assert len(res_json["chunks"][0]["embedding"]) in (384, 1536)
    assert res_json["chunks"][0]["embedding_model"] is not None


def test_rag_query_endpoint():
    from app.services.embeddings import get_embedding_provider
    import asyncio
    embedder = get_embedding_provider()
    q_vec = asyncio.run(embedder.embed_texts(["What does Vertex Docs provide?"]))[0]

    payload = {
        "conversation_id": "conv-1",
        "document_id": "doc-1",
        "question": "What does Vertex Docs provide?",
        "chunks": [
            {
                "id": "c1",
                "chunk_index": 0,
                "page_number": 1,
                "heading": "Introduction",
                "content": "Vertex Docs provides offline encryption and AI search.",
                "embedding_json": json.dumps(q_vec),
                "embedding_model": embedder.model_name,
            }
        ],
    }

    headers = {
        "X-Internal-Secret": settings.INTERNAL_SERVICE_SECRET,
        "X-User-Id": "user-456",
    }

    response = client.post("/rag/query", json=payload, headers=headers)
    assert response.status_code == 200
    data = response.json()
    assert data["grounded"] is True
    assert len(data["citations"]) > 0
    assert data["citations"][0]["page"] == 1


def test_ocr_endpoint():
    payload = {"document_id": "doc-ocr-1", "language": "eng+tam"}
    headers = {
        "X-Internal-Secret": settings.INTERNAL_SERVICE_SECRET,
        "X-User-Id": "user-456",
    }
    response = client.post("/ocr", json=payload, headers=headers)
    assert response.status_code == 200
    data = response.json()
    assert data["document_id"] == "doc-ocr-1"
    assert "OCR processed text" in data["text"]
    assert len(data["chunks"]) == 1
    assert data["chunks"][0]["is_ocr"] is True


def test_summarize_endpoint():
    payload = {
        "document_id": "doc-sum-1",
        "summary_type": "EXECUTIVE",
        "max_tokens": 500,
        "text": "Vertex Docs is an offline-first encrypted document platform with AI intelligence.",
    }
    headers = {
        "X-Internal-Secret": settings.INTERNAL_SERVICE_SECRET,
        "X-User-Id": "user-456",
    }
    response = client.post("/summarize", json=payload, headers=headers)
    assert response.status_code == 200
    data = response.json()
    assert data["document_id"] == "doc-sum-1"
    assert data["summary_type"] == "EXECUTIVE"
    assert len(data["summary"]) > 10
    assert data["tokens_used"] > 0


def test_translate_endpoint():
    payload = {
        "document_id": "doc-tr-1",
        "source_language": "en",
        "target_language": "ta",
        "text": "Welcome to Vertex Docs.",
    }
    headers = {
        "X-Internal-Secret": settings.INTERNAL_SERVICE_SECRET,
        "X-User-Id": "user-456",
    }
    response = client.post("/translate", json=payload, headers=headers)
    assert response.status_code == 200
    data = response.json()
    assert data["document_id"] == "doc-tr-1"
    assert data["source_language"] == "en"
    assert data["target_language"] == "ta"
    assert len(data["translated_text"]) > 0
