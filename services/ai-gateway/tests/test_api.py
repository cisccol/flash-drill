from __future__ import annotations

from datetime import datetime, timezone
from unittest.mock import AsyncMock

import pytest
from fastapi.testclient import TestClient

from app.main import create_app
from app.middleware import auth_ratelimit
from app.providers.base import InvalidProviderResponse, ProviderTimeout, ProviderUnavailable

from conftest import AUTH, BANK_BODY, CASES, OCR_BODY, OUTLINE_BODY, VARIANT_BODY, contract_validator, settings


def assert_error(response, status: int, code: str) -> None:
    assert response.status_code == status
    assert set(response.json()) == {"error"}
    error = response.json()["error"]
    assert set(error) == {"code", "message", "request_id"}
    assert error["code"] == code
    assert error["message"]
    assert error["request_id"] == response.headers["X-Request-Id"]


def test_health_is_public(client) -> None:
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}
    assert "X-RateLimit-Limit" not in response.headers


def test_localhost_cors_preflight_is_allowed(client) -> None:
    response = client.options(
        "/v1/ocr/analyze",
        headers={
            "Origin": "http://127.0.0.1:8088",
            "Access-Control-Request-Method": "POST",
            "Access-Control-Request-Headers": "content-type,x-app-token,x-device-id",
        },
    )
    assert response.status_code == 200
    assert response.headers["access-control-allow-origin"] == "http://127.0.0.1:8088"


@pytest.mark.parametrize("token", [None, "", "invalid"])
def test_auth_precedes_body_validation_and_quota(client, token) -> None:
    headers = {"X-Device-Id": AUTH["X-Device-Id"]}
    if token is not None:
        headers["X-App-Token"] = token
    response = client.post("/v1/ocr/analyze", headers=headers, json={})
    assert_error(response, 401, "unauthorized")
    assert "X-RateLimit-Remaining" not in response.headers
    assert response.headers["Cache-Control"] == "no-store"


def test_csv_access_codes_and_fail_closed_default(monkeypatch) -> None:
    monkeypatch.setenv("APP_ACCESS_CODES", " first, ,second ")
    from app.config import Settings

    config = Settings(_env_file=None, ai_provider_mode="mock")
    with TestClient(create_app(config)) as client:
        response = client.post(
            "/v1/ocr/analyze", headers={**AUTH, "X-App-Token": "second"}, json=OCR_BODY,
        )
        assert response.status_code == 200

    with TestClient(create_app(settings(app_access_codes=()))) as client:
        assert_error(client.post("/v1/ocr/analyze", headers=AUTH, json=OCR_BODY), 401, "unauthorized")
        assert client.get("/health").status_code == 200


@pytest.mark.parametrize("device", [None, "has spaces", "a" * 129])
def test_device_required(client, device) -> None:
    headers = {"X-App-Token": AUTH["X-App-Token"]}
    if device is not None:
        headers["X-Device-Id"] = device
    response = client.post("/v1/ocr/analyze", headers=headers, json=OCR_BODY)
    assert_error(response, 400, "invalid_device_id")
    assert "X-RateLimit-Limit" not in response.headers


def test_quota_is_per_device_per_endpoint_and_resets_in_utc(monkeypatch) -> None:
    now = datetime(2026, 12, 25, 23, 59, 58, tzinfo=timezone.utc)
    monkeypatch.setattr(auth_ratelimit, "utc_now", lambda: now)
    with TestClient(create_app(settings(ocr_daily_limit=1, variants_daily_limit=1))) as client:
        response = client.post("/v1/ocr/analyze", headers=AUTH, json=OCR_BODY)
        assert response.status_code == 200
        assert response.headers["X-RateLimit-Limit"] == "1"
        assert response.headers["X-RateLimit-Remaining"] == "0"
        blocked = client.post("/v1/ocr/analyze", headers=AUTH, json=OCR_BODY)
        assert_error(blocked, 429, "rate_limit_exceeded")
        assert blocked.headers["X-RateLimit-Limit"] == "1"
        assert blocked.headers["X-RateLimit-Remaining"] == "0"
        assert blocked.headers["Retry-After"] == "2"

        other_device = {**AUTH, "X-Device-Id": "device-two"}
        assert client.post("/v1/ocr/analyze", headers=other_device, json=OCR_BODY).status_code == 200
        assert client.post("/v1/variants/generate", headers=AUTH, json=VARIANT_BODY).status_code == 200
        assert_error(client.post("/v1/variants/generate", headers=AUTH, json=VARIANT_BODY),
                     429, "rate_limit_exceeded")

        now = datetime(2026, 12, 26, tzinfo=timezone.utc)
        assert client.post("/v1/ocr/analyze", headers=AUTH, json=OCR_BODY).status_code == 200
        assert client.post("/v1/variants/generate", headers=AUTH, json=VARIANT_BODY).status_code == 200


