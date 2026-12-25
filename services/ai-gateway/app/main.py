from __future__ import annotations

from contextlib import asynccontextmanager
from typing import AsyncIterator, Optional

from fastapi import APIRouter, FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from starlette.exceptions import HTTPException
from starlette.responses import JSONResponse

from app.config import Settings
from app.errors import ErrorEnvelope, error_response
from app.middleware.auth_ratelimit import AuthRateLimitMiddleware, DailyQuota
from app.providers.base import AIProvider, InvalidProviderResponse, ProviderTimeout, ProviderUnavailable
from app.providers.mock_provider import MockProvider
from app.providers.openai_compat import OpenAICompatProvider
from app.routers import classify, health, knowledge, ocr, variants

_V1_ERRORS = {
    400: (ErrorEnvelope, "Missing or invalid device ID"),
    401: (ErrorEnvelope, "Missing or invalid app token"),
    422: (ErrorEnvelope, "Invalid request body"),
    429: (ErrorEnvelope, "Daily endpoint quota exhausted"),
    500: (ErrorEnvelope, "Internal gateway error"),
    502: (ErrorEnvelope, "Upstream error or invalid model output"),
    504: (ErrorEnvelope, "Upstream request timed out"),
}


def create_app(settings: Optional[Settings] = None, provider: Optional[AIProvider] = None) -> FastAPI:
    settings = settings if settings is not None else Settings()
    owned_provider = None
    if provider is None:
        if settings.ai_provider_mode == "mock":
            provider = MockProvider(settings.max_chunk_chars)
        else:
            owned_provider = OpenAICompatProvider(settings)
            provider = owned_provider

    @asynccontextmanager
    async def lifespan(_: FastAPI) -> AsyncIterator[None]:
        try:
            yield
        finally:
            if owned_provider is not None:
                await owned_provider.aclose()

    gateway = FastAPI(title="Smart Mistake Book AI Gateway", version="1.0.0", lifespan=lifespan,
                      redirect_slashes=False)
    gateway.state.provider = provider

    @gateway.exception_handler(RequestValidationError)
    async def invalid_body(request: Request, _: RequestValidationError) -> JSONResponse:
        return error_response(422, "validation_error", "Request body does not match the endpoint schema.",
                              request.state.request_id)

    @gateway.exception_handler(HTTPException)
    async def http_error(request: Request, exc: HTTPException) -> JSONResponse:
        code, message = {
            404: ("not_found", "Endpoint not found."),
            405: ("method_not_allowed", "Method not allowed for this endpoint."),
        }.get(exc.status_code, ("http_error", "The gateway could not process the request."))
        return error_response(exc.status_code, code, message, request.state.request_id, exc.headers)

    @gateway.exception_handler(InvalidProviderResponse)
    async def invalid_upstream(request: Request, _: InvalidProviderResponse) -> JSONResponse:
        return error_response(502, "invalid_provider_response", "AI output did not match the expected schema.",
                              request.state.request_id)

    @gateway.exception_handler(ProviderUnavailable)
    async def provider_unavailable(request: Request, _: ProviderUnavailable) -> JSONResponse:
        return error_response(502, "provider_unavailable", "The upstream AI service is unavailable.",
                              request.state.request_id)

    @gateway.exception_handler(ProviderTimeout)
    async def provider_timeout(request: Request, _: ProviderTimeout) -> JSONResponse:
        return error_response(504, "provider_timeout", "The upstream AI service timed out.",
                              request.state.request_id)

    gateway.add_middleware(AuthRateLimitMiddleware, settings=settings, quota=DailyQuota())
    gateway.add_middleware(
        CORSMiddleware,
        allow_origin_regex=r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$",
        allow_methods=["GET", "POST", "OPTIONS"],
        allow_headers=["Content-Type", "X-App-Token", "X-Device-Id"],
        expose_headers=["X-Request-Id", "X-RateLimit-Limit", "X-RateLimit-Remaining", "Retry-After"],
    )
    gateway.include_router(health.router)
    api = APIRouter(prefix="/v1", responses={
        status: {"model": schema, "description": description}
        for status, (schema, description) in _V1_ERRORS.items()
    })
    for router in (ocr.router, variants.router, knowledge.router, classify.router):
        api.include_router(router)
    gateway.include_router(api)
    return gateway


app = create_app()
