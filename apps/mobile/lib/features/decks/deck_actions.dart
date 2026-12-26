import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../core/database/app_database.dart';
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
