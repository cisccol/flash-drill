from __future__ import annotations

from app.schemas.variants import VariantRequest

from .common import QUESTION_FORMAT, TAG_REUSE, VERIFY, Prompt, build_prompt


def variants_prompt(request: VariantRequest) -> Prompt:
    return build_prompt(
        "variants.generate.v1",
        "Generate exactly count distinct practice problems targeting the source mistake's concepts. "
        "Match difficulty_target if provided. Every problem must be solvable from its own text "
        "and formulas unless reuse_original_figure is true. This flag is allowed only when "
        "source_mistake.has_figure is true and the existing figure can support the changed question. "
        "Only reference figure details explicitly given in the source. Never invent an unseen "
        "diagram, its labels, or measurements. If uncertain, write a self-contained problem. "
        + QUESTION_FORMAT + TAG_REUSE + VERIFY,
        request.model_dump(exclude_none=True),
    )