def test_zero_limit_does_not_call_provider() -> None:
    provider = AsyncMock()
    with TestClient(create_app(settings(bank_classify_daily_limit=0), provider)) as client:
        result = client.post("/v1/bank/classify", headers=AUTH, json=BANK_BODY)
        assert_error(result, 429, "rate_limit_exceeded")
        assert result.headers["X-RateLimit-Limit"] == "0"
        provider.classify_bank.assert_not_called()


@pytest.mark.parametrize("endpoint,schema,payload,limit", CASES)
def test_mock_endpoint_matches_shared_contract(client, endpoint, schema, payload, limit) -> None:
    contract_validator(schema, "request").validate(payload)
    response = client.post(endpoint, headers=AUTH, json=payload)
    assert response.status_code == 200
    assert response.headers["X-RateLimit-Limit"] == str(limit)
    assert response.headers["X-RateLimit-Remaining"] == str(limit - 1)
    data = response.json()
    contract_validator(schema, "response").validate(data)
    if schema == "ocr_analyze":
        assert data["knowledge_tags"] == [{"name": "一元一次 方程", "is_existing": True}]
    elif schema == "generate_variants":
        assert len(data["variants"]) == payload["count"]
        assert all(item["difficulty"] == 3 and item["ai_model_used"] == "mock" for item in data["variants"])
        assert len({item["stem"] for item in data["variants"]}) == payload["count"]
    elif schema == "knowledge_extract":
        assert data["chunk_count"] == 1
        assert data["extracted_tags"][0]["name"] == "定积分换元"
    elif schema == "knowledge_quiz":
        assert [item["question_type"] for item in data["questions"]] == payload["question_types"]
        assert {item["source_tag_name"] for item in data["questions"]} == {"广度优先搜索"}
    elif schema == "question_import":
        assert [item["index"] for item in data["classifications"]] == [0, 1]
        assert data["classifications"][0]["knowledge_tags"] == ["BFS"]


def test_image_outline_and_text_source_requirements(client) -> None:
    images = [OCR_BODY["image_base64"]] * 5
    body = {**OUTLINE_BODY, "source_type": "image_outline", "text_content": None, "images_base64": images}
    response = client.post("/v1/knowledge/extract", headers=AUTH, json=body)
    assert response.status_code == 200
    assert response.json()["chunk_count"] == 1
    for invalid in (
        {**body, "images_base64": []},
        {**body, "images_base64": images * 2},
        {**OUTLINE_BODY, "text_content": None},
        {**OUTLINE_BODY, "images_base64": images},
    ):
        assert not contract_validator("knowledge_extract", "request").is_valid(invalid)
        assert_error(client.post("/v1/knowledge/extract", headers=AUTH, json=invalid), 422, "validation_error")


def test_validation_and_unexpected_error_do_not_expose_request_content(client, caplog) -> None:
    marker = "private-study-material"
    invalid_body = {**OUTLINE_BODY, "text_content": marker, "extra": marker}
    validation = client.post("/v1/knowledge/extract", headers=AUTH, json=invalid_body)
    assert_error(validation, 422, "validation_error")
    assert validation.headers["X-RateLimit-Remaining"] == "9"

    provider = AsyncMock()
    provider.extract_knowledge.side_effect = RuntimeError(marker)
    with TestClient(create_app(settings(), provider)) as failing:
        unexpected = failing.post("/v1/knowledge/extract", headers=AUTH, json={**OUTLINE_BODY, "text_content": marker})
    assert_error(unexpected, 500, "internal_error")
    assert unexpected.headers["X-RateLimit-Remaining"] == "9"
    assert marker not in validation.text + unexpected.text + caplog.text


@pytest.mark.parametrize("exception,status,code", [
    (ProviderTimeout, 504, "provider_timeout"),
    (ProviderUnavailable, 502, "provider_unavailable"),
    (InvalidProviderResponse, 502, "invalid_provider_response"),
])
def test_upstream_error_mapping(exception, status, code) -> None:
    provider = AsyncMock()
    provider.analyze_ocr.side_effect = exception
    with TestClient(create_app(settings(), provider)) as client:
        response = client.post("/v1/ocr/analyze", headers=AUTH, json=OCR_BODY)
    assert_error(response, status, code)


def test_unrecognized_path_and_method_use_error_envelope(client) -> None:
    assert_error(client.get("/v1/no-such-route", headers=AUTH), 404, "not_found")
    denied = client.get("/v1/ocr/analyze", headers=AUTH)
    assert_error(denied, 405, "method_not_allowed")
    assert denied.headers["Allow"] == "POST"
