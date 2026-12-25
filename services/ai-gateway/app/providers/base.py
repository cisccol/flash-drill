from __future__ import annotations

from typing import Optional, Protocol

from app.schemas.bank import ClassifyRequest, ClassifyResponse
from app.schemas.knowledge import (
    KnowledgeExtractRequest, KnowledgeExtractResponse, KnowledgeQuizRequest, KnowledgeQuizResponse,
)
from app.schemas.ocr import OcrRequest, OcrResponse, OcrTag
from app.schemas.variants import VariantRequest, VariantResponse
from app.utils.chunking import canonical_tag_names, chunk_text, normalized_tag_name


class InvalidProviderResponse(Exception):
    """The upstream output still fails validation after a retry."""


class ProviderUnavailable(Exception):
    """The upstream service could not process the request."""


class ProviderTimeout(ProviderUnavailable):
    """The upstream service exceeded its time limit."""


class AIProvider(Protocol):
    async def analyze_ocr(self, request: OcrRequest) -> OcrResponse: ...
    async def generate_variants(self, request: VariantRequest) -> VariantResponse: ...
    async def extract_knowledge(self, request: KnowledgeExtractRequest) -> KnowledgeExtractResponse: ...
    async def generate_quiz(self, request: KnowledgeQuizRequest) -> KnowledgeQuizResponse: ...
    async def classify_bank(self, request: ClassifyRequest) -> ClassifyResponse: ...


def outline_chunks(request: KnowledgeExtractRequest, max_chars: int) -> list[Optional[str]]:
    if request.text_content is not None:
        return list(chunk_text(request.text_content, max_chars))
    return [None]


def canonicalize_ocr_tags(response: OcrResponse, existing_tags: list[str]) -> OcrResponse:
    existing = canonical_tag_names(existing_tags)
    tags = canonical_tag_names(tag.name for tag in response.knowledge_tags)
    return response.model_copy(update={
        "knowledge_tags": [
            OcrTag(name=existing.get(key, name), is_existing=key in existing)
            for key, name in tags.items()
        ],
    })


def resolve_quiz_tag(name: str, request: KnowledgeQuizRequest) -> Optional[str]:
    return canonical_tag_names(item.name for item in request.knowledge_items).get(normalized_tag_name(name))
