from __future__ import annotations

from fastapi import APIRouter, Depends

from app.providers.base import AIProvider
from app.schemas.knowledge import (
    KnowledgeExtractRequest, KnowledgeExtractResponse, KnowledgeQuizRequest, KnowledgeQuizResponse,
)

from .dependencies import get_provider

router = APIRouter(prefix="/knowledge", tags=["Knowledge"])


@router.post("/extract", response_model=KnowledgeExtractResponse)
async def extract(
    body: KnowledgeExtractRequest, provider: AIProvider = Depends(get_provider),
) -> KnowledgeExtractResponse:
    return await provider.extract_knowledge(body)


@router.post("/quiz", response_model=KnowledgeQuizResponse)
async def quiz(body: KnowledgeQuizRequest, provider: AIProvider = Depends(get_provider)) -> KnowledgeQuizResponse:
    return await provider.generate_quiz(body)
