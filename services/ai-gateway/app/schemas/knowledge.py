from __future__ import annotations

from typing import Annotated, Literal, Optional

from pydantic import ConfigDict, Field, model_validator

from .common import (
    ContractModel, Difficulty, ExamWeight, ExistingTags, ImageBase64, NonBlank, QuestionType, Stage,
)
from .variants import GeneratedQuestion

SourceType = Literal["paste_text", "markdown", "txt", "excel", "image_outline"]


class KnowledgeExtractRequest(ContractModel):
    model_config = ConfigDict(json_schema_extra={
        "if": {"properties": {"source_type": {"const": "image_outline"}}},
        "then": {"required": ["images_base64"], "properties": {"images_base64": {"minItems": 1}}},
        "else": {
            "required": ["text_content"],
            "properties": {"text_content": {"type": "string"}, "images_base64": {"maxItems": 0}},
        },
    })

    stage: Stage
    subject: NonBlank
    material_title: NonBlank
    source_type: SourceType
    text_content: Optional[NonBlank] = None
    images_base64: Annotated[list[ImageBase64], Field(max_length=5)] = Field(default_factory=list)
    existing_tags: ExistingTags = Field(default_factory=list)

    @model_validator(mode="after")
    def validate_source(self) -> KnowledgeExtractRequest:
        if self.source_type == "image_outline":
            if not self.images_base64:
                raise ValueError("image outlines need at least one image")
        elif self.text_content is None or self.images_base64:
            raise ValueError("text sources need text and may not include images")
        return self


class ExtractedTag(ContractModel):
    name: NonBlank
    parent_name: Optional[NonBlank]
    summary: NonBlank
    exam_weight: ExamWeight
    suggested_question_types: list[QuestionType]


class OutlineTags(ContractModel):
    extracted_tags: list[ExtractedTag]


class KnowledgeExtractResponse(OutlineTags):
    chunk_count: Annotated[int, Field(ge=1)]
    ai_model_used: NonBlank


class KnowledgeItem(ContractModel):
    name: NonBlank
    summary: NonBlank
    exam_weight: ExamWeight


class KnowledgeQuizRequest(ContractModel):
    stage: Stage
    subject: NonBlank
    knowledge_items: Annotated[list[KnowledgeItem], Field(min_length=1, max_length=5)]
    question_types: Annotated[list[QuestionType], Field(min_length=1)]
    difficulty: Difficulty
    count: Annotated[int, Field(ge=1, le=10)]


class QuizQuestionDraft(GeneratedQuestion):
    source_tag_name: NonBlank


class QuizQuestion(QuizQuestionDraft):
    ai_model_used: NonBlank


class KnowledgeQuizResponse(ContractModel):
    questions: Annotated[list[QuizQuestion], Field(min_length=1, max_length=10)]
