import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';

class ParsedBankQuestion {
  const ParsedBankQuestion({
    required this.stage,
    required this.subject,
    required this.questionType,
    required this.difficulty,
    required this.stem,
    required this.options,
    required this.answer,
    required this.analysis,
    required this.knowledgeTags,
  });

  final String stage;
  final String subject;
  final String questionType;
  final int difficulty;
  final String stem;
  final List<String> options;
  final String answer;
  final String analysis;
  final List<String> knowledgeTags;
}

class BankParseResult {
  const BankParseResult({required this.items, required this.errors});
  final List<ParsedBankQuestion> items;
  final List<String> errors;
}

class ParsedKnowledgeCard {
  const ParsedKnowledgeCard({
    required this.name,
    required this.summary,
    this.examWeight = 2,
    this.parentName,
  });

  final String name;
  final String summary;
  final int examWeight;
  final String? parentName;
}

class BankImportParser {
  const BankImportParser();

  static const _validStages = {
    'primary',
    'junior_high',
    'senior_high',
    'university',
    'other',
  };
  static const _validTypes = {
    'single_choice',
    'multi_choice',
    'judge',
    'fill_blank',
    'short_answer',
    'essay',
  };

  BankParseResult parseJsonText(String text) {
    final decoded = jsonDecode(text);
    final list = decoded is List
        ? decoded
        : (decoded is Map && decoded['questions'] is List
              ? decoded['questions'] as List
              : throw const FormatException('JSON 需要是题目数组或包含 questions 数组的对象。'));
    final items = <ParsedBankQuestion>[];
    final errors = <String>[];

    for (var i = 0; i < list.length; i++) {
      final raw = list[i];
      if (raw is! Map) {
        errors.add('第 ${i + 1} 条不是对象格式，已跳过。');
        continue;
      }
      final map = Map<String, dynamic>.from(raw);
      final stem = (map['stem'] ?? '').toString().trim();
      final answer = (map['answer'] ?? '').toString().trim();
      if (stem.isEmpty || answer.isEmpty) {
        errors.add('第 ${i + 1} 条缺少题干(stem)或答案(answer)，已跳过。');
        continue;
      }
      final stage = _normalizeStage((map['stage'] ?? 'other').toString());
      final subject = (map['subject'] ?? 'other').toString().trim();
      final qType = _normalizeQuestionType(
        (map['question_type'] ?? 'short_answer').toString(),
      );
      final difficulty = _clampInt(map['difficulty'], 1, 5, 3);
      final options = _asStringList(map['options']);
      final tags = _asStringList(map['knowledge_tags']);
      final analysis = (map['analysis'] ?? '').toString().trim();

      items.add(
        ParsedBankQuestion(
          stage: stage,
          subject: subject.isEmpty ? 'other' : subject,
          questionType: qType,
          difficulty: difficulty,
          stem: stem,
          options: options,
          answer: answer,
          analysis: analysis,
          knowledgeTags: tags,
        ),
      );
    }
    return BankParseResult(items: items, errors: errors);
  }

  BankParseResult parseExcelBytes(Uint8List bytes) {
    final workbook = Excel.decodeBytes(bytes);
    if (workbook.tables.isEmpty) {
      return const BankParseResult(items: [], errors: ['Excel 文件中没有任何工作表。']);
    }
    final sheet = workbook.tables.values.first;
    final rows = sheet.rows;
    if (rows.length < 2) {
      return const BankParseResult(
        items: [],
        errors: ['工作表至少需要表头行和一行题目数据。'],
      );
    }

    final headerMap = <String, int>{};
    for (var c = 0; c < rows.first.length; c++) {
      final key = _cellString(rows.first[c]).trim().toLowerCase();
      if (key.isNotEmpty) headerMap[key] = c;
    }

    int? col(List<String> aliases) {
      for (final alias in aliases) {
        final found = headerMap[alias.toLowerCase()];
        if (found != null) return found;
      }
      return null;
    }

    final stemCol = col(['stem', '题干', '题目']);
    final ansCol = col(['answer', '答案', '参考答案']);
    if (stemCol == null || ansCol == null) {
      return const BankParseResult(
        items: [],
        errors: ['表头必须包含 stem(题干) 和 answer(答案) 列。'],
      );
    }

    final stageCol = col(['stage', '学段']);
    final subjectCol = col(['subject', '学科', '课程']);
    final typeCol = col(['question_type', 'type', '题型']);
    final diffCol = col(['difficulty', '难度']);
    final optCol = col(['options', '选项']);
    final analysisCol = col(['analysis', '解析']);
    final tagsCol = col(['knowledge_tags', 'tags', '知识点']);

    final items = <ParsedBankQuestion>[];
    final errors = <String>[];

    for (var r = 1; r < rows.length; r++) {
      final row = rows[r];
      String getAt(int? idx) =>
          (idx == null || idx >= row.length) ? '' : _cellString(row[idx]).trim();
      final stem = getAt(stemCol);
      final answer = getAt(ansCol);
      if (stem.isEmpty && answer.isEmpty) continue;
      if (stem.isEmpty || answer.isEmpty) {
        errors.add('第 ${r + 1} 行缺少题干或答案，已跳过。');
        continue;
      }
      final rawOpts = getAt(optCol);
      final options = rawOpts.isEmpty
          ? const <String>[]
          : rawOpts
                .split(RegExp(r'\s*\|\|\s*|\s*;\s*|\n'))
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
      final rawTags = getAt(tagsCol);
      final tags = rawTags.isEmpty
          ? const <String>[]
          : rawTags
                .split(RegExp(r'[,，;；|]'))
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
      final subject = getAt(subjectCol);

      items.add(
        ParsedBankQuestion(
          stage: _normalizeStage(getAt(stageCol)),
          subject: subject.isEmpty ? 'other' : subject,
          questionType: _normalizeQuestionType(getAt(typeCol)),
          difficulty: _clampInt(getAt(diffCol), 1, 5, 3),
          stem: stem,
          options: options,
          answer: answer,
          analysis: getAt(analysisCol),
          knowledgeTags: tags,
        ),
      );
    }
    return BankParseResult(items: items, errors: errors);
  }

