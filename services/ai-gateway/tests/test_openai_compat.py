from __future__ import annotations

import asyncio
import json
import logging
from types import SimpleNamespace
from unittest.mock import AsyncMock

import httpx
import pytest
from openai import APIConnectionError, APITimeoutError, AsyncOpenAI

from app.providers.base import InvalidProviderResponse, ProviderTimeout, ProviderUnavailable
from app.providers.openai_compat import OpenAICompatProvider
from app.schemas.bank import ClassifyRequest
from app.schemas.knowledge import KnowledgeExtractRequest, KnowledgeQuizRequest
from app.schemas.ocr import OcrRequest
from app.schemas.variants import VariantRequest
from app.utils.chunking import chunk_text

from conftest import BANK_BODY, OCR_BODY, OUTLINE_BODY, QUIZ_BODY, VARIANT_BODY, settings

PngHeader = "iVBORw0KGgo="
JpegHeader = "/9j/2Q=="


def _completion(payload, finish_reason="stop"):
    text = json.dumps(payload, ensure_ascii=False) if isinstance(payload, dict) else payload
    return SimpleNamespace(choices=[
        SimpleNamespace(finish_reason=finish_reason, message=SimpleNamespace(content=text)),
    ])


def _sdk(*responses):
    return SimpleNamespace(chat=SimpleNamespace(completions=SimpleNamespace(
        create=AsyncMock(side_effect=list(responses)),
    )))


def _provider(*, vision=None, text=None, **overrides):
    return OpenAICompatProvider(
        settings(**overrides),
        vision_client=vision if vision is not None else _sdk(),
        text_client=text if text is not None else _sdk(),
    )


def _ocr_payload():
    return {
        "stage": "junior_high", "subject": "math", "question_type": "short_answer", "difficulty": 2,
        "stem": r"求 \(x + 2 = 5\) 的解。", "options": [], "answer": "$x=3$",
        "analysis": r"\[\frac{6}{2\]", "knowledge_tags": [
            {"name": "一元一次方程", "is_existing": False}, {"name": " 一元一次方程 ", "is_existing": False},
            {"name": "移项", "is_existing": True},
        ],
        "has_figure": False, "confidence_note": "",
    }


def _question(**extra):
    return {
        "question_type": "short_answer", "difficulty": 3, "stem": r"计算 \(\frac62\)。",
        "options": [], "answer": "3", "analysis": r"除法 \[6/2 = 3\]。",
        "verification_steps": [r"反代 \(2 \cdot 3=6\)。"], "knowledge_tags": ["一元一次方程"],
        **extra,
    }


@pytest.mark.parametrize("invalid", [
    _completion("This is not JSON"),
    _completion({"stage": "university", "difficulty": 8}),
    _completion({"unexpected": True}, finish_reason="length"),
    _completion(None),
])
def test_ocr_retries_once_and_parses_fenced_json(invalid) -> None:
    valid = _completion("```json\n" + json.dumps(_ocr_payload(), ensure_ascii=False) + "\n```")
    vision = _sdk(invalid, valid)
    text = _sdk()
    provider = _provider(vision=vision, text=text)
    request = OcrRequest.model_validate({**OCR_BODY, "existing_tags": ["一元一次 方程", "一元一次方程"]})
    result = asyncio.run(provider.analyze_ocr(request))
    assert [(tag.name, tag.is_existing) for tag in result.knowledge_tags] == [("一元一次 方程", True), ("移项", False)]
    assert result.stem == "求 $x + 2 = 5$ 的解。"
    assert result.analysis == r"$$\frac{6}{2}$$"

    calls = vision.chat.completions.create.await_args_list
    assert len(calls) == 2
    first, second = [call.kwargs for call in calls]
    assert first["model"] == "qwen3-vl-plus"
    assert "ocr.analyze.v1" in first["messages"][0]["content"]
    assert "preceding output was invalid" in second["messages"][0]["content"]
    assert first["messages"][1] == second["messages"][1]
    parts = first["messages"][1]["content"]
    assert json.loads(parts[0]["text"])["existing_tags"] == ["一元一次 方程"]
    assert parts[1]["image_url"]["url"] == f"data:image/jpeg;base64,{JpegHeader}"
    text.chat.completions.create.assert_not_awaited()


