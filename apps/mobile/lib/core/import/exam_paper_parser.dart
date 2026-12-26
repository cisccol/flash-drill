import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';

import 'docx_text_extractor.dart';

class ParsedExamQuestion {
  const ParsedExamQuestion({
    this.questionType = 'single_choice',
    required this.stem,
    this.options = const [],
    this.answer = '',
    this.analysis = '',
    this.sectionTitle = '',
  });

  final String questionType;
  final String stem;
  final List<String> options;
  final String answer;
  final String analysis;
  final String sectionTitle;
}

class ExamParseResult {
  const ExamParseResult({
    required this.questions,
    this.warnings = const [],
    this.detectedAnswerKeyCount = 0,
  });

  final List<ParsedExamQuestion> questions;
  final List<String> warnings;
  final int detectedAnswerKeyCount;
}

class ExamPaperParser {
  const ExamPaperParser();

  ExamParseResult parseFileBytes({
    required String fileName,
    required Uint8List bytes,
  }) {
    final extension = fileName.split('.').last.toLowerCase();
    return switch (extension) {
      'docx' => parsePlainText(DocxTextExtractor.extractText(bytes)),
      'xlsx' => parseExcelBytes(bytes),
      'json' => parseJsonText(utf8.decode(bytes)),
      'txt' || 'md' || 'csv' => parsePlainText(utf8.decode(bytes)),
      _ => throw const FormatException('请选择 DOCX、XLSX、JSON、TXT、MD 或 CSV 文件。'),
    };
  }

  /// Preserves source text for the optional, user-initiated AI import.
  String extractFileText({
    required String fileName,
    required Uint8List bytes,
  }) => switch (fileName.split('.').last.toLowerCase()) {
    'docx' => DocxTextExtractor.extractText(bytes),
    'xlsx' =>
      _excelSheets(bytes)
          .map(
            (sheet) => [
              sheet.$1,
              for (final row in sheet.$2)
                if (row.any((cell) => cell.trim().isNotEmpty)) row.join(' | '),
            ].join('\n'),
          )
          .join('\n\n'),
    'txt' || 'md' || 'json' || 'csv' => utf8.decode(bytes),
    _ => throw const FormatException('请选择 DOCX、XLSX、JSON、TXT、MD 或 CSV 文件。'),
  };

