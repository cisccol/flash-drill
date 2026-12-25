from __future__ import annotations

from fastapi import APIRouter, Depends

from app.providers.base import AIProvider
from app.schemas.variants import VariantRequest, VariantResponse

from .dependencies import get_provider

router = APIRouter(prefix="/variants", tags=["Variants"])


@router.post("/generate", response_model=VariantResponse)
async def generate(body: VariantRequest, provider: AIProvider = Depends(get_provider)) -> VariantResponse:
    return await provider.generate_variants(body)
