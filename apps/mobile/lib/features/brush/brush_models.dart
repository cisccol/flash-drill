import 'package:flutter/foundation.dart';

import '../../core/database/app_database.dart';
import '../../core/database/deck_repository.dart';
import '../../core/import/exam_paper_parser.dart';
import '../../core/models/study_labels.dart';

enum BrushMode {
  sequential,
  random,
  exam,
  wrongBook,
  favorites,
  custom;

  static BrushMode fromQuery(String? name) =>
      values.asNameMap()[name] ?? sequential;

  String location({
    String? deckId,
    String? questionType,
    int? startIndex,
    int? count,
    int? minutes,
  }) => Uri(
    path: '/brush',
    queryParameters: {
      'mode': name,
      'deckId': ?deckId,
      'type': ?questionType,
      if (startIndex != null) 'startIndex': '$startIndex',
      if (count != null) 'count': '$count',
      if (minutes != null) 'minutes': '$minutes',
    },
  ).toString();
}

String deckLocation(String path, String? deckId) => Uri(
  path: path,
  queryParameters: deckId == null ? null : {'deckId': deckId},
).toString();

DeckWithStats? activeDeck(List<DeckWithStats> decks, String? preferredId) =>
    decks.where((item) => item.deck.id == preferredId).firstOrNull ??
    decks.firstOrNull;

const brushQuestionTypes = [
  StudyOption('single_choice', '单选题'),
  StudyOption('multi_choice', '多选题'),
  StudyOption('judge', '判断题'),
  StudyOption('fill_blank', '填空题'),
  StudyOption('short_answer', '简答题'),
];

String brushTypeLabel(String type) =>
    brushQuestionTypes
        .where((option) => option.code == type)
        .firstOrNull
        ?.label ??
    '简答题';

String brushTypeFilterLabel(String type) =>
    type == 'choice' ? '选择题' : brushTypeLabel(type);

List<({String code, String label, int count})> deckTypeFilters(
  Map<String, int> typeCounts,
) {
  final single = typeCounts['single_choice'] ?? 0;
  final multi = typeCounts['multi_choice'] ?? 0;
  return [
    if (single > 0 && multi > 0)
      (
        code: 'choice',
        label: brushTypeFilterLabel('choice'),
        count: single + multi,
      ),
    for (final type in brushQuestionTypes)
      if (typeCounts[type.code] case final count? when count > 0)
        (code: type.code, label: type.label, count: count),
  ];
}

ParsedExamQuestion parsedDeckQuestion(DeckQuestion question) =>
    ParsedExamQuestion(
      questionType: question.questionType,
      stem: question.stem,
      options: StudyLabels.decodeStringList(question.optionsJson),
      answer: question.answer,
      analysis: question.analysis,
      sectionTitle: question.sectionTitle,
    );

Set<String> choiceLetters(String answer) => answer
    .split(',')
    .map((letter) => letter.trim())
    .where((s) => s.isNotEmpty)
    .toSet();

String displayBrushAnswer(String type, String answer) {
  if (answer.trim().isEmpty) return '未提供参考答案';
  return switch (type) {
    'judge' => switch (answer) {
      'true' => '正确',
      'false' => '错误',
      _ => answer,
    },
    'multi_choice' => choiceLetters(answer).join(', '),
    _ => answer,
  };
}

bool matchesBrushAnswer(DeckQuestion question, String answer) {
  final reference = question.answer.trim();
  if (reference.isEmpty || answer.trim().isEmpty) return false;
  if (question.questionType == 'multi_choice') {
    return setEquals(choiceLetters(reference), choiceLetters(answer));
  }
  return answer.trim() == reference;
}