  ExamParseResult parsePlainText(String rawText) {
    final text = rawText
        .replaceFirst('\uFEFF', '')
        .replaceAll(RegExp(r'\r\n?'), '\n');
    final firstLine = text
        .split('\n')
        .firstWhere((line) => line.trim().isNotEmpty, orElse: () => '');
    if (firstLine.contains(',') &&
        firstLine
            .split(',')
            .any(
              (cell) => _stemKeys.contains(
                cell.trim().replaceAll('"', '').toLowerCase(),
              ),
            )) {
      return _parseRows(_csvRows(text));
    }

    final blocks = <_QuestionBlock>[];
    final keySections = <_KeySection>[];
    var sectionTitle = '';
    String? sectionType;
    _QuestionBlock? current;
    _KeySection? keySection;

    final lines = text
        .split('\n')
        .map(_trimMarkdown)
        .where((line) => line.isNotEmpty)
        .toList();
    for (final (lineIndex, line) in lines.indexed) {
      final next = lineIndex + 1 < lines.length ? lines[lineIndex + 1] : '';
      final headingType = _headingType(line);
      final answerHeading = _answerHeading.firstMatch(line);
      final numbered = _questionNumber.firstMatch(_ascii(line));
      if (answerHeading != null) {
        final tail = line.substring(answerHeading.end).trim();
        final nextIsKey =
            _keysIn(next).isNotEmpty ||
            (_headingType(next) != null &&
                lineIndex + 2 < lines.length &&
                _keysIn(
                  lines[lineIndex + 2],
                  inAnswerSection: true,
                ).isNotEmpty);
        final localField = _fieldMarker.matchAsPrefix(line) != null;
        if (_keysIn(tail).isNotEmpty ||
            (tail.isEmpty &&
                (nextIsKey || !localField || keySection != null))) {
          current = null;
          keySection = _KeySection();
          keySections.add(keySection);
          if (tail.isNotEmpty) keySection.lines.add(tail);
          continue;
        }
      }
      if (headingType != null) {
        if (keySection != null) {
          // Answer keys often restart question numbering under each heading.
          if (keySection.lines.isNotEmpty || keySection.title.isNotEmpty) {
            keySection = _KeySection();
            keySections.add(keySection);
          }
          keySection.title = line;
          keySection.type = headingType;
        } else {
          current = null;
          sectionTitle = line;
          sectionType = headingType;
        }
        continue;
      }
      if (keySection != null) {
        keySection.lines.add(line);
        continue;
      }
      if (_keysIn(line).length > 1 && blocks.isNotEmpty) {
        current = null;
        keySection = _KeySection()..lines.add(line);
        keySections.add(keySection);
        continue;
      }

      if (numbered != null) {
        current = _QuestionBlock(
          int.parse(numbered[1] ?? numbered[2]!),
          sectionTitle,
          sectionType,
        )..lines.add(line.substring(numbered.end));
        blocks.add(current);
        continue;
      }

      final startsWithMarker = _fieldMarker.matchAsPrefix(line) != null;
      final startsWithOption =
          _optionMarker.matchAsPrefix(_ascii(line)) != null;
      final isStandaloneJudge =
          !startsWithMarker &&
          !startsWithOption &&
          _hasInlineJudge(_splitFields(line).body);
      final startsNewUnnumbered =
          !startsWithMarker &&
          !startsWithOption &&
          (isStandaloneJudge ||
              (current?.number == null && _looksLikeQuestion(line)));
      if (current != null && !startsNewUnnumbered) {
        current.lines.add(line);
      } else if (!startsWithMarker && !startsWithOption) {
        // Outside sections, skip document titles when numbered questions follow.
        final followedByFields =
            _fieldMarker.matchAsPrefix(next) != null ||
            _optionMarker.matchAsPrefix(_ascii(next)) != null;
        if (sectionType == null &&
            !isStandaloneJudge &&
            !_looksLikeQuestion(line) &&
            !followedByFields) {
          continue;
        }
        current = _QuestionBlock(null, sectionTitle, sectionType)
          ..lines.add(line);
        blocks.add(current);
      }
    }

    final questions = <ParsedExamQuestion>[];
    final origins = <_QuestionBlock>[];
    final warnings = <String>[];
    for (final block in blocks) {
      final fields = _splitFields(block.lines.join('\n'));
      final (stem, options) = _splitOptions(fields.body);
      final question = normalizeQuestion(
        ParsedExamQuestion(
          questionType: block.type ?? '',
          stem: stem,
          options: options,
          answer: fields.answer,
          analysis: fields.analysis,
          sectionTitle: block.title,
        ),
      );
      if (question.stem.isEmpty || _headingType(question.stem) != null) {
        warnings.add('已跳过没有有效题干的题目。');
      } else {
        questions.add(question);
        origins.add(block);
      }
    }

    final matchedKeys = <int>{};
    for (final section in keySections) {
      final candidates = _keyCandidates(section, origins, matchedKeys);
      for (final line in section.lines) {
        final keys = _keysIn(line, inAnswerSection: true);
        for (final key in keys) {
          final numbered = candidates.where(
            (i) => origins[i].number == key.number,
          );
          final index =
              numbered.where((i) => !matchedKeys.contains(i)).firstOrNull ??
              (numbered.isNotEmpty ? numbered.first : null) ??
              (key.number > 0 && key.number <= candidates.length
                  ? candidates[key.number - 1]
                  : null);
          if (index == null) continue;
          final original = questions[index];
          final updated = normalizeQuestion(
            ParsedExamQuestion(
              questionType: original.options.isEmpty && original.answer.isEmpty
                  ? origins[index].type ??
                        (original.questionType == 'short_answer'
                            ? ''
                            : original.questionType)
                  : original.questionType,
              stem: original.stem,
              options: original.options,
              answer: original.answer.isEmpty ? key.answer : original.answer,
              analysis: original.analysis.isEmpty
                  ? key.analysis
                  : original.analysis,
              sectionTitle: original.sectionTitle,
            ),
          );
          if (updated.answer.isEmpty && updated.analysis.isEmpty) continue;
          matchedKeys.add(index);
          questions[index] = updated;
        }
      }
    }
    if (questions.isEmpty) warnings.add('未识别到可导入的题目。');
    return ExamParseResult(
      questions: questions,
      warnings: warnings,
      detectedAnswerKeyCount: matchedKeys.length,
    );
  }

