from __future__ import annotations

from fastapi import APIRouter, Depends

from app.providers.base import AIProvider
from app.schemas.bank import ClassifyRequest, ClassifyResponse

from .dependencies import get_provider

router = APIRouter(prefix="/bank", tags=["Question bank"])


@router.post("/classify", response_model=ClassifyResponse)
async def classify(body: ClassifyRequest, provider: AIProvider = Depends(get_provider)) -> ClassifyResponse:
    return await provider.classify_bank(body)
