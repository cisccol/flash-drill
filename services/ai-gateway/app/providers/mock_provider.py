from __future__ import annotations

from app.schemas.bank import ClassifiedQuestion, ClassifyRequest, ClassifyResponse
from app.schemas.common import QuestionType
from app.schemas.knowledge import (
    ExtractedTag, KnowledgeExtractRequest, KnowledgeExtractResponse, KnowledgeQuizRequest,
    KnowledgeQuizResponse, QuizQuestion,
)
from app.schemas.ocr import OcrRequest, OcrResponse, OcrTag
from app.schemas.variants import GeneratedQuestion, Variant, VariantRequest, VariantResponse
from app.utils.chunking import deduplicate_tags, normalize_tag_names
from app.utils.latex import sanitize_latex

from .base import canonicalize_ocr_tags, outline_chunks

MOCK_MODEL = "mock"


def _mock_problem(question_type: QuestionType, difficulty: int, number: int) -> GeneratedQuestion:
    expression = f"$x + 2 = {number + 2}$"
    stem = f"求 {expression} 中的 $x$。"
    options: list[str] = []
    answer = str(number)
    if question_type in ("single_choice", "multi_choice"):
        options = [str(number), str(number + 1), str(number + 2), str(number + 3)]
        answer = "A"
        if question_type == "multi_choice":
            stem = f"{expression} 的解与哪些式子的值相等？"
            options[2] = f"${number * 2} / 2$"
            answer = "A,C"
    elif question_type == "judge":
        stem = f"$x = {number}$ 是 {expression} 的解。"
        answer = "true"
    elif question_type == "fill_blank":
        stem = f"若 {expression}，则 $x$ = ____。"
    elif question_type in ("short_answer", "essay"):
        stem += "写出求解和验算过程。"
    return GeneratedQuestion(
        question_type=question_type,
        difficulty=difficulty,
        stem=stem,
        options=options,
        answer=answer,
        analysis=f"等式两边同时减 $2$，得到 $x = {number}$。",
        verification_steps=[f"代入原式，左边为 ${number} + 2 = {number + 2}$。"],
        knowledge_tags=["一元一次方程"],
    )