  /// Normalizes both extracted text and structured imports, including AI output.
  ParsedExamQuestion normalizeQuestion(ParsedExamQuestion question) {
    final fields = _splitFields(_trimMarkdown(question.stem));
    final (rawStem, embeddedOptions) = _splitOptions(fields.body);
    final rawOptions = question.options.isEmpty
        ? embeddedOptions
        : question.options;
    final optionFields = [
      for (final option in rawOptions) _splitFields(_trimMarkdown(option)),
    ];
    final options = [
      for (final field in optionFields) _stripOptionPrefix(field.body),
    ].toList();
    final optionAnswer = optionFields
        .map((field) => field.answer)
        .where((value) => value.isNotEmpty)
        .firstOrNull;
    final optionAnalysis = optionFields
        .map((field) => field.analysis)
        .where((value) => value.isNotEmpty)
        .firstOrNull;
    final hint = _type(question.questionType);
    final judgeOptions =
        options.length == 2 &&
        _judge(options[0]) != null &&
        _judge(options[1]) != null &&
        _judge(options[0]) != _judge(options[1]);
    final answerFields = _splitFields('答案：${question.answer}');
    var answer = answerFields.answer;
    final analysisMarker = _fieldMarker.matchAsPrefix(question.analysis.trim());
    final suppliedAnalysis = question.analysis.trim().substring(
      analysisMarker?.end ?? 0,
    );
    if (answer.isEmpty) answer = fields.answer;
    if (answer.isEmpty) answer = optionAnswer ?? '';
    final (stem, inlineJudge, inlineChoice) = _scrubInline(
      rawStem,
      allowChoice:
          judgeOptions ||
          hint != 'judge' &&
              (options.isNotEmpty ||
                  hint == 'single_choice' ||
                  hint == 'multi_choice' ||
                  hint == null),
      allowJudgeLetters: hint == 'judge' || judgeOptions || options.isEmpty,
    );
    if (answer.isEmpty) answer = inlineJudge ?? inlineChoice ?? '';
    final judge = _judge(answer);
    final letters = _choice(answer);
    final choiceHint = hint == 'single_choice' || hint == 'multi_choice';
    final isJudge =
        hint == 'judge' ||
        judgeOptions ||
        inlineJudge != null ||
        (judge != null &&
            !choiceHint &&
            options.isEmpty &&
            (hint == null || letters == null));
    final String type;
    if (isJudge) {
      type = 'judge';
      final positional = letters == 'A'
          ? 0
          : letters == 'B'
          ? 1
          : null;
      answer =
          judge ??
          inlineJudge ??
          (judgeOptions && positional != null
              ? _judge(options[positional])!
              : '');
    } else if (options.isNotEmpty ||
        choiceHint ||
        inlineChoice != null ||
        (hint == null && letters != null)) {
      type = letters == null
          ? (hint == 'multi_choice' ? 'multi_choice' : 'single_choice')
          : (letters.length > 1 ? 'multi_choice' : 'single_choice');
      answer = letters ?? inlineChoice ?? '';
    } else {
      type = hint ?? (_blank.hasMatch(stem) ? 'fill_blank' : 'short_answer');
    }

    return ParsedExamQuestion(
      questionType: type,
      stem: stem.trim(),
      options: List.unmodifiable(
        isJudge && judgeOptions ? const <String>[] : options,
      ),
      answer: answer.trim(),
      analysis: [
        suppliedAnalysis,
        answerFields.analysis,
        fields.analysis,
        optionAnalysis ?? '',
      ].firstWhere((value) => value.isNotEmpty, orElse: () => ''),
      sectionTitle: question.sectionTitle.trim(),
    );
  }

