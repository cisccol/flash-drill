from __future__ import annotations

from app.schemas.ocr import OcrRequest

from .common import QUESTION_FORMAT, TAG_REUSE, Prompt, build_prompt


def ocr_prompt(request: OcrRequest) -> Prompt:
    return build_prompt(
        "ocr.analyze.v1",
        "Transcribe one cropped question and identify its stage, subject, type, and difficulty "
        "from 1 to 5. Use stage_hint and subject_hint when consistent with the image. "
        "Preserve the stem and options; solve the question if the available text and figure suffice. "
        "Use has_figure for diagrams, graphs, or tables. Describe any ambiguity or unreadable parts "
        "in confidence_note and leave answer or analysis empty when they cannot be determined. "
        + QUESTION_FORMAT + TAG_REUSE
        + "Set is_existing only for names taken from existing_tags.",
        request.model_dump(exclude={"image_base64"}, exclude_none=True),
    )
