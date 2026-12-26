import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/intl.dart';

import '../database/app_database.dart';
import '../models/study_labels.dart';

typedef _PaperQuestion = ({
  String stem,
  List<String> badges,
  String questionType,
  List<String> options,
  String answer,
  String analysis,
  String? figurePath,
  String? originalPath,
  String? note,
  String? noteLabel,
});

enum ExamPaperLayout { formatted, originalImages }

class ExamPaperOptions {
  const ExamPaperOptions({
    required this.title,
    this.subtitle = '',
    this.includeAnswers = true,
    this.includeNotes = false,
    this.layout = ExamPaperLayout.formatted,
  });

  final String title;
  final String subtitle;
  final bool includeAnswers;
  final bool includeNotes;
  final ExamPaperLayout layout;
}

class ExamPaperBuilder {
  const ExamPaperBuilder();

  String buildHtml({
    required List<Mistake> mistakes,
    required ExamPaperOptions options,
    Map<String, Uint8List> mediaBytes = const {},
    List<KnowledgeTag> knowledgeCards = const [],
    DateTime? generatedAt,
  }) => _render(
    questions: [
      for (final item in mistakes)
        (
          stem: item.stem,
          badges: [
            item.subject,
            StudyLabels.questionTypeLabel(item.questionType),
            '难度 ${item.difficulty}',
          ],
          questionType: item.questionType,
          options: StudyLabels.decodeStringList(item.optionsJson),
          answer: item.answer,
          analysis: item.analysis,
          figurePath: item.figureImagePath,
          originalPath: item.originalImagePath,
          note: item.errorNote,
          noteLabel: StudyLabels.errorReasonLabel(item.errorReasonType),
        ),
    ],
    options: options,
    mediaBytes: mediaBytes,
    knowledgeCards: knowledgeCards,
    generatedAt: generatedAt,
  );

  String buildDeckPaperHtml({
    required List<DeckQuestion> questions,
    required ExamPaperOptions options,
    Map<String, Uint8List> mediaBytes = const {},
    DateTime? generatedAt,
  }) => _render(
    questions: [
      for (final item in questions)
        (
          stem: item.stem,
          badges: [
            if (item.sectionTitle.trim().isNotEmpty)
              item.sectionTitle
            else if (item.questionType == 'short_answer')
              '简答题'
            else
              StudyLabels.questionTypeLabel(item.questionType),
          ],
          questionType: item.questionType,
          options: StudyLabels.decodeStringList(item.optionsJson),
          answer: switch (item.questionType == 'judge' ? item.answer : '') {
            'true' => '正确',
            'false' => '错误',
            _ => item.answer,
          },
          analysis: item.analysis,
          figurePath: item.figureImagePath,
          originalPath: null,
          note: null,
          noteLabel: null,
        ),
    ],
    options: options,
    mediaBytes: mediaBytes,
    generatedAt: generatedAt,
  );