  ExamParseResult parseJsonText(String text) {
    final decoded = jsonDecode(text.replaceFirst('\uFEFF', ''));
    final rows = decoded is Map<String, dynamic>
        ? decoded['questions']
        : decoded;
    if (rows is! List) throw const FormatException('JSON 文件必须包含题目数组。');
    final questions = <ParsedExamQuestion>[];
    final warnings = <String>[];
    for (final (index, row) in rows.indexed) {
      final question = row is Map<String, dynamic> ? _fromFields(row) : null;
      if (question == null) {
        warnings.add('第 ${index + 1} 项缺少有效题干，已跳过。');
      } else {
        questions.add(question);
      }
    }
    return ExamParseResult(questions: questions, warnings: warnings);
  }

  Iterable<(String, List<List<String>>)> _excelSheets(Uint8List bytes) sync* {
    final workbook = Excel.decodeBytes(bytes);
    for (final sheet in workbook.tables.values) {
      yield (
        sheet.sheetName,
        [
          for (final row in sheet.rows)
            [for (final cell in row) cell?.value?.toString() ?? ''],
        ],
      );
    }
  }

  ExamParseResult parseExcelBytes(Uint8List bytes) {
    final questions = <ParsedExamQuestion>[];
    final warnings = <String>[];
    for (final (name, rows) in _excelSheets(bytes)) {
      if (rows.isEmpty) continue;
      final result = _parseRows(rows);
      questions.addAll(result.questions);
      warnings.addAll(result.warnings.map((warning) => '$name：$warning'));
    }
    if (questions.isEmpty && warnings.isEmpty) warnings.add('Excel 中没有可导入的题目。');
    return ExamParseResult(questions: questions, warnings: warnings);
  }

  ExamParseResult _parseRows(List<List<String>> rows) {
    final headerIndex = rows.indexWhere(
      (row) => row.any((cell) => _stemKeys.contains(cell.trim().toLowerCase())),
    );
    if (headerIndex < 0) {
      return const ExamParseResult(questions: [], warnings: ['未找到题干列。']);
    }
    final headers = rows[headerIndex];
    final questions = <ParsedExamQuestion>[];
    final warnings = <String>[];
    for (var i = headerIndex + 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.every((cell) => cell.trim().isEmpty)) continue;
      final question = _fromFields({
        for (var j = 0; j < headers.length && j < row.length; j++)
          headers[j]: row[j],
      });
      if (question == null) {
        warnings.add('第 ${i + 1} 行缺少有效题干，已跳过。');
      } else {
        questions.add(question);
      }
    }
    return ExamParseResult(questions: questions, warnings: warnings);
  }

  ParsedExamQuestion? _fromFields(Map<String, dynamic> fields) {
    final row = {
      for (final entry in fields.entries)
        _ascii(entry.key).trim().toLowerCase(): entry.value,
    };
    Object? value(List<String> keys) {
      for (final key in keys) {
        final cell = row[key];
        if (cell != null && (cell is! String || cell.trim().isNotEmpty)) {
          return cell;
        }
      }
      return null;
    }

    final stem = value(_stemKeys);
    if (stem == null) return null;
    final combined = value(['选项', 'options']);
    final List<String> options;
    if (combined is List) {
      options = combined.map((item) => item?.toString() ?? '').toList();
    } else if (combined is String) {
      final (_, marked) = _splitOptions(combined);
      options = combined.contains('||')
          ? combined.split('||')
          : marked.length > 1
          ? marked
          : combined.split(RegExp(r'\r?\n|[;；]'));
    } else {
      options = [
        for (final letter in 'abcdef'.split(''))
          value(['选项$letter', letter])?.toString() ?? '',
      ];
      while (options.isNotEmpty && options.last.isEmpty) {
        options.removeLast();
      }
    }
    final section =
        value(['章节', '分类', 'section_title', 'sectiontitle', 'section'])
            ?.toString() ??
        '';
    final question = normalizeQuestion(
      ParsedExamQuestion(
        questionType:
            value(['题型', 'question_type', 'questiontype', 'type'])
                ?.toString() ??
            _headingType(section) ??
            '',
        stem: stem.toString(),
        options: options,
        answer: switch (value(['答案', '正确答案', '参考答案', '标准答案', 'answer'])) {
          final List items => items.join(','),
          final answer => answer?.toString() ?? '',
        },
        analysis: value(['解析', '答案解析', '详解', 'analysis'])?.toString() ?? '',
        sectionTitle: section,
      ),
    );
    return question.stem.isEmpty || _headingType(question.stem) != null
        ? null
        : question;
  }
}

