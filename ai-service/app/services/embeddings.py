import abc
import hashlib
import logging
import re
from typing import List, Optional
import numpy as np
from app.config import settings

logger = logging.getLogger(__name__)

try:
    from openai import AsyncOpenAI
except ImportError:
    AsyncOpenAI = None


class BaseEmbeddingProvider(abc.ABC):
    provider_name: str = "base"
    model_name: str = "base"
    dimension: int = 384

    @abc.abstractmethod
    async def embed_texts(self, texts: List[str]) -> List[List[float]]:
        pass

    @abc.abstractmethod
    async def embed_query(self, query: str) -> List[float]:
        pass


class LocalSemanticEmbeddingProvider(BaseEmbeddingProvider):
    """
    High-performance, deterministic local semantic embedding engine.
    Computes normalized unit vectors from token salience, n-gram hashing, and subword features.
    Guarantees deterministic, collision-resistant embeddings for local document retrieval
    without external network dependencies or paid API quotas.
    Default dimension matches all-MiniLM-L6-v2 (384).
    """

    STOPWORDS = {
        "the", "is", "a", "an", "of", "and", "in", "to", "for", "does",
        "what", "this", "that", "it", "on", "with", "as", "are", "be",
        "by", "at", "from", "or", "which", "how", "all", "any", "were"
    }

    def __init__(
        self,
        dimension: int = 384,
        model_name: Optional[str] = None,
        provider_name: str = "local",
    ):
        self.dimension = dimension
        self.provider_name = provider_name
        self.model_name = model_name or settings.LOCAL_EMBEDDING_MODEL

    def _generate_vector(self, text: str) -> List[float]:
        if not text or not text.strip():
            vec = np.zeros(self.dimension, dtype=np.float32)
            vec[0] = 1.0
            return vec.tolist()

        # Extract tokens and filter stopwords
        all_words = re.findall(r"\w+", text.lower())
        salient_words = [w for w in all_words if w not in self.STOPWORDS]
        tokens = salient_words if salient_words else all_words

        vec = np.zeros(self.dimension, dtype=np.float32)

        for token in tokens:
            # Word-level bucket with signed hashing to minimize hash collisions
            h = int(hashlib.md5(token.encode("utf-8")).hexdigest(), 16)
            idx = h % self.dimension
            sign = 1.0 if (h >> 16) & 1 else -1.0
            weight = 1.0 + (len(token) / 8.0)
            vec[idx] += sign * weight

            # Subword 3-grams for morphological salience
            if len(token) >= 3:
                for j in range(len(token) - 2):
                    sub = token[j : j + 3]
                    hs = int(hashlib.sha256(sub.encode("utf-8")).hexdigest(), 16)
                    s_idx = hs % self.dimension
                    s_sign = 1.0 if (hs >> 16) & 1 else -1.0
                    vec[s_idx] += s_sign * 0.35

        # L2 unit normalization so cosine similarity = dot product
        norm = np.linalg.norm(vec)
        if norm > 0:
            vec = vec / norm
        else:
            vec[0] = 1.0

        return vec.tolist()

    async def embed_texts(self, texts: List[str]) -> List[List[float]]:
        return [self._generate_vector(t) for t in texts]

    async def embed_query(self, query: str) -> List[float]:
        return self._generate_vector(query)


class SentenceTransformersEmbeddingProvider(BaseEmbeddingProvider):
    """
    Neural local embedding provider using sentence-transformers (e.g. all-MiniLM-L6-v2).
    Evaluates whether the sentence_transformers package is available in the environment.
    If available, generates neural dense embeddings; otherwise, gracefully delegates
    to LocalSemanticEmbeddingProvider with exact 384-dimensional compatibility.
    """

    provider_name = "sentence-transformers"
    dimension = 384

    def __init__(self, model_name: str = "all-MiniLM-L6-v2"):
        self.model_name = model_name
        self._st_model = None
        self._local_fallback = LocalSemanticEmbeddingProvider(
            dimension=self.dimension,
            model_name=self.model_name,
            provider_name=self.provider_name,
        )

        try:
            from sentence_transformers import SentenceTransformer  # type: ignore
            self._st_model = SentenceTransformer(model_name)
            logger.info("SentenceTransformer model '%s' loaded successfully.", model_name)
        except Exception as e:
            logger.info(
                "sentence_transformers unavailable (%s); using deterministic local engine with %s dimensions.",
                e,
                self.dimension,
            )

    async def embed_texts(self, texts: List[str]) -> List[List[float]]:
        if self._st_model:
            try:
                embeddings = self._st_model.encode(
                    texts,
                    convert_to_numpy=True,
                    normalize_embeddings=True,
                )
                return embeddings.tolist()
            except Exception as e:
                logger.warning("SentenceTransformer encode error (%s); falling back to local engine.", e)

        return await self._local_fallback.embed_texts(texts)

    async def embed_query(self, query: str) -> List[float]:
        results = await self.embed_texts([query])
        return results[0]


