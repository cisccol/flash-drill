from __future__ import annotations

import json

import pytest
from pydantic import ValidationError
from pydantic.json_schema import models_json_schema

from app.schemas.bank import ClassifyRequest, ClassifyResponse, QuestionImportItem
from app.schemas.knowledge import (
    ExtractedTag, KnowledgeExtractRequest, KnowledgeExtractResponse, KnowledgeQuizRequest, KnowledgeQuizResponse,
)
from app.schemas.ocr import OcrRequest, OcrResponse
from app.schemas.variants import VariantRequest, VariantResponse

from conftest import ROOT, VARIANT_BODY, contract_validator


@pytest.mark.parametrize("name,models", [
    ("ocr_analyze", (OcrRequest, OcrResponse)),
    ("generate_variants", (VariantRequest, VariantResponse)),
    ("knowledge_extract", (KnowledgeExtractRequest, KnowledgeExtractResponse)),
    ("knowledge_quiz", (KnowledgeQuizRequest, KnowledgeQuizResponse)),
    ("question_import", (ClassifyRequest, ClassifyResponse, QuestionImportItem)),
])
def test_contract_types_match_pydantic(name, models) -> None:
    refs, shared = models_json_schema([(model, "validation") for model in models])
    defs = contract_validator(name, "request").schema["$defs"]
    for model, key in zip(models, ("request", "response", "import_item")):
        assert defs[key] == refs[(model, "validation")]
    assert {key: defs[key] for key in shared["$defs"]} == shared["$defs"]


@pytest.mark.parametrize("count", [0, 6, "2", True])
def test_variant_counts_reject_out_of_range_and_non_integer(count) -> None:
    payload = {**VARIANT_BODY, "count": count}
    assert not contract_validator("generate_variants", "request").is_valid(payload)
    with pytest.raises(ValidationError):
        VariantRequest.model_validate(payload)


@pytest.mark.parametrize("image", ["", "abc", "ab-c", "data:image/jpeg;base64,/9j/2Q==", "/9j/2Q==\n"])
def test_image_requires_standard_base64_without_prefix_or_whitespace(image) -> None:
    payload = {"image_base64": image}
    assert not contract_validator("ocr_analyze", "request").is_valid(payload)
    with pytest.raises(ValidationError):
        OcrRequest.model_validate(payload)


def test_import_templates_match_the_documented_shapes() -> None:
    templates = ROOT / "docs" / "import-templates"
    questions = json.loads((templates / "questions_sample.json").read_text(encoding="utf-8"))
    contract_validator("question_import", "import_file").validate(questions)
    assert len({QuestionImportItem.model_validate(row).external_id for row in questions}) == len(questions)

    outline = json.loads((templates / "knowledge_outline_sample.json").read_text(encoding="utf-8"))
    for level in ("junior_high", "senior_high", "university"):
        assert {row["stage"] for row in questions} >= {level}
        assert any(material["stage"] == level for material in outline["materials"])
    for material in outline["materials"]:
        for item in material["knowledge_items"]:
            ExtractedTag.model_validate(item)
        KnowledgeQuizRequest.model_validate({
            "stage": material["stage"],
            "subject": material["subject"],
            "knowledge_items": [
                {key: item[key] for key in ("name", "summary", "exam_weight")}
                for item in material["knowledge_items"]
            ],
            "question_types": ["short_answer"],
            "difficulty": 3,
            "count": 1,
        })
