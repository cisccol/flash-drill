from __future__ import annotations

import json
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from jsonschema import Draft202012Validator

from app.config import Settings
from app.main import create_app

ROOT = Path(__file__).resolve().parents[3]
AUTH = {"X-App-Token": "test-token", "X-Device-Id": "fd1e8b10-841c-4cab-969d-4fab47f1a480"}
OCR_BODY = {"image_base64": "/9j/2Q==", "existing_tags": ["一元一次 方程"]}
VARIANT_BODY = {
    "source_mistake": {
        "stage": "junior_high", "subject": "math", "question_type": "short_answer",
        "difficulty": 1, "stem": "Solve $x+1=4$.", "knowledge_tags": ["一元一次方程"],
    },
    "count": 2, "difficulty_target": 3,
}
OUTLINE_BODY = {
    "stage": "university", "subject": "高等数学上", "material_title": "期末提纲",
    "source_type": "markdown", "text_content": "# 定积分换元\n\n转换微分和上下限。",
}
QUIZ_BODY = {
    "stage": "university", "subject": "cs",
    "knowledge_items": [{"name": "广度优先搜索", "summary": "按层遍历，入队即标记。", "exam_weight": 3}],
    "question_types": ["short_answer", "judge"], "difficulty": 3, "count": 2,
}
BANK_BODY = {
    "questions": [
        {"stem": "State the BFS queue invariant.", "subject": "cs", "knowledge_tags": ["ＢＦＳ"]},
        {"stem": "Is $7$ a prime number?", "question_type": "judge"},
    ],
    "existing_tags": ["BFS"],
}
CASES = [
    ("/v1/ocr/analyze", "ocr_analyze", OCR_BODY, 30),
    ("/v1/variants/generate", "generate_variants", VARIANT_BODY, 20),
    ("/v1/knowledge/extract", "knowledge_extract", OUTLINE_BODY, 10),
    ("/v1/knowledge/quiz", "knowledge_quiz", QUIZ_BODY, 20),
    ("/v1/bank/classify", "question_import", BANK_BODY, 20),
]


def settings(**overrides):
    return Settings(_env_file=None, **({"app_access_codes": ("test-token",), "ai_provider_mode": "mock"} | overrides))


def contract_validator(name: str, section: str) -> Draft202012Validator:
    schema = json.loads((ROOT / "contracts" / f"{name}.schema.json").read_text(encoding="utf-8"))
    Draft202012Validator.check_schema(schema)
    return Draft202012Validator({
        "$schema": schema["$schema"], "$defs": schema["$defs"], "$ref": f"#/$defs/{section}",
    })


@pytest.fixture
def client():
    with TestClient(create_app(settings())) as test_client:
        yield test_client
