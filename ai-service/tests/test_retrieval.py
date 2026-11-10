import json
import numpy as np
from app.schemas.models import ChunkCandidate
from app.services.retrieval import compute_cosine_similarity, vector_retriever


def test_compute_cosine_similarity():
    v1 = np.array([1.0, 0.0, 0.0], dtype=np.float32)
    v2 = np.array([1.0, 0.0, 0.0], dtype=np.float32)
    v3 = np.array([0.0, 1.0, 0.0], dtype=np.float32)

    assert pytest_approx(compute_cosine_similarity(v1, v2), 1.0)
    assert pytest_approx(compute_cosine_similarity(v1, v3), 0.0)


def pytest_approx(val, expected, tol=1e-5):
    return abs(val - expected) < tol


def test_vector_retriever_ranking_and_filtering():
    q_vec = [1.0, 0.0, 0.0]

    # Candidate 1: perfect match (1.0)
    c1 = ChunkCandidate(
        id="c1",
        chunk_index=0,
        page_number=1,
        heading="Introduction",
        content="Intro text",
        embedding_json=json.dumps([1.0, 0.0, 0.0]),
    )
    # Candidate 2: partial match (0.707)
    c2 = ChunkCandidate(
        id="c2",
        chunk_index=1,
        page_number=2,
        heading="Details",
        content="Detailed text",
        embedding_json=json.dumps([0.707, 0.707, 0.0]),
    )
    # Candidate 3: orthogonal match (0.0)
    c3 = ChunkCandidate(
        id="c3",
        chunk_index=2,
        page_number=3,
        heading="Unrelated",
        content="Unrelated text",
        embedding_json=json.dumps([0.0, 1.0, 0.0]),
    )

    results = vector_retriever.retrieve(
        query_embedding=q_vec,
        candidates=[c1, c2, c3],
        top_k=5,
        threshold=0.25,
    )

    # c3 should be filtered out by threshold 0.25
    assert len(results) == 2
    assert results[0][0].id == "c1"
    assert results[1][0].id == "c2"
    assert results[0][1] > results[1][1]
