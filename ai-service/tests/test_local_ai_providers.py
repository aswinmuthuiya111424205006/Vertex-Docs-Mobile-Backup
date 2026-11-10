import asyncio
import json
import pytest
import numpy as np

from app.config import settings
from app.schemas.models import ChunkCandidate, ReembedRequest
from app.services.embeddings import (
    LocalSemanticEmbeddingProvider,
    SentenceTransformersEmbeddingProvider,
    OllamaEmbeddingProvider,
    get_embedding_provider,
)
from app.services.retrieval import vector_retriever, compute_cosine_similarity
from app.services.rag import rag_service
from fastapi.testclient import TestClient
from app.main import app

client = TestClient(app)


def test_local_semantic_embedding_properties():
    """Verify unit normalization, dimension, determinism, and semantic salience."""
    embedder_384 = LocalSemanticEmbeddingProvider(dimension=384, model_name="all-MiniLM-L6-v2")
    embedder_1536 = LocalSemanticEmbeddingProvider(dimension=1536, model_name="local-1536")

    # 1. Dimension validation
    v384 = asyncio.run(embedder_384.embed_query("Vertex Docs mobile local vault."))
    assert len(v384) == 384
    v1536 = asyncio.run(embedder_1536.embed_query("Vertex Docs mobile local vault."))
    assert len(v1536) == 1536

    # 2. Unit L2 normalization (norm == 1.0)
    norm384 = np.linalg.norm(np.array(v384, dtype=np.float32))
    assert abs(norm384 - 1.0) < 1e-4

    # 3. Determinism: identical text yields identical embedding
    v384_repeat = asyncio.run(embedder_384.embed_query("Vertex Docs mobile local vault."))
    assert v384 == v384_repeat

    # 4. Semantic separation: related sentences have higher cosine similarity than unrelated
    doc_text = "Vertex Docs uses PostgreSQL as its primary transactional database."
    q_related = "Which database does Vertex Docs use?"
    q_unrelated = "What is the capital city of France?"

    v_doc = np.array(asyncio.run(embedder_384.embed_query(doc_text)))
    v_rel = np.array(asyncio.run(embedder_384.embed_query(q_related)))
    v_unrel = np.array(asyncio.run(embedder_384.embed_query(q_unrelated)))

    sim_rel = compute_cosine_similarity(v_rel, v_doc)
    sim_unrel = compute_cosine_similarity(v_unrel, v_doc)

    assert sim_rel > 0.40, f"Expected strong semantic similarity, got {sim_rel}"
    assert sim_unrel < 0.15, f"Expected low unrelated similarity, got {sim_unrel}"
    assert sim_rel > sim_unrel * 2.5


def test_ollama_embedding_provider_384_dim():
    """
    MILESTONE 12 TASK 3 & 6:
    Verify Ollama embedding provider using /api/embed with all-minilm.
    Ensures embedding dimension is strictly validated as 384.
    """
    provider = OllamaEmbeddingProvider(
        base_url=settings.OLLAMA_BASE_URL,
        model_name="all-minilm",
    )
    assert provider.dimension == 384
    assert provider.model_name == "all-minilm"
    assert provider.provider_name == "ollama"

    # Single query embedding
    vec = asyncio.run(provider.embed_query("Vertex Docs Local AI Embedding Test"))
    assert len(vec) == 384, f"Expected 384 dimensions for all-minilm, got {len(vec)}"

    # Batch embedding (multiple inputs)
    batch_vecs = asyncio.run(
        provider.embed_texts([
            "PostgreSQL transactional database.",
            "Maximum allowed offline file size is 25 Megabytes.",
        ])
    )
    assert len(batch_vecs) == 2
    assert len(batch_vecs[0]) == 384
    assert len(batch_vecs[1]) == 384


def test_sentence_transformers_evaluation():
    """Evaluate sentence-transformers provider initialization and fallback."""
    provider = SentenceTransformersEmbeddingProvider(model_name="all-MiniLM-L6-v2")
    assert provider.dimension == 384
    assert provider.model_name == "all-MiniLM-L6-v2"

    vec = asyncio.run(provider.embed_query("Test local embedding sentence."))
    assert len(vec) == 384
    norm = np.linalg.norm(np.array(vec, dtype=np.float32))
    assert abs(norm - 1.0) < 1e-4


