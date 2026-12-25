from __future__ import annotations

import re
from typing import Any

_SPANS = re.compile(
    r"(?<!\x60)(?P<ticks>\x60+)(?!\x60)[\s\S]*?(?<!\x60)(?P=ticks)(?!\x60)"
    r"|(?<!\\)\\\[(?P<bracket>[\s\S]*?)(?<!\\)\\\]"
    r"|(?<!\\)\\\((?P<paren>[^\n]*?)(?<!\\)\\\)"
    r"|(?<![\\$])\$\$(?!\$)(?P<display>[\s\S]*?)(?<![\\$])\$\$(?!\$)"
    r"|(?<![\\$])\$(?!\$)(?P<inline>(?:\\[^\n]|[^$\\\n])+)(?<!\\)\$(?!\$)"
)
_DANGLING = re.compile(
    r"(?<![\\$])(?P<marker>\\\(|\\\[|\$\$?(?!\$))(?P<body>[^$\n]+)$",
    re.MULTILINE,
)
_MATH_SIGNAL = re.compile(r"\\[A-Za-z]+|[=^_+*/<>]|^[A-Za-z](?:\d+)?$")
_OPEN_MACRO_ARGUMENT = re.compile(r"(?:\\(?:frac|dfrac|tfrac|sqrt|text)\s*(?:\{[^{}]*\}\s*)?|[_^])$")
_DISPLAY_FIELDS = frozenset({"stem", "options", "answer", "analysis", "verification_steps", "summary"})


def _repair_formula(formula: str) -> str:
    formula = re.sub(r"\\(frac|dfrac|tfrac)\s*([0-9])([0-9])\b", r"\\\1{\2}{\3}", formula)
    formula = re.sub(r"\\sqrt\s*([A-Za-z0-9])\b", r"\\sqrt{\1}", formula)
    opens: list[int] = []
    for match in re.finditer(r"\\.|[{}]", formula):
        if match.group() == "{":
            opens.append(match.start())
        elif match.group() == "}":
            if not opens:
                return formula
            opens.pop()
    if len(opens) == 1 and _OPEN_MACRO_ARGUMENT.search(formula[:opens[0]]):
        return formula.rstrip() + "}" + formula[len(formula.rstrip()):]
    return formula


def _repair_dangling(match: re.Match[str]) -> str:
    marker, body = match.group("marker", "body")
    if marker.startswith("$") and not _MATH_SIGNAL.search(body.strip()):
        return match.group()
    if not body.strip() or r"\)" in body or r"\]" in body:
        return match.group()
    delimiter = "$$" if marker in ("$$", r"\[") else "$"
    return f"{delimiter}{_repair_formula(body.rstrip())}{delimiter}{body[len(body.rstrip()):]}"


def sanitize_latex(text: str) -> str:
    """Normalize recognizable math spans and repair only simple formula typos."""
    parts = []
    cursor = 0
    for match in _SPANS.finditer(text):
        parts.append(_DANGLING.sub(_repair_dangling, text[cursor:match.start()]))
        if match.group("ticks"):
            parts.append(match.group())
        else:
            for group, delimiter in (("bracket", "$$"), ("paren", "$"), ("display", "$$"), ("inline", "$")):
                formula = match.group(group)
                if formula is not None:
                    parts.append(f"{delimiter}{_repair_formula(formula)}{delimiter}")
                    break
        cursor = match.end()
    parts.append(_DANGLING.sub(_repair_dangling, text[cursor:]))
    return "".join(parts)


def normalize_display_fields(value: Any, display: bool = False) -> Any:
    if isinstance(value, dict):
        return {key: normalize_display_fields(item, key in _DISPLAY_FIELDS) for key, item in value.items()}
    if isinstance(value, list):
        return [normalize_display_fields(item, display) for item in value]
    if display and isinstance(value, str):
        return sanitize_latex(value)
    return value
