from __future__ import annotations

import re
from typing import Annotated, Literal, Optional

from pydantic import Field, HttpUrl, SecretStr, field_validator, model_validator
from pydantic_settings import BaseSettings, NoDecode, SettingsConfigDict

DailyLimit = Annotated[int, Field(ge=0)]


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    app_access_codes: Annotated[tuple[SecretStr, ...], NoDecode] = ()
    ai_provider_mode: Literal["mock", "openai_compat"] = "mock"

    vision_base_url: HttpUrl = HttpUrl("https://dashscope.aliyuncs.com/compatible-mode/v1")
    vision_model: str = Field(default="qwen3-vl-plus", min_length=1)
    vision_api_key: Optional[SecretStr] = None
    text_base_url: HttpUrl = HttpUrl("https://api.deepseek.com")
    text_model: str = Field(default="deepseek-flash", min_length=1)
    text_api_key: Optional[SecretStr] = None
    ai_timeout_seconds: float = Field(default=90.0, gt=0)

    ocr_daily_limit: DailyLimit = 30
    variants_daily_limit: DailyLimit = 20
    knowledge_extract_daily_limit: DailyLimit = 10
    knowledge_quiz_daily_limit: DailyLimit = 20
    bank_classify_daily_limit: DailyLimit = 20
    max_chunk_chars: int = Field(default=3500, ge=1)

    @field_validator("app_access_codes", mode="before")
    @classmethod
    def parse_access_codes(cls, value: object) -> object:
        if isinstance(value, str):
            return tuple(code.strip() for code in value.split(",") if code.strip())
        return value

    @field_validator("app_access_codes")
    @classmethod
    def check_access_codes(cls, codes: tuple[SecretStr, ...]) -> tuple[SecretStr, ...]:
        if any(not re.fullmatch(r"[!-~]+", code.get_secret_value()) or "," in code.get_secret_value()
               for code in codes):
            raise ValueError("Access codes must be visible ASCII and may not contain commas")
        return codes

    @model_validator(mode="after")
    def require_live_keys(self) -> Settings:
        if self.ai_provider_mode == "openai_compat":
            if not self.vision_api_key or not self.text_api_key:
                raise ValueError("OpenAI-compatible mode requires both VISION_API_KEY and TEXT_API_KEY")
        return self