def test_prevent_mixing_incompatible_vector_models():
    """
    CRITICAL REQUIREMENT: Prevent mixing vectors from incompatible models / dimensions.
    384-dimensional query must safely skip 1536-dimensional chunks without crashing.
    """
    embedder_384 = LocalSemanticEmbeddingProvider(dimension=384, model_name="all-minilm")
    embedder_1536 = LocalSemanticEmbeddingProvider(dimension=1536, model_name="text-embedding-3-small")

    # 384-dim query
    q_vec_384 = asyncio.run(embedder_384.embed_query("Which database does Vertex Docs use?"))

    # Compatible 384-dim candidate
    c_vec_384 = asyncio.run(embedder_384.embed_query("Vertex Docs uses PostgreSQL as its database."))
    candidate_compatible = ChunkCandidate(
        id="c-compat-384",
        chunk_index=0,
        page_number=1,
        heading="Database Architecture",
        content="Vertex Docs uses PostgreSQL as its database.",
        embedding_json=json.dumps(c_vec_384),
        embedding_model="all-minilm",
    )

    # Incompatible 1536-dim candidate (e.g. leftover from OpenAI index)
    c_vec_1536 = asyncio.run(embedder_1536.embed_query("Vertex Docs uses PostgreSQL as its database."))
    candidate_incompatible_dim = ChunkCandidate(
        id="c-incompat-1536",
        chunk_index=1,
        page_number=1,
        heading="Database Architecture",
        content="Vertex Docs uses PostgreSQL as its database.",
        embedding_json=json.dumps(c_vec_1536),
        embedding_model="text-embedding-3-small",
    )

    # Retrieval should score the 384 candidate and safely ignore the 1536 candidate
    results = vector_retriever.retrieve(
        query_embedding=q_vec_384,
        candidates=[candidate_compatible, candidate_incompatible_dim],
        query_model="all-minilm",
    )

    assert len(results) == 1
    scored_chunk, score = results[0]
    assert scored_chunk.id == "c-compat-384"
    assert score > 0.40


def test_ollama_chat_provider_grounding_and_refusal():
    """
    MILESTONE 12 TASK 2:
    Verify Ollama chat provider with qwen2.5:1.5b.
    Ensures grounded document answers with citations and refusal of out-of-scope questions.
    """
    embedder = get_embedding_provider()

    doc_text_p1 = "Vertex Docs encrypts offline files using AES-256-GCM in the Local Vault."
    doc_text_p2 = "The maximum allowed offline file size is exactly 25 Megabytes."

    v_p1 = asyncio.run(embedder.embed_texts([doc_text_p1]))[0]
    v_p2 = asyncio.run(embedder.embed_texts([doc_text_p2]))[0]

    chunk1 = ChunkCandidate(
        id="chunk-p1",
        chunk_index=0,
        page_number=1,
        heading="Local Vault Security",
        content=doc_text_p1,
        embedding_json=json.dumps(v_p1),
        embedding_model=embedder.model_name,
    )
    chunk2 = ChunkCandidate(
        id="chunk-p2",
        chunk_index=1,
        page_number=2,
        heading="Storage Policy",
        content=doc_text_p2,
        embedding_json=json.dumps(v_p2),
        embedding_model=embedder.model_name,
    )

    # 1. Grounded Question for Page 2
    res_p2 = asyncio.run(
        rag_service.answer_query(
            question="What is the maximum allowed offline file size?",
            candidates=[chunk1, chunk2],
        )
    )
    assert res_p2.grounded is True
    assert "25" in res_p2.answer and "Megabytes" in res_p2.answer
    assert any(c.page == 2 for c in res_p2.citations)
    assert "ollama" in res_p2.model_name or "local-grounded-rag" in res_p2.model_name

    # 2. Out-of-Scope Refusal (Zero Hallucination)
    res_unrelated = asyncio.run(
        rag_service.answer_query(
            question="What is the capital city of France?",
            candidates=[chunk1, chunk2],
        )
    )
    assert res_unrelated.grounded is False
    assert "cannot find this information" in res_unrelated.answer.lower()
    assert res_unrelated.citations == []


def test_reembed_api_endpoint():
    """
    MILESTONE 12 TASK 8:
    Verify /reembed endpoint refreshes candidate chunks to the active 384-dim model.
    """
    payload = {
        "document_id": "doc-reembed-test",
        "chunks": [
            {
                "id": "c1",
                "chunk_index": 0,
                "page_number": 1,
                "heading": "Intro",
                "content": "Vertex Docs local re-embedding test.",
                "embedding_json": json.dumps(new_list := [0.0] * 1536),  # Old 1536-dim vector
                "embedding_model": "text-embedding-3-small",
            }
        ],
    }
    headers = {
        "X-Internal-Secret": settings.INTERNAL_SERVICE_SECRET,
        "X-User-Id": "user-test",
    }

    res = client.post("/reembed", json=payload, headers=headers)
    assert res.status_code == 200
    data = res.json()
    assert data["document_id"] == "doc-reembed-test"
    assert data["total_reembedded"] == 1
    assert data["dimension"] == 384
    assert len(data["chunks"]) == 1
    assert len(data["chunks"][0]["embedding"]) == 384