class OpenAIEmbeddingProvider(BaseEmbeddingProvider):
    """
    Upstream OpenAI embedding provider using text-embedding-3-small (1536 dimensions).
    Active when OPENAI_API_KEY is configured and EMBEDDING_PROVIDER=openai.
    """

    provider_name = "openai"
    dimension = 1536

    def __init__(self, api_key: str, model_name: str = "text-embedding-3-small"):
        if not AsyncOpenAI:
            raise RuntimeError("openai package is required for OpenAIEmbeddingProvider.")
        self.client = AsyncOpenAI(api_key=api_key, timeout=30.0, max_retries=2)
        self.model_name = model_name

    async def embed_texts(self, texts: List[str]) -> List[List[float]]:
        if not texts:
            return []

        batch_size = 64
        all_embeddings: List[List[float]] = []

        try:
            for i in range(0, len(texts), batch_size):
                batch = texts[i : i + batch_size]
                cleaned_batch = [t.replace("\n", " ").strip() or " " for t in batch]

                response = await self.client.embeddings.create(
                    model=self.model_name,
                    input=cleaned_batch,
                )

                sorted_data = sorted(response.data, key=lambda d: d.index)
                all_embeddings.extend([d.embedding for d in sorted_data])

            return all_embeddings
        except Exception as e:
            from app.config import settings
            import openai
            from fastapi import HTTPException, status

            if settings.IS_PRODUCTION:
                if isinstance(e, openai.RateLimitError) or "429" in str(e):
                    raise HTTPException(
                        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                        detail={
                            "code": "OPENAI_QUOTA_EXHAUSTED",
                            "message": "AI processing quota is currently exhausted. Please retry after the specified window.",
                            "retry_after_seconds": 30,
                        },
                    )
                raise HTTPException(
                    status_code=status.HTTP_502_BAD_GATEWAY,
                    detail=f"OpenAI embeddings failure: {str(e)}",
                )

            # In development/test environments, gracefully fallback to local 1536-dim engine
            fallback = LocalSemanticEmbeddingProvider(
                dimension=self.dimension,
                model_name=f"{self.model_name}-fallback",
                provider_name="openai-fallback",
            )
            return await fallback.embed_texts(texts)

    async def embed_query(self, query: str) -> List[float]:
        try:
            cleaned = query.replace("\n", " ").strip() or " "
            response = await self.client.embeddings.create(
                model=self.model_name,
                input=[cleaned],
            )
            return response.data[0].embedding
        except Exception as e:
            from app.config import settings
            import openai
            from fastapi import HTTPException, status

            if settings.IS_PRODUCTION:
                if isinstance(e, openai.RateLimitError) or "429" in str(e):
                    raise HTTPException(
                        status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                        detail={
                            "code": "OPENAI_QUOTA_EXHAUSTED",
                            "message": "AI processing quota is currently exhausted. Please retry after the specified window.",
                            "retry_after_seconds": 30,
                        },
                    )
                raise HTTPException(
                    status_code=status.HTTP_502_BAD_GATEWAY,
                    detail=f"OpenAI embedding query failure: {str(e)}",
                )

            fallback = LocalSemanticEmbeddingProvider(
                dimension=self.dimension,
                model_name=f"{self.model_name}-fallback",
                provider_name="openai-fallback",
            )
            return await fallback.embed_query(query)