def test_invalid_completion_twice_stops_without_leaking_output() -> None:
    vision = _sdk(_completion({"private": "do not echo"}), _completion("second invalid output"))
    with pytest.raises(InvalidProviderResponse) as failure:
        asyncio.run(_provider(vision=vision).analyze_ocr(OcrRequest.model_validate(OCR_BODY)))
    assert "private" not in str(failure.value)
    assert vision.chat.completions.create.await_count == 2


@pytest.mark.parametrize("upstream,expected", [
    (APITimeoutError, ProviderTimeout),
    (APIConnectionError, ProviderUnavailable),
])
def test_transport_failures_surface_without_schema_retry(upstream, expected) -> None:
    vision = _sdk(upstream(request=httpx.Request("POST", "https://upstream.example/v1/chat/completions")))
    with pytest.raises(expected):
        asyncio.run(_provider(vision=vision).analyze_ocr(OcrRequest.model_validate(OCR_BODY)))
    assert vision.chat.completions.create.await_count == 1


def test_variant_retry_enforces_count_and_available_figure() -> None:
    wrong = {"variants": [_question(reuse_original_figure=True), _question(reuse_original_figure=False)]}
    valid = {"variants": [_question(reuse_original_figure=False), _question(reuse_original_figure=False)]}
    text = _sdk(_completion(wrong), _completion(valid))
    result = asyncio.run(_provider(text=text).generate_variants(VariantRequest.model_validate(VARIANT_BODY)))
    assert text.chat.completions.create.await_count == 2
    assert len(result.variants) == 2
    assert not any(item.reuse_original_figure for item in result.variants)
    assert result.variants[0].ai_model_used == "deepseek-flash"
    assert result.variants[0].verification_steps == [r"反代 $2 \cdot 3=6$。"]


def test_quiz_retries_out_of_scope_topic_then_uses_exact_selected_name() -> None:
    payload = {**QUIZ_BODY, "count": 1}
    text = _sdk(
        _completion({"questions": [_question(source_tag_name="深度优先搜索")]}),
        _completion({"questions": [_question(source_tag_name="广度优先 搜索")]}),
    )
    result = asyncio.run(_provider(text=text).generate_quiz(KnowledgeQuizRequest.model_validate(payload)))
    assert text.chat.completions.create.await_count == 2
    assert result.questions[0].source_tag_name == "广度优先搜索"
    assert result.questions[0].difficulty == 3
    assert result.questions[0].ai_model_used == "deepseek-flash"


def _tag_completion(name, summary, exam_weight):
    return _completion({"extracted_tags": [{
        "name": name, "parent_name": None, "summary": summary, "exam_weight": exam_weight,
        "suggested_question_types": ["short_answer"],
    }]})


def test_long_outline_uses_chunked_text_calls_and_merges_duplicate_tags() -> None:
    text_content = "# 第一章\n\n" + ("第一段介绍基本定义。\n\n" * 6)
    chunks = chunk_text(text_content, 35)
    assert len(chunks) > 1
    text = _sdk(*[
        _tag_completion("Ｔａｙｌｏｒ 展开", r"整理 \(\sin x\) 展开与余项。", 3)
        if index else _tag_completion("taylor展开", "会写定义", 1)
        for index in range(len(chunks))
    ])
    vision = _sdk()
    provider = _provider(text=text, vision=vision, max_chunk_chars=35)
    request = KnowledgeExtractRequest.model_validate({
        **OUTLINE_BODY, "text_content": text_content, "existing_tags": ["Taylor展开"],
    })
    result = asyncio.run(provider.extract_knowledge(request))
    vision.chat.completions.create.assert_not_awaited()
    assert result.chunk_count == len(chunks)
    assert result.ai_model_used == "deepseek-flash"
    assert len(result.extracted_tags) == 1
    tag = result.extracted_tags[0]
    assert tag.name == "Taylor展开"
    assert tag.summary == r"整理 $\sin x$ 展开与余项。"
    assert tag.exam_weight == 3
    sent = [
        json.loads(call.kwargs["messages"][1]["content"]) for call in text.chat.completions.create.await_args_list
    ]
    assert [part["text_content"] for part in sent] == chunks
    assert [part["chunk_number"] for part in sent] == list(range(1, len(chunks) + 1))


