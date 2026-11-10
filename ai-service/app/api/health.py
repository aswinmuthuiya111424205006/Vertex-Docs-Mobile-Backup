from fastapi import APIRouter
from app.config import settings
from app.services.embeddings import get_embedding_provider

router = APIRouter(tags=["Health"])


@router.get("/health")
async def health_check():
    """Health and diagnostic endpoint for container probes and API gateway checks."""
    embedder = get_embedding_provider()
    return {
        "status": "healthy",
        "service": "vertex-docs-ai-service",
        "version": "1.0.0",
        "ai_provider": settings.AI_PROVIDER,
        "embedding_provider": settings.EMBEDDING_PROVIDER,
        "has_openai": settings.has_openai,
        "embedding_model": embedder.model_name,
        "embedding_dimension": embedder.dimension,
        "chat_model": settings.active_chat_model,
        "local_llm_base_url": settings.LOCAL_LLM_BASE_URL,
    }
