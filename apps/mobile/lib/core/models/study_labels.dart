import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';

class StudyOption {
  const StudyOption(this.code, this.label);
  final String code;
  final String label;
}

abstract final class StudyLabels {
  static const stages = [
    StudyOption('primary', '小学'),
    StudyOption('junior_high', '初中'),
    StudyOption('senior_high', '高中'),
    StudyOption('university', '大学 / 考试'),
    StudyOption('other', '其他'),
  ];

  static const subjects = [
    StudyOption('math', '数学'),
    StudyOption('physics', '物理'),
    StudyOption('chemistry', '化学'),
    StudyOption('english', '英语'),
    StudyOption('chinese', '语文'),
    StudyOption('biology', '生物'),
    StudyOption('history', '历史'),
    StudyOption('geography', '地理'),
    StudyOption('politics', '政治'),
    StudyOption('cs', '计算机'),
    StudyOption('economics', '经管'),
    StudyOption('other', '其他'),
  ];

  static const questionTypes = [
    StudyOption('single_choice', '单选题'),
    StudyOption('multi_choice', '多选题'),
    StudyOption('judge', '判断题'),
    StudyOption('fill_blank', '填空题'),
    StudyOption('short_answer', '计算 / 解答'),
    StudyOption('essay', '论述 / 作文'),
  ];

  static const errorReasons = [
    StudyOption('concept', '概念不清'),
    StudyOption('calculation', '计算粗心'),
    StudyOption('reading', '审题偏差'),
    StudyOption('method', '思路卡壳'),
    StudyOption('knowledge_gap', '知识点遗忘'),
    StudyOption('other', '其他原因'),
  ];

  static String stageLabel(String code) => _lookup(stages, code);
  static String subjectLabel(String code) => _lookup(subjects, code);
  static String questionTypeLabel(String code) => _lookup(questionTypes, code);
  static String errorReasonLabel(String? code) =>
      code == null || code.isEmpty ? '未填写' : _lookup(errorReasons, code);

  static String examWeightLabel(int weight) => switch (weight) {
    >= 3 => '核心必考',
    2 => '高频重点',
    _ => '基础了解',
  };

  static String sourceTypeLabel(String sourceType) => switch (sourceType) {
    'imported' => '自有题库',
    'ai_variant' => 'AI 变式',
    'ai_from_knowledge' => 'AI 自测',
    'builtin' => '内置示例',
    _ => sourceType,
  };

  static bool isObjectiveType(String questionType) =>
      questionType == 'single_choice' ||
      questionType == 'multi_choice' ||
      questionType == 'judge';

  static String masteryLabel(int score) {
    if (score >= 80) return '已掌握';
    if (score >= 45) return '有点模糊';
    return '待巩固';
  }

  static Color masteryColor(BuildContext context, int score) {
    final ext = Theme.of(context).extension<MasteryColors>()!;
    if (score >= 80) return ext.mastered;
    if (score >= 45) return ext.vague;
    return ext.weak;
  }

  static List<String> decodeStringList(String jsonText) {
    try {
      final parsed = jsonDecode(jsonText);
      if (parsed is List) {
        return parsed.map((e) => e.toString()).where((s) => s.isNotEmpty).toList();
      }
    } on FormatException {
      return const [];
    }
    return const [];
  }

  static String encodeStringList(List<String> items) =>
      jsonEncode(items.map((e) => e.trim()).where((e) => e.isNotEmpty).toList());

  static String optionLetter(int index) =>
      String.fromCharCode('A'.codeUnitAt(0) + index);

  /// Strips raw Markdown/LaTeX markers for compact single-line dropdown labels.
  static String plainSnippet(String raw, {int maxLength = 42}) {
    var text = raw
        .replaceAll(RegExp(r'\$\$?'), '')
        .replaceAll(RegExp(r'\\(?:frac|lim|sin|cos|tan|ln|sqrt|int|text|left|right|cdot|times|neq|ge|le|in|to)\b'), ' ')
        .replaceAll(RegExp(r'\\[a-zA-Z]+'), '')
        .replaceAll(RegExp(r'[*_`#{}]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.length > maxLength) {
      text = '${text.substring(0, maxLength)}…';
    }
    return text;
  }

  static String _lookup(List<StudyOption> options, String code) {
    for (final item in options) {
      if (item.code == code) return item.label;
    }
    return code;
  }
}
