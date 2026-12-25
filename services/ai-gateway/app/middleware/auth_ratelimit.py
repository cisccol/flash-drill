from __future__ import annotations

import re
from datetime import date, datetime, time, timedelta, timezone
from hmac import compare_digest
from math import ceil
from threading import Lock
from typing import Callable, Optional
from uuid import uuid4

from starlette.datastructures import Headers, MutableHeaders
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.config import Settings
from app.errors import error_response

_DEVICE_ID = re.compile(r"[A-Za-z0-9._-]{1,128}")


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


class DailyQuota:
    def __init__(self, clock: Optional[Callable[[], datetime]] = None) -> None:
        self._clock = clock or utc_now
        self._day: Optional[date] = None
        self._used: dict[tuple[str, str], int] = {}
        self._lock = Lock()

    def consume(self, device: str, endpoint: str, limit: int) -> tuple[bool, int, int]:
        with self._lock:
            now = self._clock()
            today = now.date()
            if today != self._day:
                self._used.clear()
                self._day = today
            key = (device, endpoint)
            used = self._used.get(key, 0)
            if used >= limit:
                midnight = datetime.combine(today + timedelta(days=1), time.min, tzinfo=timezone.utc)
                return False, 0, ceil((midnight - now).total_seconds())
            self._used[key] = used + 1
            return True, limit - used - 1, 0


class AuthRateLimitMiddleware:
    def __init__(self, app: ASGIApp, settings: Settings, quota: DailyQuota) -> None:
        self.app = app
        self.quota = quota
        self._codes = tuple(code.get_secret_value().encode("ascii") for code in settings.app_access_codes)
        self._limits = {
            "/v1/ocr/analyze": settings.ocr_daily_limit,
            "/v1/variants/generate": settings.variants_daily_limit,
            "/v1/knowledge/extract": settings.knowledge_extract_daily_limit,
            "/v1/knowledge/quiz": settings.knowledge_quiz_daily_limit,
            "/v1/bank/classify": settings.bank_classify_daily_limit,
        }

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        request_id = str(uuid4())
        scope.setdefault("state", {})["request_id"] = request_id
        root_path = scope.get("root_path", "").rstrip("/")
        path = scope["path"]
        if root_path and path.startswith(root_path + "/"):
            path = path[len(root_path):]
        protected = path == "/v1" or path.startswith("/v1/")
        rate_headers: dict[str, str] = {}
        started = False

        async def with_headers(message: Message) -> None:
            nonlocal started
            if message["type"] == "http.response.start":
                started = True
                headers = MutableHeaders(scope=message)
                headers["X-Request-Id"] = request_id
                if protected:
                    headers["Cache-Control"] = "no-store"
                for name, value in rate_headers.items():
                    headers[name] = value
            await send(message)

        if protected:
            headers = Headers(scope=scope)
            tokens = headers.getlist("X-App-Token")
            token = tokens[0].encode("latin-1") if len(tokens) == 1 else b""
            if not any([compare_digest(token, code) for code in self._codes]):
                response = error_response(401, "unauthorized", "Missing or invalid app token.", request_id)
                await response(scope, receive, with_headers)
                return

            devices = headers.getlist("X-Device-Id")
            if len(devices) != 1 or not _DEVICE_ID.fullmatch(devices[0]):
                response = error_response(400, "invalid_device_id", "Missing or invalid device ID.", request_id)
                await response(scope, receive, with_headers)
                return

            limit = self._limits.get(path) if scope["method"] == "POST" else None
            if limit is not None:
                allowed, remaining, retry_after = self.quota.consume(devices[0], path, limit)
                rate_headers = {
                    "X-RateLimit-Limit": str(limit),
                    "X-RateLimit-Remaining": str(remaining),
                }
                if not allowed:
                    rate_headers["Retry-After"] = str(retry_after)
                    response = error_response(429, "rate_limit_exceeded", "Daily endpoint quota exhausted.", request_id)
                    await response(scope, receive, with_headers)
                    return

        try:
            await self.app(scope, receive, with_headers)
        except Exception:
            if started:
                raise
            # Return a static error so exception details cannot expose content or upstream messages.
            response = error_response(500, "internal_error", "The gateway could not process the request.", request_id)
            await response(scope, receive, with_headers)
