from __future__ import annotations

from typing import Annotated, Optional

from pydantic import Field

from .common import ContractModel, Difficulty, ExistingTags, NonBlank, QuestionType, Stage


class SourceMistake(ContractModel):
    stage: Stage
    subject: NonBlank
    question_type: QuestionType
    difficulty: Difficulty
    stem: NonBlank
    options: list[NonBlank] = Field(default_factory=list)
    answer: str = ""
    analysis: str = ""
    knowledge_tags: list[NonBlank] = Field(default_factory=list)
    has_figure: bool = False


class VariantRequest(ContractModel):
    source_mistake: SourceMistake
    count: Annotated[int, Field(ge=1, le=5)]
    difficulty_target: Optional[Difficulty] = None
    existing_tags: ExistingTags = Field(default_factory=list)


class GeneratedQuestion(ContractModel):
    question_type: QuestionType
    difficulty: Difficulty
    stem: NonBlank
    options: list[NonBlank]
    answer: NonBlank
    analysis: NonBlank
    verification_steps: Annotated[list[NonBlank], Field(min_length=1)]
    knowledge_tags: list[NonBlank]


class VariantDraft(GeneratedQuestion):
    reuse_original_figure: bool


class Variant(VariantDraft):
    ai_model_used: NonBlank


class VariantResponse(ContractModel):
    variants: Annotated[list[Variant], Field(min_length=1, max_length=5)]