const _stemKeys = ['题干', '题目', 'stem'];
const _typeLabels =
    '单项选择题|单选题|多项选择题|多选题|不定项选择题|选择题|判断题|'
    '是非题|填空题|简答题|问答题|解答题|计算题|论述题|主观题';

final _heading = RegExp(
  r'^(?:第[一二三四五六七八九十\d]+(?:部分|大题|节)\s*[:：、]?\s*|'
  r'[（(][一二三四五六七八九十\d]+[)）]\s*|'
  r'[一二三四五六七八九十\d]+\s*[、.．]\s*)?'
  '(?:【|\\[)?($_typeLabels)(?:】|\\])?'
  r'(?:\s*[:：]?\s*(?:[（(][^）)]+[）)]|'
  r'(?:共|每|本)[\s\d一二三四五六七八九十题小道分、，。,.；;：:计合总]*))*\s*[:：]?$',
);

String? _headingType(String text) =>
    _type(_heading.firstMatch(_ascii(text).trim())?[1]);

String? _type(String? text) => switch (text?.trim().toLowerCase()) {
  'single_choice' ||
  '单项选择题' ||
  '单项选择' ||
  '单选题' ||
  '单选' ||
  '选择题' => 'single_choice',
  'multi_choice' ||
  'multiple_choice' ||
  '不定项选择题' ||
  '多项选择题' ||
  '多项选择' ||
  '多选题' ||
  '多选' => 'multi_choice',
  'judge' || 'true_false' || '判断题' || '判断' || '是非题' => 'judge',
  'fill_blank' || '填空题' || '填空' => 'fill_blank',
  'short_answer' ||
  '简答题' ||
  '简答' ||
  '问答题' ||
  '解答题' ||
  '计算题' ||
  '论述题' ||
  '主观题' ||
  'essay' => 'short_answer',
  _ => null,
};

