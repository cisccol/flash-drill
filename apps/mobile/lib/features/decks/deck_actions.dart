import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../core/database/app_database.dart';
import '../../core/database/deck_repository.dart';
import '../../core/pdf/exam_paper_builder.dart';
import '../brush/brush_ui.dart';

Future<bool> confirmDeckAction(
  BuildContext context, {
  required String title,
  required String message,
  required String label,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => dialog.pop(false),
            child: const Text('取消'),
          ),
          FilledButton(onPressed: () => dialog.pop(true), child: Text(label)),
        ],
      ),
    ) ??
    false;

Future<void> exportDeckQuestions(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  required Future<List<DeckQuestion>> Function() loadQuestions,
}) async {
  final media = ref.read(mediaStoreProvider);
  final builder = ref.read(examPaperBuilderProvider);
  final exporter = ref.read(fileExportServiceProvider);
  try {
    final questions = await loadQuestions();
    if (questions.isEmpty) {
      if (context.mounted) brushMessage(context, '没有可导出的题目。');
      return;
    }
    final images = await media.readAllReferenced(
      questions
          .map((question) => question.figureImagePath)
          .whereType<String>()
          .toSet(),
    );
    final html = builder.buildDeckPaperHtml(
      questions: questions,
      options: ExamPaperOptions(title: title),
      mediaBytes: images,
    );
    final result = await exporter.exportPrintableHtml(
      fileName: 'study_paper_${DateTime.now().millisecondsSinceEpoch}.html',
      htmlContent: html,
    );
    if (context.mounted) {
      brushMessage(
        context,
        result.openedInBrowser ? '已打开可打印试卷' : '已保存到 ${result.locationLabel}',
      );
    }
  } catch (_) {
    if (context.mounted) brushMessage(context, '导出试卷失败，请重试。');
  }
}

String deckExamCountdown(DateTime examDate, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final localToday = DateTime.utc(today.year, today.month, today.day);
  final difference = examDate.toUtc().difference(localToday).inDays;
  return switch (difference) {
    > 0 => '距考试 $difference 天',
    < 0 => '已过 ${-difference} 天',
    _ => '今天考试',
  };
}

enum _ExamDateAction { change, clear }

Future<void> editDeckExamDate(
  BuildContext context,
  DeckRepository repository,
  QuestionDeck deck,
) async {
  final saved = deck.examDate?.toUtc();
  final initial = saved == null
      ? DateUtils.dateOnly(DateTime.now())
      : DateTime(saved.year, saved.month, saved.day);
  try {
    if (saved != null) {
      final action = await showDialog<_ExamDateAction>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('考试日期'),
          content: Text(
            MaterialLocalizations.of(dialog).formatFullDate(initial),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, _ExamDateAction.clear),
              child: const Text('清除日期'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, _ExamDateAction.change),
              child: const Text('更改日期'),
            ),
          ],
        ),
      );
      if (!context.mounted || action == null) return;
      if (action == _ExamDateAction.clear) {
        await repository.setDeckExamDate(deck.id, null);
        return;
      }
    }
    final date = await showDatePicker(
      context: context,
      helpText: '设置考试日期',
      initialDate: initial,
      firstDate: DateTime(initial.year < 1900 ? initial.year : 1900),
      lastDate: DateTime(initial.year > 2200 ? initial.year : 2200, 12, 31),
    );
    if (date != null) await repository.setDeckExamDate(deck.id, date);
  } catch (_) {
    if (context.mounted) brushMessage(context, '考试日期更新失败，请重试。');
  }
}