  String _render({
    required List<_PaperQuestion> questions,
    required ExamPaperOptions options,
    required Map<String, Uint8List> mediaBytes,
    List<KnowledgeTag> knowledgeCards = const [],
    DateTime? generatedAt,
  }) {
    final now = generatedAt ?? DateTime.now();
    final dateText = DateFormat('yyyy-MM-dd HH:mm').format(now);
    final buffer = StringBuffer();

    buffer.writeln('<!DOCTYPE html>');
    buffer.writeln('<html lang="zh-CN"><head><meta charset="utf-8" />');
    buffer.writeln(
      '<meta name="viewport" content="width=device-width, initial-scale=1.0" />',
    );
    buffer.writeln('<title>${_escape(options.title)}</title>');
    buffer.writeln(
      '<link rel="stylesheet" href="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.css" />',
    );
    buffer.writeln(
      '<script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/katex.min.js"></script>',
    );
    buffer.writeln(
      '<script defer src="https://cdn.jsdelivr.net/npm/katex@0.16.11/dist/contrib/auto-render.min.js" '
      'onload="renderMathInElement(document.body,{delimiters:[{left:\'\$\$\',right:\'\$\$\',display:true},{left:\'\$\',right:\'\$\',display:false}],throwOnError:false});"></script>',
    );
    buffer.writeln('<style>');
    buffer.writeln('''
      @page { size: A4; margin: 16mm 14mm; }
      body { font-family: -apple-system, "PingFang SC", "Noto Sans SC", sans-serif; color: #1f2438; max-width: 820px; margin: 0 auto; padding: 20px; line-height: 1.65; background: #f8f8f5; }
      .toolbar { display: flex; justify-content: space-between; align-items: center; background: #222747; color: #fff; padding: 12px 18px; border-radius: 12px; margin-bottom: 20px; }
      .toolbar button { background: #fff; color: #222747; border: none; border-radius: 8px; padding: 8px 16px; font-weight: 600; cursor: pointer; }
      .sheet { background: #fff; border-radius: 12px; padding: 28px 32px; box-shadow: 0 2px 10px rgba(0,0,0,.05); }
      h1 { text-align: center; font-size: 22px; margin: 0 0 6px; }
      .meta { text-align: center; font-size: 13px; color: #555971; margin-bottom: 18px; border-bottom: 1.5px solid #222747; padding-bottom: 12px; }
      .section-title { font-size: 16px; font-weight: 700; margin: 22px 0 12px; border-left: 4px solid #4646a3; padding-left: 10px; }
      .question { margin-bottom: 18px; page-break-inside: avoid; }
      .q-head { font-weight: 600; margin-bottom: 6px; display: flex; gap: 8px; flex-wrap: wrap; align-items: baseline; }
      .badge { font-size: 11px; padding: 2px 8px; border-radius: 999px; background: #e9e8ff; color: #24245e; font-weight: 600; }
      .options { margin: 8px 0 0 18px; padding: 0; list-style: none; }
      .options li { margin-bottom: 4px; }
      .figure { max-width: 100%; max-height: 260px; margin: 10px 0; border: 1px solid #dedee6; border-radius: 8px; display: block; }
      .work-space { height: 72px; border-bottom: 1px dashed #d0d3df; margin-top: 10px; }
      .answer-page { page-break-before: always; margin-top: 28px; padding-top: 16px; border-top: 2px dashed #ccc; }
      .ans-card { background: #f8f9fc; border: 1px solid #e4e6ef; border-radius: 10px; padding: 12px 14px; margin-bottom: 12px; page-break-inside: avoid; }
      .note { color: #996417; font-size: 13px; margin-top: 6px; }
      .k-card { border: 1px solid #dcefeb; background: #f6fbfa; border-radius: 10px; padding: 12px 14px; margin-bottom: 10px; page-break-inside: avoid; }
      @media print {
        body { background: #fff; padding: 0; max-width: none; }
        .toolbar { display: none !important; }
        .sheet { box-shadow: none; padding: 0; border-radius: 0; }
        .answer-page { border-top: none; margin-top: 0; padding-top: 0; }
      }
    ''');
    buffer.writeln('</style></head><body>');
    buffer.writeln('''
      <div class="toolbar">
        <span>错题小助手 · 可打印试卷预览（按浏览器打印即可另存为 PDF）</span>
        <button onclick="window.print()">打印 / 保存为 PDF</button>
      </div>
      <div class="sheet">
    ''');
    buffer.writeln('<h1>${_escape(options.title)}</h1>');
    final subParts = <String>[
      if (options.subtitle.trim().isNotEmpty) options.subtitle.trim(),
      '共 ${questions.length} 题',
      if (knowledgeCards.isNotEmpty) '${knowledgeCards.length} 条重点卡片',
      '生成时间：$dateText',
      '姓名：________  得分：________',
    ];
    buffer.writeln(
      '<div class="meta">${_escape(subParts.join('  |  '))}</div>',
    );

    if (knowledgeCards.isNotEmpty) {
      buffer.writeln('<div class="section-title">考前核心重点速览</div>');
      for (var i = 0; i < knowledgeCards.length; i++) {
        final card = knowledgeCards[i];
        buffer.writeln('<div class="k-card">');
        buffer.writeln(
          '<div class="q-head"><span>${i + 1}. ${_escape(card.name)}</span>'
          '<span class="badge">${_escape(StudyLabels.examWeightLabel(card.examWeight))}</span></div>',
        );
        if (card.summary.trim().isNotEmpty) {
          buffer.writeln('<div>${_formatBody(card.summary)}</div>');
        }
        buffer.writeln('</div>');
      }
    }

    if (questions.isNotEmpty) {
      buffer.writeln('<div class="section-title">练习题卷</div>');
      for (var i = 0; i < questions.length; i++) {
        final m = questions[i];
        buffer.writeln('<div class="question">');
        buffer.write('<div class="q-head"><span>第 ${i + 1} 题</span>');
        for (final badge in m.badges) {
          buffer.write('<span class="badge">${_escape(badge)}</span>');
        }
        buffer.writeln('</div>');

        final origBytes = m.originalPath != null
            ? mediaBytes[m.originalPath!]
            : null;
        final figBytes = m.figurePath != null
            ? mediaBytes[m.figurePath!]
            : null;

        if (options.layout == ExamPaperLayout.originalImages &&
            origBytes != null) {
          buffer.writeln(_imgTag(origBytes, m.originalPath!));
        } else {
          buffer.writeln('<div>${_formatBody(m.stem)}</div>');
          if (figBytes != null) {
            buffer.writeln(_imgTag(figBytes, m.figurePath!));
          } else if (origBytes != null) {
            buffer.writeln(_imgTag(origBytes, m.originalPath!));
          }
          final opts = m.options;
          if (opts.isNotEmpty) {
            buffer.writeln('<ul class="options">');
            for (var j = 0; j < opts.length; j++) {
              buffer.writeln(
                '<li>${StudyLabels.optionLetter(j)}. ${_formatBody(opts[j])}</li>',
              );
            }
            buffer.writeln('</ul>');
          }
        }
        if (!StudyLabels.isObjectiveType(m.questionType)) {
          buffer.writeln('<div class="work-space"></div>');
        }
        buffer.writeln('</div>');
      }
    }

    if (options.includeAnswers && questions.isNotEmpty) {
      buffer.writeln('<div class="answer-page">');
      buffer.writeln('<div class="section-title">参考答案与解析</div>');
      for (var i = 0; i < questions.length; i++) {
        final m = questions[i];
        buffer.writeln('<div class="ans-card">');
        buffer.writeln(
          '<div><strong>第 ${i + 1} 题参考答案：</strong>${_formatBody(m.answer.isEmpty ? "（未填写）" : m.answer)}</div>',
        );
        if (m.analysis.trim().isNotEmpty) {
          buffer.writeln(
            '<div style="margin-top:6px;"><strong>解析：</strong>${_formatBody(m.analysis)}</div>',
          );
        }
        if (options.includeNotes && (m.note?.trim().isNotEmpty ?? false)) {
          buffer.writeln(
            '<div class="note"><strong>我的错因提醒（${_escape(m.noteLabel ?? '')}）：</strong>${_formatBody(m.note!)}</div>',
          );
        }
        buffer.writeln('</div>');
      }
      buffer.writeln('</div>');
    }

    buffer.writeln('</div></body></html>');
    return buffer.toString();
  }

  String _imgTag(Uint8List bytes, String path) {
    final lower = path.toLowerCase();
    final mime = lower.endsWith('.png')
        ? 'image/png'
        : lower.endsWith('.webp')
        ? 'image/webp'
        : 'image/jpeg';
    return '<img class="figure" src="data:$mime;base64,${base64Encode(bytes)}" alt="题目配图" />';
  }

  String _escape(String input) => const HtmlEscape().convert(input);

  String _formatBody(String raw) {
    final escaped = _escape(raw.trim());
    return escaped
        .replaceAllMapped(
          RegExp(r'\*\*(.+?)\*\*'),
          (m) => '<strong>${m[1]}</strong>',
        )
        .replaceAll('\n', '<br />');
  }
}
