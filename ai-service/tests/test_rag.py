import asyncio
import json
import pytest
from app.schemas.models import ChunkCandidate
from app.services.rag import rag_service, extract_citations_from_context


def test_rag_with_no_candidates():
    response = asyncio.run(
        rag_service.answer_query(
            question="What is Vertex Docs?",
            candidates=[],
        )
    )
    assert response.grounded is False
    assert "No document chunks are available" in response.answer
    assert response.citations == []


def test_rag_with_mock_embedding_retrieval():
    from app.services.embeddings import get_embedding_provider

    embedder = get_embedding_provider()
    q_vec = asyncio.run(embedder.embed_texts(["What is Vertex Docs?"]))[0]

    c1 = ChunkCandidate(
        id="chunk-1",
        chunk_index=0,
        page_number=3,
        heading="Product Overview",
        content="Vertex Docs is a private document management mobile application with local vault storage.",
        embedding_json=json.dumps(q_vec),  # exact match
        embedding_model=embedder.model_name,
    )

    response = asyncio.run(
        rag_service.answer_query(
            question="What is Vertex Docs?",
            candidates=[c1],
        )
    )

    assert response.grounded is True
    assert len(response.citations) > 0
    assert response.citations[0].page == 3
    assert "Vertex Docs" in response.answer

