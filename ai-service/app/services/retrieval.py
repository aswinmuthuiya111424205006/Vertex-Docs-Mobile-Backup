import json
import logging
from typing import List, Optional, Tuple
import numpy as np

from app.config import settings
from app.schemas.models import ChunkCandidate

logger = logging.getLogger(__name__)


def compute_cosine_similarity(vec_a: np.ndarray, vec_b: np.ndarray) -> float:
    """Compute cosine similarity between two 1D NumPy arrays."""
    norm_a = np.linalg.norm(vec_a)
    norm_b = np.linalg.norm(vec_b)
    if norm_a == 0.0 or norm_b == 0.0:
        return 0.0
    return float(np.dot(vec_a, vec_b) / (norm_a * norm_b))


def is_compatible_model(
    query_model: Optional[str],
    candidate_model: Optional[str],
    query_dim: int,
    candidate_dim: int,
) -> bool:
    """
    Enforce vector compatibility to prevent comparing vectors from incompatible models/spaces.
    Vectors must have identical dimensions and compatible model families.
    """
    # 1. Absolute dimension match requirement
    if query_dim != candidate_dim:
        return False

    # 2. If models are explicitly specified, verify family compatibility
    if query_model and candidate_model:
        qm = query_model.lower()
        cm = candidate_model.lower()

        # OpenAI models (1536 dims)
        is_q_openai = "openai" in qm or "text-embedding" in qm
        is_c_openai = "openai" in cm or "text-embedding" in cm
        if is_q_openai != is_c_openai:
            return False

        # MiniLM / Ollama 384 models
        is_q_384 = "minilm" in qm or "local" in qm or "ollama" in qm
        is_c_384 = "minilm" in cm or "local" in cm or "ollama" in cm
        if is_q_384 != is_c_384 and (is_q_openai or is_c_openai):
            return False

    return True


class VectorRetriever:
    """NumPy-based cosine similarity retrieval for document chunks with model compatibility validation."""

    def __init__(
        self,
        top_k: int = settings.TOP_K_RETRIEVAL,
        similarity_threshold: float = settings.SIMILARITY_THRESHOLD,
    ):
        self.top_k = top_k
        self.similarity_threshold = similarity_threshold

    def retrieve(
        self,
        query_embedding: List[float],
        candidates: List[ChunkCandidate],
        top_k: Optional[int] = None,
        threshold: Optional[float] = None,
        query_model: Optional[str] = None,
    ) -> List[Tuple[ChunkCandidate, float]]:
        """
        Rank candidate chunks by cosine similarity to query_embedding.
        Enforces strict dimension and model compatibility to prevent vector space contamination.
        Returns top_k chunks that meet or exceed similarity_threshold.
        """
        k = top_k if top_k is not None else self.top_k
        min_sim = threshold if threshold is not None else self.similarity_threshold

        if not candidates or not query_embedding:
            return []

        q_vec = np.array(query_embedding, dtype=np.float32)
        q_dim = len(q_vec)

        scored: List[Tuple[ChunkCandidate, float]] = []
        skipped_incompatible = 0

        for candidate in candidates:
            if not candidate.embedding_json:
                continue

            try:
                raw_vec = json.loads(candidate.embedding_json)
                if not isinstance(raw_vec, list) or len(raw_vec) == 0:
                    continue
                c_dim = len(raw_vec)

                # Compatibility enforcement: dimension + model family
                if not is_compatible_model(
                    query_model=query_model,
                    candidate_model=candidate.embedding_model,
                    query_dim=q_dim,
                    candidate_dim=c_dim,
                ):
                    skipped_incompatible += 1
                    logger.debug(
                        "Skipping chunk %s due to vector incompatibility (query_dim=%d, chunk_dim=%d, chunk_model=%s)",
                        candidate.id,
                        q_dim,
                        c_dim,
                        candidate.embedding_model,
                    )
                    continue

                c_vec = np.array(raw_vec, dtype=np.float32)
                sim = compute_cosine_similarity(q_vec, c_vec)
                if sim >= min_sim:
                    scored.append((candidate, sim))
            except Exception as e:
                logger.debug("Failed to score chunk %s: %s", candidate.id, e)
                continue

        if skipped_incompatible > 0:
            logger.info(
                "VectorRetriever: filtered out %d chunks with incompatible vector dimensions/models.",
                skipped_incompatible,
            )

        # Sort descending by score
        scored.sort(key=lambda x: x[1], reverse=True)

        return scored[:k]


vector_retriever = VectorRetriever()
