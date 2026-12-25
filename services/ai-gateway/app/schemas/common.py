from __future__ import annotations

from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field

Stage = Literal["primary", "junior_high", "senior_high", "university", "other"]
QuestionType = Literal["single_choice", "multi_choice", "judge", "fill_blank", "short_answer", "essay"]
Difficulty = Annotated[int, Field(ge=1, le=5)]
ExamWeight = Annotated[int, Field(ge=1, le=3)]
NonBlank = Annotated[str, Field(min_length=1, pattern=r"\S")]
ImageBase64 = Annotated[str, Field(
    min_length=4,
    pattern=r"^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$",
    json_schema_extra={"contentEncoding": "base64", "not": {"pattern": r"\s"}},
)]
ExistingTags = Annotated[list[NonBlank], Field(max_length=60)]


class ContractModel(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
