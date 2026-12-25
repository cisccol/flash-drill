from __future__ import annotations

from typing import Optional

from app.schemas.knowledge import KnowledgeExtractRequest, KnowledgeQuizRequest

from .common import QUESTION_FORMAT, TAG_REUSE, VERIFY, Prompt, build_prompt


def outline_prompt(
    request: KnowledgeExtractRequest, text: Optional[str], index: int, total: int,
) -> Prompt:
    return build_prompt(
        "knowledge.extract.v1",
        "Extract concrete study topics from this portion of the review outline. Preserve the "
        "course terminology and use chapter or topic names as parent_name (null for top level). "
        "Write concise recall-card summaries with key definitions, conditions, LaTeX formulas "
        "and common errors where applicable. Set exam_weight to 1 (recognition), 2 (frequent), "
        "or 3 (core), using emphasis in the outline when present. Suggest suitable question types. "
        "Read images in supplied order. Return [] for extracted_tags if there are no readable topics. "
        + TAG_REUSE,
        {
            "stage": request.stage,
            "subject": request.subject,
            "material_title": request.material_title,
            "source_type": request.source_type,
            "existing_tags": request.existing_tags,
            "text_content": text,
            "chunk_number": index,
            "chunk_count": total,
        },
    )


def quiz_prompt(request: KnowledgeQuizRequest) -> Prompt:
    return build_prompt(
        "knowledge.quiz.v1",
        "Generate exactly count self-test questions using only the supplied topics and summaries. "
        "Copy a selected topic's name as source_tag_name for every question and use the requested "
        "difficulty and only the allowed question_types. Spread questions across selected topics "
        "as count permits and prioritize higher exam weights. All problems must be complete "
        "with text and formulas alone. Never refer to unseen figures or course materials. "
        + QUESTION_FORMAT + VERIFY,
        request.model_dump(),
    )
