import base64
from typing import Any, Dict, List, Optional
from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

from app.security.auth import verify_internal_secret
from app.services.layout_pdf_translator import (
    extract_layout_blocks,
    render_translated_pdf,
)

router = APIRouter(
    prefix="/api/v1/pdf/translate-layout",
    tags=["Layout Translation"],
    dependencies=[Depends(verify_internal_secret)],
)


class ExtractLayoutRequest(BaseModel):
    pdfBase64: str
    selectedPages: Optional[List[int]] = None


class RenderLayoutRequest(BaseModel):
    pdfBase64: str
    translatedBlocks: List[Dict[str, Any]]
    isRtl: bool = False


@router.post("/extract")
async def extract_layout(req: ExtractLayoutRequest):
    try:
        pdf_bytes = base64.b64decode(req.pdfBase64)
        return extract_layout_blocks(pdf_bytes, selected_pages=req.selectedPages)
    except Exception as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc


@router.post("/render")
async def render_layout(req: RenderLayoutRequest):
    try:
        pdf_bytes = base64.b64decode(req.pdfBase64)
        return render_translated_pdf(
            pdf_bytes,
            translated_blocks=req.translatedBlocks,
            is_rtl=req.isRtl,
        )
    except Exception as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc
