from __future__ import annotations

from typing import Optional

from pydantic import BaseModel
from starlette.responses import JSONResponse


class ErrorDetail(BaseModel):
    code: str
    message: str
    request_id: str


class ErrorEnvelope(BaseModel):
    error: ErrorDetail


def error_response(
    status: int, code: str, message: str, request_id: str, headers: Optional[dict[str, str]] = None,
) -> JSONResponse:
    error = ErrorEnvelope(error=ErrorDetail(code=code, message=message, request_id=request_id))
    return JSONResponse(error.model_dump(), status_code=status, headers=headers)
