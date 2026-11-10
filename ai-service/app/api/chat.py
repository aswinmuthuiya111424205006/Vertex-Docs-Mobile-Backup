from fastapi import APIRouter, Depends, HTTPException, status

from app.schemas.models import RagQueryRequest, RagQueryResponse
from app.security.auth import verify_internal_secret
from app.services.rag import rag_service

router = APIRouter(tags=["RAG Chat"])


@router.post("/rag/query", response_model=RagQueryResponse)
async def query_rag(
    request: RagQueryRequest,
    user_id: str = Depends(verify_internal_secret),
):
    """
    RAG Question-Answering Endpoint:
    1. Generates query embedding.
    2. Performs NumPy cosine similarity retrieval against candidates.
    3. Assembles prompt with exact provenance citations.
    4. Generates strictly grounded answer and citations.
    """
    try:
        response = await rag_service.answer_query(
            question=request.question,
            candidates=request.chunks,
            conversation_id=request.conversation_id,
            document_id=request.document_id,
        )
        return response
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Error executing RAG query: {str(e)}",
        )
