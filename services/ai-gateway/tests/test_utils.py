from __future__ import annotations

import pytest

from app.schemas.knowledge import ExtractedTag
from app.utils.chunking import chunk_text, deduplicate_tags, normalize_tag_names
from app.utils.latex import sanitize_latex


def test_chunking_preserves_sections_paragraphs_and_heading_context() -> None:
    text = "# 第一章\n\n" + "\n\n".join(["段落甲" * 4, "段落乙" * 4, "段落丙" * 4]) + "\n\n# 第二章\n\n下一节。"
    chunks = chunk_text(text, 23)
    assert all(0 < len(chunk) <= 23 for chunk in chunks)
    assert chunks == [
        "# 第一章\n" + "段落甲" * 4,
        "# 第一章\n" + "段落乙" * 4,
        "# 第一章\n" + "段落丙" * 4,
        "# 第二章\n下一节。",
    ]


def test_long_single_paragraph_and_small_limits() -> None:
    long_word = "微积分" * 100
    for max_chars in (1, 2, 15, 3500):
        chunks = chunk_text(long_word, max_chars)
        assert "".join(chunks) == long_word
        assert max(map(len, chunks)) <= max_chars
    assert chunk_text(" \n \n", 40) == []
    assert chunk_text("first\n\nsecond", 40) == ["first\n\nsecond"]
    with pytest.raises(ValueError):
        chunk_text("outline", 0)


def test_tag_deduplication_merges_metadata_and_uses_local_spelling() -> None:
    first = ExtractedTag(
        name="ＢＦＳ", parent_name=None, summary="按层遍历", exam_weight=1, suggested_question_types=["judge"],
    )
    second = ExtractedTag(
        name=" b f s ", parent_name="图遍历", summary="借助队列按层遍历，并在入队时标记。",
        exam_weight=3, suggested_question_types=["judge", "short_answer"],
    )
    merged = deduplicate_tags([first, second], ["BFS", "图 遍历"])
    assert len(merged) == 1
    assert merged[0].model_dump() == {
        "name": "BFS", "parent_name": "图 遍历", "summary": second.summary, "exam_weight": 3,
        "suggested_question_types": ["judge", "short_answer"],
    }
    assert normalize_tag_names(["ＢＦＳ", "bfs", "DFS"], ["Bfs", "DFS"]) == ["Bfs", "DFS"]


@pytest.mark.parametrize("source,expected", [
    (r"求 \(x=2\)，并验证 \[\frac{1}{2}\]。", r"求 $x=2$，并验证 $$\frac{1}{2}$$。"),
    (r"$\frac12 + \sqrt x$", r"$\frac{1}{2} + \sqrt{x}$"),
    (r"$$\frac{1}{2$$", r"$$\frac{1}{2}$$"),
    (r"结果 \(\sqrt{4", r"结果 $\sqrt{4}$"),
    (r"结果 $x=2", r"结果 $x=2$"),
    (r"Costs \$5 and $20.", r"Costs \$5 and $20."),
    (r"`\(x\)` and \(y\)", r"`\(x\)` and $y$"),
    ("```\n\\(x\\)\n```\n\\[y\\]", "```\n\\(x\\)\n```\n$$y$$"),
    (r"$\begin{matrix}1 & 2\\3 & 4\end{matrix}$", r"$\begin{matrix}1 & 2\\3 & 4\end{matrix}$"),
    (r"A literal command \frac and a lonely \) stay in text.", r"A literal command \frac and a lonely \) stay in text."),
])
def test_latex_normalization_is_conservative_and_idempotent(source, expected) -> None:
    assert sanitize_latex(source) == expected
    assert sanitize_latex(expected) == expected
