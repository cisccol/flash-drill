from __future__ import annotations

from app.schemas.bank import ClassifyRequest

from .common import TAG_REUSE, Prompt, build_prompt


def classify_prompt(request: ClassifyRequest) -> Prompt:
    return build_prompt(
        "bank.classify.v1",
        "Classify each imported question once. Return classifications in input order using "
        "the supplied zero-based index. Preserve any supplied stage, subject, question type, "
        "and difficulty, and infer the missing fields. Suggest knowledge_tags, keeping existing "
        "item tags where applicable. Use a custom subject string when the course needs one. "
        + TAG_REUSE,
        {
            "questions": [
                {"index": index, **item.model_dump(exclude_none=True)}
                for index, item in enumerate(request.questions)
            ],
            "existing_tags": request.existing_tags,
        },
    )