def test_image_outline_sends_ordered_images_once_with_first_chunk() -> None:
    text_content = "微积分" * 15
    chunks = chunk_text(text_content, 25)
    vision = _sdk(_tag_completion("微积分", "读图", 2))
    text = _sdk(_tag_completion("微积分", "补充的重点摘要", 3))
    request = KnowledgeExtractRequest.model_validate({
        **OUTLINE_BODY,
        "source_type": "image_outline",
        "images_base64": [PngHeader, JpegHeader],
        "text_content": text_content,
    })
    result = asyncio.run(_provider(vision=vision, text=text, max_chunk_chars=25).extract_knowledge(request))
    assert result.chunk_count == 2
    assert result.ai_model_used == "qwen3-vl-plus"
    assert result.extracted_tags[0].summary == "补充的重点摘要"
    parts = vision.chat.completions.create.await_args.kwargs["messages"][1]["content"]
    assert json.loads(parts[0]["text"])["text_content"] == chunks[0]
    assert [part["image_url"]["url"] for part in parts[1:]] == [
        f"data:image/png;base64,{PngHeader}", f"data:image/jpeg;base64,{JpegHeader}",
    ]
    text_payload = json.loads(text.chat.completions.create.await_args.kwargs["messages"][1]["content"])
    assert text_payload["text_content"] == chunks[1]


def test_classification_retries_duplicate_indexes_and_preserves_imported_values() -> None:
    classified = {"stage": "university", "subject": "math", "question_type": "short_answer",
                  "difficulty": 3, "knowledge_tags": ["bfs"]}
    first = {**classified, "index": 0}
    second = {**classified, "index": 1}
    text = _sdk(_completion({"classifications": [first, first]}), _completion({"classifications": [second, first]}))
    result = asyncio.run(_provider(text=text).classify_bank(ClassifyRequest.model_validate(BANK_BODY)))
    assert text.chat.completions.create.await_count == 2
    assert [item.index for item in result.classifications] == [0, 1]
    assert result.classifications[0].subject == "cs"
    assert result.classifications[0].knowledge_tags == ["BFS"]
    assert result.classifications[1].question_type == "judge"


def test_real_sdk_serializes_openai_compatible_request_without_content_logs(caplog) -> None:
    async def run():
        def respond(request: httpx.Request) -> httpx.Response:
            assert request.url == httpx.URL("https://vision.example/compatible-mode/v1/chat/completions")
            assert request.headers["Authorization"] == "Bearer test-vision-key"
            payload = json.loads(request.content)
            assert payload["model"] == "test-vision"
            assert "client-study-tag" in payload["messages"][1]["content"][0]["text"]
            assert payload["messages"][1]["content"][1]["type"] == "image_url"
            return httpx.Response(200, json={
                "id": "completion-id", "object": "chat.completion", "created": 1, "model": "test-vision",
                "choices": [{"index": 0, "finish_reason": "stop", "message": {
                    "role": "assistant", "content": json.dumps(_ocr_payload()),
                }}],
            })

        async with httpx.AsyncClient(transport=httpx.MockTransport(respond)) as http:
            async with AsyncOpenAI(
                http_client=http, base_url="https://vision.example/compatible-mode/v1",
                api_key="test-vision-key", max_retries=0,
            ) as vision:
                result = await _provider(vision=vision, vision_model="test-vision").analyze_ocr(
                    OcrRequest.model_validate({**OCR_BODY, "existing_tags": ["client-study-tag"]}),
                )
                assert result.difficulty == 2

    with caplog.at_level(logging.DEBUG, logger="openai"):
        asyncio.run(run())
    assert "client-study-tag" not in caplog.text
    assert JpegHeader not in caplog.text
