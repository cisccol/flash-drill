from __future__ import annotations

import base64
import json
import logging
import re
from typing import Annotated, Callable, Optional, TypeVar

from openai import APIError, APIResponseValidationError, APITimeoutError, AsyncOpenAI
from openai.types.chat import ChatCompletionContentPartParam, ChatCompletionMessageParam
from pydantic import Field, ValidationError

from app.config import Settings
from app.prompts.classify import classify_prompt
from app.prompts.common import Prompt
from app.prompts.knowledge import outline_prompt, quiz_prompt
from app.prompts.ocr import ocr_prompt
from app.prompts.variants import variants_prompt
from app.schemas.bank import BankClassifications, ClassifiedQuestion, ClassifyRequest, ClassifyResponse
from app.schemas.common import ContractModel
from app.schemas.knowledge import (
    ExtractedTag, KnowledgeExtractRequest, KnowledgeExtractResponse, KnowledgeQuizRequest,
    KnowledgeQuizResponse, OutlineTags, QuizQuestion, QuizQuestionDraft,
)
from app.schemas.ocr import OcrRequest, OcrResponse
from app.schemas.variants import Variant, VariantDraft, VariantRequest, VariantResponse
from app.utils.chunking import deduplicate_tags, normalize_tag_names
from app.utils.latex import normalize_display_fields

from .base import (
    InvalidProviderResponse, ProviderTimeout, ProviderUnavailable, canonicalize_ocr_tags,
    outline_chunks, resolve_quiz_tag,
)

Model = TypeVar("Model", bound=ContractModel)
_FENCE = re.compile(r"^\s*\x60{3}(?:json)?[ \t]*\r?\n([\s\S]*?)\r?\n[ \t]*\x60{3}\s*$", re.IGNORECASE)


class VariantDrafts(ContractModel):
    variants: Annotated[list[VariantDraft], Field(min_length=1, max_length=5)]


class QuizDrafts(ContractModel):
    questions: Annotated[list[QuizQuestionDraft], Field(min_length=1, max_length=10)]


def _image_url(encoded: str) -> str:
    header = base64.b64decode(encoded[:16])
    if header.startswith(b"\x89PNG\r\n\x1a\n"):
        mime = "image/png"
    elif header.startswith(b"RIFF") and header[8:12] == b"WEBP":
        mime = "image/webp"
    else:
        mime = "image/jpeg"
    return f"data:{mime};base64,{encoded}"


def _structured_json(content: str) -> dict:
    fenced = _FENCE.fullmatch(content)
    value = json.loads(fenced.group(1) if fenced else content)
    if not isinstance(value, dict):
        raise ValueError("Expected a JSON object")
    return value


def _check_variants(request: VariantRequest, result: VariantDrafts) -> None:
    if len(result.variants) != request.count:
        raise ValueError("Variant count differs from the request")
    for variant in result.variants:
        if variant.reuse_original_figure and not request.source_mistake.has_figure:
            raise ValueError("No source figure is available")
        if request.difficulty_target is not None and variant.difficulty != request.difficulty_target:
            raise ValueError("Variant difficulty differs from the request")


def _check_quiz(request: KnowledgeQuizRequest, result: QuizDrafts) -> None:
    if len(result.questions) != request.count:
        raise ValueError("Quiz question count differs from the request")
    for question in result.questions:
        if resolve_quiz_tag(question.source_tag_name, request) is None:
            raise ValueError("Quiz question refers to an unselected topic")
        if question.question_type not in request.question_types or question.difficulty != request.difficulty:
            raise ValueError("Quiz question falls outside the requested type or difficulty")


def _merge_classification(
    request: ClassifyRequest, result: ClassifiedQuestion,
) -> ClassifiedQuestion:
    original = request.questions[result.index]
    metadata = original.model_dump(
        include={"stage", "subject", "question_type", "difficulty"}, exclude_none=True,
    )
    metadata["knowledge_tags"] = normalize_tag_names(
        original.knowledge_tags + result.knowledge_tags, request.existing_tags,
    )
    return result.model_copy(update=metadata)