final _questionNumber = RegExp(
  r'^(?:\(\s*(\d{1,5})\s*\)|(?:第\s*)?(\d{1,5})\s*'
  r'(?:题\s*[:、.]?|[、):]|\.(?!\d)|\s+(?=\S)))\s*',
);
final _answerHeading = RegExp(
  r'^(?:【|\[)?(?:参考答案(?:及解析)?|答案(?:部分|与解析|及解析)?|标准答案(?:及解析)?|正确答案)'
  r'(?:】|\])?\s*[:：]?\s*',
);
final _fieldMarker = RegExp(
  r'(?:\*\*)?(?:[【\[]\s*(参考答案|正确答案|标准答案|答案解析|答案|解析|详解|Answer)'
  r'\s*[】\]]\s*[:：]?|(?<label>参考答案|正确答案|标准答案|答案解析|答案|解析|详解|Answer)\s*[:：])'
  r'(?:\*\*)?\s*',
  caseSensitive: false,
);
final _optionMarker = RegExp(r'(?:\(([A-Fa-f])\)|([A-Fa-f])\s*[.、):])\s*');
final _optionDelimiter = RegExp(r'[\s;；?？:：。]');
final _blank = RegExp(r'_{2,}|（\s*）|\(\s*\)');
final _paren = RegExp(
  r'\(([^()\n]+)\)|（([^（）\n]+)）|【([^】\n]+)】|\[([^\]\n]+)\]',
);
const _judgeTokens = '正确|错误|true|false|√|✓|×|✗|✕|对|错|是|否|T|F';
final _judgeSuffix = RegExp(
  '(?:\\s+($_judgeTokens)|([√✓×✗✕]))\\s*[。.]?\\s*\$',
  caseSensitive: false,
);
final _markdownPrefix = RegExp(r'^(?:#{1,6}\s+|>\s+|[-*+]\s+)');
final _choiceLetters = RegExp(r'^[A-F](?:[\s,、，;；/／+]*[A-F])*$');
final _functionPrefix = RegExp(r'(?:\\|(?:^|[^A-Za-z0-9_])[A-Za-z])$');
final _letter = RegExp(r'[A-F]');

String _trimMarkdown(String value) {
  var text = value.trim().replaceFirst(_markdownPrefix, '');
  if (text.length > 4 && text.startsWith('**') && text.endsWith('**')) {
    text = text.substring(2, text.length - 2).trim();
  }
  return text;
}

String _ascii(String string) => String.fromCharCodes(
  string.codeUnits.map(
    (unit) => unit >= 0xFF01 && unit <= 0xFF5E
        ? unit - 0xFEE0
        : unit == 0x3000
        ? 0x20
        : unit,
  ),
);

String _unwrap(String value) {
  final text = _ascii(value).trim().replaceFirst(RegExp(r'[。.]$'), '').trim();
  final wrapped = _paren.matchAsPrefix(text);
  return wrapped?.end == text.length
      ? (wrapped![1] ?? wrapped[2] ?? wrapped[3] ?? wrapped[4]!).trim()
      : text;
}

String? _judge(String value) => switch (_unwrap(value).toLowerCase()) {
  '√' || '✓' || '对' || '正确' || 't' || 'true' || '是' => 'true',
  '×' || '✗' || '✕' || '错' || '错误' || 'f' || 'false' || '否' => 'false',
  _ => null,
};

String? _choice(String value) {
  final answer = _unwrap(value).toUpperCase();
  if (!_choiceLetters.hasMatch(answer)) return null;
  final letters =
      _letter.allMatches(answer).map((match) => match[0]!).toSet().toList()
        ..sort();
  return letters.join(',');
}

({String body, String answer, String analysis}) _splitFields(String text) {
  final markers = _fieldMarker.allMatches(text).toList();
  if (markers.isEmpty) return (body: text.trim(), answer: '', analysis: '');
  var answer = '';
  final body = StringBuffer(text.substring(0, markers.first.start).trim());
  final analyses = <String>[];
  for (final (index, marker) in markers.indexed) {
    final end = index + 1 < markers.length
        ? markers[index + 1].start
        : text.length;
    var content = text
        .substring(marker.end, end)
        .trim()
        .replaceFirst(RegExp(r'^\*\*|\*\*$'), '')
        .trim();
    final label = marker[1] ?? marker.namedGroup('label')!;
    if (label.contains('解析') || label == '详解') {
      if (content.isNotEmpty) analyses.add(content);
    } else if (answer.isEmpty) {
      final (answerText, options) = _splitOptions(content);
      if (options.length >= 2 &&
          (_choice(answerText) != null || _judge(answerText) != null)) {
        content = answerText;
        for (final (index, option) in options.indexed) {
          body.write('\n${String.fromCharCode(65 + index)}. $option');
        }
      }
      answer = content;
    }
  }
  return (body: body.toString(), answer: answer, analysis: analyses.join('\n'));
}