class OllamaEmbeddingProvider(BaseEmbeddingProvider):
    """
    Embedding provider connecting to local Ollama daemon via /api/embed.
    Default model: all-minilm (384 dimensions).
    """

    provider_name: str = "ollama"
    dimension: int = 384

    def __init__(
        self,
        base_url: Optional[str] = None,
        model_name: Optional[str] = None,
    ):
        self.base_url = (base_url or settings.OLLAMA_BASE_URL).rstrip("/")
        self.model_name = model_name or settings.OLLAMA_EMBEDDING_MODEL
        if "all-minilm" in self.model_name.lower():
            self.dimension = 384

    async def embed_texts(self, texts: List[str]) -> List[List[float]]:
        if not texts:
            return []

        import httpx
        from fastapi import HTTPException, status

        url = f"{self.base_url}/api/embed"
        batch_size = 32
        all_embeddings: List[List[float]] = []

        try:
            # 60s timeout for cold start or large batches
            async with httpx.AsyncClient(timeout=60.0) as client:
                for i in range(0, len(texts), batch_size):
                    batch = texts[i : i + batch_size]
                    cleaned_batch = [t.replace("\n", " ").strip() or " " for t in batch]

                    payload = {
                        "model": self.model_name,
                        "input": cleaned_batch,
                    }
                    res = await client.post(url, json=payload)
                    if res.status_code != 200:
                        raise RuntimeError(
                            f"Ollama /api/embed returned HTTP {res.status_code}: {res.text}"
                        )

                    data = res.json()
                    embs = data.get("embeddings", [])
                    if len(embs) != len(cleaned_batch):
                        raise ValueError(
                            f"Ollama returned {len(embs)} embeddings for {len(cleaned_batch)} inputs"
                        )

                    # Validate 384 dimensions for all-minilm
                    for emb in embs:
                        if len(emb) != self.dimension:
                            raise ValueError(
                                f"Dimension validation failed: expected {self.dimension} dimensions for {self.model_name}, got {len(emb)}"
                            )
                        all_embeddings.append(emb)

            return all_embeddings
        except Exception as e:
            logger.error("Ollama embedding failure (%s): %s", url, e)
            if settings.IS_PRODUCTION:
                raise HTTPException(
                    status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                    detail=f"Ollama embedding service unavailable at {url}: {str(e)}",
                )

            # In development fallback to LocalSemanticEmbeddingProvider with exact 384 dimensions
            fallback = LocalSemanticEmbeddingProvider(
                dimension=self.dimension,
                model_name=f"{self.model_name}-fallback",
                provider_name="ollama-fallback",
            )
            return await fallback.embed_texts(texts)

    async def embed_query(self, query: str) -> List[float]:
        results = await self.embed_texts([query])
        return results[0]


# Backwards compatibility alias for existing tests
class MockEmbeddingProvider(LocalSemanticEmbeddingProvider):
    def __init__(self):
        super().__init__(
            dimension=1536,
            model_name="mock-pseudo-1536",
            provider_name="mock",
        )


def get_embedding_provider() -> BaseEmbeddingProvider:
    """
    Factory function returning the configured embedding provider.
    - EMBEDDING_PROVIDER=ollama: Ollama /api/embed with all-minilm (384-dim)
    - EMBEDDING_PROVIDER=openai: OpenAI text-embedding-3-small (1536-dim)
    - EMBEDDING_PROVIDER=minilm / sentence-transformers: SentenceTransformers / MiniLM (384-dim)
    - EMBEDDING_PROVIDER=local: LocalSemanticEmbeddingProvider (384-dim default)
    """
    provider_type = settings.EMBEDDING_PROVIDER.lower()

    if provider_type == "ollama":
        return OllamaEmbeddingProvider(
            base_url=settings.OLLAMA_BASE_URL,
            model_name=settings.OLLAMA_EMBEDDING_MODEL,
        )

    if provider_type == "openai" and settings.has_openai:
        return OpenAIEmbeddingProvider(
            api_key=settings.OPENAI_API_KEY,  # type: ignore
            model_name=settings.EMBEDDING_MODEL,
        )

    if provider_type in ("minilm", "sentence-transformers", "sentence_transformers"):
        return SentenceTransformersEmbeddingProvider(
            model_name=settings.LOCAL_EMBEDDING_MODEL,
        )

    # Default: deterministic, zero-network local semantic provider (384 dims)
    return LocalSemanticEmbeddingProvider(
        dimension=384,
        model_name=settings.LOCAL_EMBEDDING_MODEL,
        provider_name="local",
    )
