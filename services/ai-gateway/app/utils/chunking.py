from __future__ import annotations

import re
import unicodedata
from itertools import chain
from typing import Iterable

from app.schemas.knowledge import ExtractedTag

_HEADING = re.compile(r"^ {0,3}(?:#{1,6}[ \t]+\S|第[一二三四五六七八九十百零\d]+[章节篇](?=\s|[：:]|$))")
_PARAGRAPH_BREAK = re.compile(r"\n[ \t]*\n+")
_SOFT_BREAK = re.compile(r"\s+|[。！？!?；;]")


def _sections(text: str) -> Iterable[tuple[str, str]]:
    heading = ""
    lines: list[str] = []
    for line in text.splitlines():
        if _HEADING.match(line):
            if heading or lines:
                yield heading, "\n".join(lines).strip()
            heading = line.strip()
            lines = []
        else:
            lines.append(line)
    if heading or lines:
        yield heading, "\n".join(lines).strip()


def _split_paragraph(paragraph: str, limit: int) -> Iterable[str]:
    while len(paragraph) > limit:
        breaks = list(_SOFT_BREAK.finditer(paragraph[:limit]))
        # Hard-split if the last natural break would waste most of the chunk.
        cut = breaks[-1].end() if breaks and breaks[-1].end() >= limit // 2 else limit
        yield paragraph[:cut].rstrip()
        paragraph = paragraph[cut:].lstrip()
    if paragraph:
        yield paragraph


def _pack(parts: Iterable[str], limit: int) -> Iterable[str]:
    current = ""
    for part in parts:
        if not part:
            continue
        if current and len(current) + len(part) + 2 > limit:
            yield current
            current = ""
        current = f"{current}\n\n{part}" if current else part
    if current:
        yield current


def _section_chunks(heading: str, body: str, limit: int) -> Iterable[str]:
    if not body:
        yield from _split_paragraph(heading, limit)
        return
    prefix = f"{heading}\n" if heading else ""
    if len(prefix) > limit // 2:
        yield from _split_paragraph(heading, limit)
        prefix = ""
    room = limit - len(prefix)
    paragraphs = (_split_paragraph(part.strip(), room) for part in _PARAGRAPH_BREAK.split(body))
    for chunk in _pack(chain.from_iterable(paragraphs), room):
        yield prefix + chunk


def chunk_text(text: str, max_chars: int) -> list[str]:
    """Group whole sections and paragraphs when possible; keep headings on continuations."""
    if max_chars < 1:
        raise ValueError("max_chars must be positive")
    sections = (_section_chunks(heading, body, max_chars) for heading, body in _sections(text))
    return list(_pack(chain.from_iterable(sections), max_chars))


def normalized_tag_name(name: str) -> str:
    return "".join(unicodedata.normalize("NFKC", name).casefold().split())


def canonical_tag_names(names: Iterable[str]) -> dict[str, str]:
    canonical: dict[str, str] = {}
    for name in names:
        canonical.setdefault(normalized_tag_name(name), name)
    return canonical


def normalize_tag_names(names: Iterable[str], existing: Iterable[str]) -> list[str]:
    canonical = canonical_tag_names(existing)
    return [canonical.get(key, name) for key, name in canonical_tag_names(names).items()]


def deduplicate_tags(tags: Iterable[ExtractedTag], existing: Iterable[str] = ()) -> list[ExtractedTag]:
    canonical = canonical_tag_names(existing)
    merged: dict[str, ExtractedTag] = {}
    for tag in tags:
        key = normalized_tag_name(tag.name)
        parent = tag.parent_name
        if parent:
            parent = canonical.get(normalized_tag_name(parent), parent)
        previous = merged.get(key)
        if previous is None:
            merged[key] = tag.model_copy(update={"name": canonical.get(key, tag.name), "parent_name": parent})
            continue
        merged[key] = previous.model_copy(update={
            "parent_name": previous.parent_name or parent,
            "summary": max((previous.summary, tag.summary), key=len),
            "exam_weight": max(previous.exam_weight, tag.exam_weight),
            "suggested_question_types": list(dict.fromkeys(
                previous.suggested_question_types + tag.suggested_question_types
            )),
        })
    return list(merged.values())