String _stripOptionPrefix(String value) {
  var text = value.trim();
  var marker = _optionMarker.matchAsPrefix(_ascii(text));
  while (marker != null) {
    text = text.substring(marker.end).trim();
    marker = _optionMarker.matchAsPrefix(_ascii(text));
  }
  return text;
}

(String, List<String>) _splitOptions(String body) {
  final lines = body.split('\n');
  final stem = <String>[];
  final options = <String>[];
  for (final rawLine in lines) {
    final line = rawLine.trim();
    final ascii = _ascii(line);
    final candidates = _optionMarker.allMatches(ascii).where((match) {
      if (match.start == 0) return true;
      return _optionDelimiter.hasMatch(ascii[match.start - 1]);
    }).toList();
    final markers = <RegExpMatch>[];
    for (final (index, candidate) in candidates.indexed) {
      final label = (candidate[1] ?? candidate[2]!).toUpperCase().codeUnitAt(0);
      final expected = 'A'.codeUnitAt(0) + options.length + markers.length;
      if (label != expected) continue;
      // An A marker within prose starts options only if B follows on that line.
      // A can be the only marker at the start of its own line.
      if (markers.isEmpty && options.isEmpty && candidate.start > 0) {
        final next = index + 1 < candidates.length
            ? candidates[index + 1]
            : null;
        if ((next?[1] ?? next?[2])?.toUpperCase() != 'B') continue;
      }
      if (markers.isEmpty && options.isNotEmpty && candidate.start > 0) {
        continue;
      }
      markers.add(candidate);
    }
    if (markers.isEmpty) {
      if (options.isEmpty) {
        stem.add(line);
      } else if (line.isNotEmpty) {
        options[options.length - 1] += '\n$line';
      }
      continue;
    }
    if (markers.first.start > 0) {
      stem.add(line.substring(0, markers.first.start).trim());
    }
    for (final (index, marker) in markers.indexed) {
      final end = index + 1 < markers.length
          ? markers[index + 1].start
          : line.length;
      options.add(
        line
            .substring(marker.end, end)
            .trim()
            .replaceFirst(RegExp(r'[;；]\s*$'), ''),
      );
    }
  }
  return (stem.join('\n').trim(), options);
}

(String, String?, String?) _scrubInline(
  String stem, {
  required bool allowChoice,
  required bool allowJudgeLetters,
}) {
  String? judge;
  String? choice;
  final cleaned = stem.replaceAllMapped(_paren, (match) {
    final token = (match[1] ?? match[2] ?? match[3] ?? match[4]!).trim();
    final judgeValue = _judge(token);
    final ambiguousLetter = RegExp(
      r'^[TF]$',
      caseSensitive: false,
    ).hasMatch(_ascii(token));
    if (judgeValue != null && (allowJudgeLetters || !ambiguousLetter)) {
      judge ??= judgeValue;
      return match[3] != null || match[4] != null ? '' : '(  )';
    }
    final letters = allowChoice ? _choice(token) : null;
    final followsFunction =
        (match[1] != null || match[2] != null) &&
        _functionPrefix.hasMatch(stem.substring(0, match.start));
    if (letters != null && !followsFunction) {
      choice ??= letters;
      return '(  )';
    }
    return match[0]!;
  });
  final trailing = _judgeSuffix.firstMatch(cleaned);
  if (trailing != null) {
    final token = trailing[1] ?? trailing[2]!;
    final ambiguousLetter = RegExp(
      r'^[TF]$',
      caseSensitive: false,
    ).hasMatch(token);
    if (allowJudgeLetters || !ambiguousLetter) {
      judge ??= _judge(token);
      return (cleaned.substring(0, trailing.start).trimRight(), judge, choice);
    }
  }
  return (cleaned, judge, choice);
}

bool _hasInlineJudge(String text) {
  final (stem, judge, _) = _scrubInline(
    text,
    allowChoice: false,
    allowJudgeLetters: true,
  );
  return judge != null && stem.replaceAll(_blank, '').trim().isNotEmpty;
}