class OpenAICompatProvider:
    def __init__(
        self, settings: Settings, *,
        vision_client: Optional[AsyncOpenAI] = None,
        text_client: Optional[AsyncOpenAI] = None,
    ) -> None:
        self.settings = settings
        # The SDK's debug records can contain the full request body or upstream error text.
        for name in ("openai", "openai._base_client", "openai._response"):
            logging.getLogger(name).setLevel(logging.WARNING)
        self.vision_client = vision_client if vision_client is not None else AsyncOpenAI(
            base_url=str(settings.vision_base_url),
            api_key=settings.vision_api_key.get_secret_value(),
            timeout=settings.ai_timeout_seconds,
            max_retries=0,
        )
        self.text_client = text_client if text_client is not None else AsyncOpenAI(
            base_url=str(settings.text_base_url),
            api_key=settings.text_api_key.get_secret_value(),
            timeout=settings.ai_timeout_seconds,
            max_retries=0,
        )
        self._owned_clients = [
            client for supplied, client in (
                (vision_client, self.vision_client), (text_client, self.text_client),
            ) if supplied is None
        ]

    async def aclose(self) -> None:
        for client in self._owned_clients:
            await client.close()

    async def _complete(
        self,
        prompt: Prompt,
        output: type[Model],
        *,
        images: Optional[list[str]] = None,
        check: Optional[Callable[[Model], None]] = None,
    ) -> Model:
        if images:
            client, model = self.vision_client, self.settings.vision_model
            content: list[ChatCompletionContentPartParam] = [{"type": "text", "text": prompt.user_data}]
            content.extend({"type": "image_url", "image_url": {"url": _image_url(image)}} for image in images)
            user_message: ChatCompletionMessageParam = {"role": "user", "content": content}
        else:
            client, model = self.text_client, self.settings.text_model
            user_message = {"role": "user", "content": prompt.user_data}

        schema = json.dumps(output.model_json_schema(), ensure_ascii=False, separators=(",", ":"))
        system = f"{prompt.version}\n{prompt.instructions}\nOutput JSON Schema:\n{schema}"
        for attempt in range(2):
            instructions = system
            if attempt:
                instructions += (
                    "\nThe preceding output was invalid or incomplete. Return one complete JSON "
                    "object matching the schema and the requested count, allowed fields, and constraints."
                )
            messages: list[ChatCompletionMessageParam] = [
                {"role": "system", "content": instructions}, user_message,
            ]
            try:
                response = await client.chat.completions.create(model=model, messages=messages)
            except APITimeoutError:
                raise ProviderTimeout from None
            except (APIResponseValidationError, json.JSONDecodeError):
                continue
            except APIError:
                raise ProviderUnavailable from None

            try:
                if not getattr(response, "choices", None) or response.choices[0].finish_reason != "stop":
                    raise ValueError("Missing or incomplete completion")
                content_text = response.choices[0].message.content
                if not isinstance(content_text, str):
                    raise ValueError("Missing completion text")
                result = output.model_validate(normalize_display_fields(_structured_json(content_text)))
                if check is not None:
                    check(result)
                return result
            except (ValidationError, ValueError, RecursionError):
                continue
        raise InvalidProviderResponse

    async def analyze_ocr(self, request: OcrRequest) -> OcrResponse:
        response = await self._complete(ocr_prompt(request), OcrResponse, images=[request.image_base64])
        return canonicalize_ocr_tags(response, request.existing_tags)

    async def generate_variants(self, request: VariantRequest) -> VariantResponse:
        drafts = await self._complete(
            variants_prompt(request), VariantDrafts, check=lambda output: _check_variants(request, output),
        )
        return VariantResponse(variants=[
            Variant.model_validate({
                **item.model_dump(),
                "knowledge_tags": normalize_tag_names(
                    item.knowledge_tags, request.existing_tags + request.source_mistake.knowledge_tags,
                ),
                "ai_model_used": self.settings.text_model,
            })
            for item in drafts.variants
        ])

    async def extract_knowledge(self, request: KnowledgeExtractRequest) -> KnowledgeExtractResponse:
        chunks = outline_chunks(request, self.settings.max_chunk_chars)
        tags: list[ExtractedTag] = []
        for index, chunk in enumerate(chunks, start=1):
            result = await self._complete(
                outline_prompt(request, chunk, index, len(chunks)),
                OutlineTags,
                images=request.images_base64 if index == 1 else None,
            )
            tags.extend(result.extracted_tags)
        return KnowledgeExtractResponse(
            extracted_tags=deduplicate_tags(tags, request.existing_tags),
            chunk_count=len(chunks),
            ai_model_used=self.settings.vision_model if request.images_base64 else self.settings.text_model,
        )

    async def generate_quiz(self, request: KnowledgeQuizRequest) -> KnowledgeQuizResponse:
        drafts = await self._complete(
            quiz_prompt(request), QuizDrafts, check=lambda output: _check_quiz(request, output),
        )
        selected_names = [item.name for item in request.knowledge_items]
        return KnowledgeQuizResponse(questions=[
            QuizQuestion.model_validate({
                **item.model_dump(),
                "source_tag_name": resolve_quiz_tag(item.source_tag_name, request),
                "knowledge_tags": normalize_tag_names(item.knowledge_tags, selected_names),
                "ai_model_used": self.settings.text_model,
            })
            for item in drafts.questions
        ])

    async def classify_bank(self, request: ClassifyRequest) -> ClassifyResponse:
        def check(result: BankClassifications) -> None:
            if sorted(item.index for item in result.classifications) != list(range(len(request.questions))):
                raise ValueError("Expected exactly one classification per input index")

        result = await self._complete(classify_prompt(request), BankClassifications, check=check)
        return ClassifyResponse(
            classifications=[
                _merge_classification(request, item)
                for item in sorted(result.classifications, key=lambda item: item.index)
            ],
            ai_model_used=self.settings.text_model,
        )
