from __future__ import annotations

from typing import Optional

from pydantic import Field

from .common import ContractModel, Difficulty, ExistingTags, ImageBase64, NonBlank, QuestionType, Stage


class OcrRequest(ContractModel):
    image_base64: ImageBase64
    stage_hint: Optional[Stage] = None
    subject_hint: Optional[NonBlank] = None
    existing_tags: ExistingTags = Field(default_factory=list)


class OcrTag(ContractModel):
    name: NonBlank
    is_existing: bool


class OcrResponse(ContractModel):
    stage: Stage
    subject: NonBlank
    question_type: QuestionType
    difficulty: Difficulty
    stem: NonBlank
    options: list[NonBlank]
    answer: str
    analysis: str
    knowledge_tags: list[OcrTag]
    has_figure: bool
    confidence_note: str
