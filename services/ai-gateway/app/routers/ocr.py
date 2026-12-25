from __future__ import annotations

from fastapi import APIRouter, Depends

from app.providers.base import AIProvider
from app.schemas.ocr import OcrRequest, OcrResponse

from .dependencies import get_provider

router = APIRouter(prefix="/ocr", tags=["OCR"])


@router.post("/analyze", response_model=OcrResponse)
async def analyze(body: OcrRequest, provider: AIProvider = Depends(get_provider)) -> OcrResponse:
    return await provider.analyze_ocr(body)