  /// Parses structured Markdown / TXT / JSON outlines offline (no AI call required).
  List<ParsedKnowledgeCard> parseOutlineOffline(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const [];
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed);
        final cards = <ParsedKnowledgeCard>[];
        if (decoded is Map && decoded['materials'] is List) {
          for (final mat in decoded['materials'] as List) {
            if (mat is Map && mat['knowledge_cards'] is List) {
              for (final card in mat['knowledge_cards'] as List) {
                if (card is Map) {
                  final name = (card['name'] ?? '').toString().trim();
                  if (name.isEmpty) continue;
                  cards.add(
                    ParsedKnowledgeCard(
                      name: name,
                      summary: (card['summary'] ?? '').toString().trim(),
                      examWeight: _clampInt(card['exam_weight'], 1, 3, 2),
                      parentName: card['parent_name']?.toString(),
                    ),
                  );
                }
              }
            }
          }
          if (cards.isNotEmpty) return cards;
        }
      } on FormatException {
        // Fall through to markdown parser.
      }
    }

    final cards = <ParsedKnowledgeCard>[];
    String? currentHeading;
    String? currentName;
    final summaryLines = <String>[];
    var currentWeight = 2;

    void flush() {
      if (currentName == null || currentName!.trim().isEmpty) return;
      final summary = summaryLines.join('\n').trim();
      cards.add(
        ParsedKnowledgeCard(
          name: currentName!.trim(),
          summary: summary.isEmpty ? '重点掌握「${currentName!.trim()}」的核心定义、公式与常见考法。' : summary,
          examWeight: currentWeight,
          parentName: currentHeading,
        ),
      );
      currentName = null;
      summaryLines.clear();
      currentWeight = 2;
    }

    for (final rawLine in trimmed.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#')) {
        flush();
        currentHeading = line.replaceFirst(RegExp(r'^#+\s*'), '').trim();
        continue;
      }
      final bullet = RegExp(r'^(?:[-*•]|\d+[.)、])\s*(.+)$').firstMatch(line);
      if (bullet != null) {
        flush();
        var body = bullet[1]!.trim();
        currentWeight = body.contains('必考') || body.contains('核心')
            ? 3
            : (body.contains('了解') ? 1 : 2);
        final sep = body.contains('：')
            ? body.indexOf('：')
            : body.indexOf(':');
        if (sep > 0 && sep < 28) {
          currentName = body.substring(0, sep).replaceAll('**', '').trim();
          final rest = body.substring(sep + 1).trim();
          if (rest.isNotEmpty) summaryLines.add(rest);
        } else {
          currentName = body.replaceAll('**', '').trim();
        }
      } else if (currentName != null) {
        summaryLines.add(line);
      } else {
        currentName = line.replaceAll('**', '').trim();
      }
    }
    flush();
    return cards;
  }

  String _cellString(Data? cell) => cell?.value?.toString() ?? '';

  List<String> _asStringList(Object? value) {
    if (value is List) {
      return value.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
    }
    return const [];
  }

  String _normalizeStage(String raw) {
    final s = raw.trim().toLowerCase();
    if (_validStages.contains(s)) return s;
    if (s.contains('小学')) return 'primary';
    if (s.contains('初中')) return 'junior_high';
    if (s.contains('高中')) return 'senior_high';
    if (s.contains('大学') || s.contains('考研')) return 'university';
    return 'other';
  }

  String _normalizeQuestionType(String raw) {
    final s = raw.trim().toLowerCase();
    if (_validTypes.contains(s)) return s;
    if (s.contains('单选')) return 'single_choice';
    if (s.contains('多选')) return 'multi_choice';
    if (s.contains('判断')) return 'judge';
    if (s.contains('填空')) return 'fill_blank';
    if (s.contains('作文') || s.contains('论述')) return 'essay';
    return 'short_answer';
  }

  int _clampInt(Object? raw, int min, int max, int fallback) {
    final parsed = raw is int ? raw : int.tryParse(raw?.toString() ?? '');
    if (parsed == null) return fallback;
    return parsed.clamp(min, max);
  }
}