class MockProvider:
    def __init__(self, max_chunk_chars: int = 3500) -> None:
        self.max_chunk_chars = max_chunk_chars

    async def analyze_ocr(self, request: OcrRequest) -> OcrResponse:
        response = OcrResponse(
            stage=request.stage_hint or "junior_high",
            subject=request.subject_hint or "math",
            question_type="short_answer",
            difficulty=2,
            stem="解方程 $2x + 3 = 11$。",
            options=[],
            answer="$x = 4$",
            analysis="两边先减 $3$ 再除以 $2$，得到 $x = 4$。",
            knowledge_tags=[OcrTag(name="一元一次方程", is_existing=False)],
            has_figure=False,
            confidence_note="Mock OCR fixture with a sample math problem.",
        )
        return canonicalize_ocr_tags(response, request.existing_tags)

    async def generate_variants(self, request: VariantRequest) -> VariantResponse:
        source = request.source_mistake
        variants = []
        for offset in range(request.count):
            problem = _mock_problem(source.question_type, request.difficulty_target or source.difficulty, offset + 3)
            variants.append(Variant.model_validate({
                **problem.model_dump(),
                "knowledge_tags": normalize_tag_names(
                    source.knowledge_tags or problem.knowledge_tags, request.existing_tags,
                ),
                "reuse_original_figure": False,
                "ai_model_used": MOCK_MODEL,
            }))
        return VariantResponse(variants=variants)

    async def extract_knowledge(self, request: KnowledgeExtractRequest) -> KnowledgeExtractResponse:
        chunks = outline_chunks(request, self.max_chunk_chars)
        tags: list[ExtractedTag] = []
        for chunk in chunks:
            if chunk is None:
                tags.append(ExtractedTag(
                    name=request.material_title[:80], parent_name=None,
                    summary="Mock fixture for an image outline.", exam_weight=2,
                    suggested_question_types=["short_answer", "single_choice"],
                ))
                continue
            parent: str | None = None
            chunk_tags: list[ExtractedTag] = []
            for raw_line in chunk.splitlines():
                line = raw_line.strip()
                if not line:
                    continue
                if line.startswith("#"):
                    parent = line.lstrip("#").strip()[:80] or parent
                    continue
                if line.startswith(("-", "*", "•")):
                    body = line[1:].strip()
                    weight = 3 if ("必考" in body or "核心" in body) else (1 if "了解" in body else 2)
                    sep = body.find("：") if "：" in body else body.find(":")
                    if 0 < sep < 36:
                        name = body[:sep].replace("**", "").strip()[:80]
                        summary = sanitize_latex(body[sep + 1:].strip()) or name
                    else:
                        name = body.replace("**", "").strip()[:80]
                        summary = sanitize_latex(body)
                    if name:
                        chunk_tags.append(ExtractedTag(
                            name=name, parent_name=parent, summary=summary, exam_weight=weight,
                            suggested_question_types=["single_choice", "short_answer"],
                        ))
            if chunk_tags:
                tags.extend(chunk_tags)
            else:
                lines = [line.strip("# \t-*") for line in chunk.splitlines()]
                name = next((line for line in lines if line), request.material_title)
                tags.append(ExtractedTag(
                    name=name[:80], parent_name=None, summary=sanitize_latex(chunk), exam_weight=2,
                    suggested_question_types=["short_answer", "single_choice"],
                ))
        return KnowledgeExtractResponse(
            extracted_tags=deduplicate_tags(tags, request.existing_tags),
            chunk_count=len(chunks), ai_model_used=MOCK_MODEL,
        )

    async def generate_quiz(self, request: KnowledgeQuizRequest) -> KnowledgeQuizResponse:
        questions = []
        for offset in range(request.count):
            item = request.knowledge_items[offset % len(request.knowledge_items)]
            question_type = request.question_types[offset % len(request.question_types)]
            if question_type in ("single_choice", "multi_choice"):
                stem = f"根据复习提纲，哪些表述符合「{item.name}」？"
                options = [item.summary, "无须考虑适用条件。", "在给出的条件下使用定义。", "与本课程无关。"]
                if question_type == "single_choice":
                    options.pop(2)
                answer = "A,C" if question_type == "multi_choice" else "A"
            elif question_type == "judge":
                stem = f"下列归纳符合「{item.name}」的复习提纲：{item.summary}"
                options, answer = [], "true"
            else:
                stem = f"回顾「{item.name}」的核心要点。"
                if question_type == "fill_blank":
                    stem = f"「{item.name}」的核心要点是 ____。"
                options, answer = [], item.summary
            questions.append(QuizQuestion(
                source_tag_name=item.name, question_type=question_type, difficulty=request.difficulty,
                stem=sanitize_latex(stem), options=[sanitize_latex(option) for option in options],
                answer=sanitize_latex(answer), analysis=sanitize_latex(item.summary),
                verification_steps=["对照复习提纲检查定义及适用条件。"],
                knowledge_tags=[item.name], ai_model_used=MOCK_MODEL,
            ))
        return KnowledgeQuizResponse(questions=questions)

    async def classify_bank(self, request: ClassifyRequest) -> ClassifyResponse:
        return ClassifyResponse(
            classifications=[
                ClassifiedQuestion(
                    index=index,
                    stage=item.stage or "other",
                    subject=item.subject or "other",
                    question_type=item.question_type or ("single_choice" if item.options else "short_answer"),
                    difficulty=item.difficulty or 2,
                    knowledge_tags=normalize_tag_names(item.knowledge_tags, request.existing_tags),
                )
                for index, item in enumerate(request.questions)
            ],
            ai_model_used=MOCK_MODEL,
        )
