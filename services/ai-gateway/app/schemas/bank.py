from __future__ import annotations

from typing import Annotated, Optional

from pydantic import Field

from .common import ContractModel, Difficulty, ExistingTags, NonBlank, QuestionType, Stage


class BankClassificationItem(ContractModel):
    stem: NonBlank
    external_id: Optional[NonBlank] = None
    stage: Optional[Stage] = None
    subject: Optional[NonBlank] = None
    question_type: Optional[QuestionType] = None
    difficulty: Optional[Difficulty] = None
    options: list[NonBlank] = Field(default_factory=list)
    answer: str = ""
    analysis: str = ""
    knowledge_tags: list[NonBlank] = Field(default_factory=list)


class QuestionImportItem(BankClassificationItem):
    stage: Stage
    subject: NonBlank
    question_type: QuestionType
    difficulty: Difficulty
    answer: NonBlank


class ClassifyRequest(ContractModel):
    questions: Annotated[list[BankClassificationItem], Field(min_length=1, max_length=10)]
    existing_tags: ExistingTags = Field(default_factory=list)


class ClassifiedQuestion(ContractModel):
    index: Annotated[int, Field(ge=0, le=9)]
    stage: Stage
    subject: NonBlank
    question_type: QuestionType
    difficulty: Difficulty
    knowledge_tags: list[NonBlank]


class BankClassifications(ContractModel):
    classifications: Annotated[list[ClassifiedQuestion], Field(min_length=1, max_length=10)]


class ClassifyResponse(BankClassifications):
    ai_model_used: NonBlank