bool _looksLikeQuestion(String text) {
  final fields = _splitFields(text);
  final (_, options) = _splitOptions(fields.body);
  return fields.body.contains(
        RegExp(r'[？?]|\([A-Fa-f\s]+\)|（[A-Fa-f\s]+）|_{2,}'),
      ) ||
      fields.answer.isNotEmpty ||
      fields.analysis.isNotEmpty ||
      options.isNotEmpty;
}

class _QuestionBlock {
  _QuestionBlock(this.number, this.title, this.type);

  final int? number;
  final String title;
  final String? type;
  final lines = <String>[];
}

class _KeySection {
  String title = '';
  String? type;
  final lines = <String>[];
}

typedef _AnswerKey = ({int number, String answer, String analysis});

final _keyRange = RegExp(
  r'^(\d+)\s*[-—–~～至]\s*(\d+)\s*[:、.]?\s*([A-Fa-f\s,、，]+)$',
);
final _keyNumber = RegExp(
  r'(?:^|[\s;；,，])(?:\(\s*(\d+)\s*\)|(\d+)\s*[.、:)])\s*',
);
final _keySeparators = RegExp(r'[;,；，\s]+$');

List<_AnswerKey> _keysIn(String line, {bool inAnswerSection = false}) {
  final ascii = _ascii(line);
  final range = _keyRange.firstMatch(ascii);
  if (range != null) {
    final start = int.parse(range[1]!);
    final end = int.parse(range[2]!);
    final answers = _letter.allMatches(range[3]!.toUpperCase()).toList();
    if (answers.length != end - start + 1) return [];
    return [
      for (final (index, answer) in answers.indexed)
        (number: start + index, answer: answer[0]!, analysis: ''),
    ];
  }
  final markers = _keyNumber.allMatches(ascii).toList();
  if (markers.isEmpty || markers.first.start != 0) return [];
  final keys = <_AnswerKey>[];
  for (final (index, marker) in markers.indexed) {
    final end = index + 1 < markers.length
        ? markers[index + 1].start
        : line.length;
    final text = line
        .substring(marker.end, end)
        .replaceFirst(_keySeparators, '')
        .trim();
    final fields = _splitFields(text);
    final answer = fields.answer.isEmpty ? fields.body : fields.answer;
    final shortKey = _judge(answer) != null || _choice(answer) != null;
    if (!shortKey &&
        (!inAnswerSection || markers.length != 1 || answer.isEmpty)) {
      return [];
    }
    keys.add((
      number: int.parse(marker[1] ?? marker[2]!),
      answer: answer,
      analysis: fields.analysis,
    ));
  }
  return keys;
}

List<int> _keyCandidates(
  _KeySection key,
  List<_QuestionBlock> origins,
  Set<int> used,
) {
  final indices = List.generate(origins.length, (i) => i);
  if (key.title.isEmpty) return indices;
  final byTitle = indices.where((i) => origins[i].title == key.title).toList();
  if (byTitle.isNotEmpty) return byTitle;
  final byType = indices.where((i) => origins[i].type == key.type).toList();
  if (byType.isNotEmpty) {
    final next =
        byType.where((i) => !used.contains(i)).firstOrNull ?? byType.first;
    return byType
        .where((i) => origins[i].title == origins[next].title)
        .toList();
  }
  return indices;
}

List<List<String>> _csvRows(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  var cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final character = text[i];
    if (character == '"' && (quoted || cell.isEmpty)) {
      if (quoted && i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (!quoted && (character == ',' || character == '\n')) {
      row.add(cell.toString());
      cell = StringBuffer();
      if (character == '\n') {
        rows.add(row);
        row = [];
      }
    } else {
      cell.write(character);
    }
  }
  if (quoted) throw const FormatException('CSV 中存在未闭合的引号。');
  rows.add([...row, cell.toString()]);
  return rows;
}
