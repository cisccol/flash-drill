import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_mistake_book/core/import/exam_paper_parser.dart';
import 'package:smart_mistake_book/core/storage/file_export.dart';

import 'support/brush_app.dart';

class _Export extends Fake implements FileExportService {
  String? html;

  @override
  Future<ExportResult> exportPrintableHtml({
    required String fileName,
    required String htmlContent,
  }) async {
    html = htmlContent;
    return ExportResult(locationLabel: fileName);
  }
}

void main() {
  brushWidgetTest('filters, selects, edits, and exports deck questions', (
    app,
    tester,
  ) async {
    final export = _Export();
    await app.repo.createDeckWithQuestions(
      title: '代数',
      category: '数学',
      questions: const [
        ParsedExamQuestion(stem: '代数题干', options: ['一', '二'], answer: 'B'),
      ],
    );
    await app.repo.createDeckWithQuestions(
      title: '通识',
      category: '通识',
      questions: const [
        ParsedExamQuestion(
          questionType: 'judge',
          stem: '水在标准气压下沸腾。',
          answer: 'true',
        ),
      ],
    );
    await app.launch(exporter: export);
    await app.tap(app.tab('题库'));
    expect(find.text('全部分组'), findsOneWidget);
    await app.text('数学');
    expect(
      find.descendant(of: find.byType(Card), matching: find.text('通识')),
      findsNothing,
    );

    await app.tap(find.byTooltip('题库操作'));
    await app.text('重命名');
    await tester.enterText(find.widgetWithText(TextField, '题库名称'), '函数复习');
    await app.text('保存');
    await app.text('函数复习');
    await app.text('添加一题');
    await tester.enterText(find.widgetWithText(TextFormField, '题干'), '二元方程');
    await tester.enterText(
      find.widgetWithText(TextFormField, '选项（每行一个）'),
      '四\n五',
    );
    await tester.enterText(find.widgetWithText(TextFormField, '答案'), 'A');
    await app.text('保存题目');

    await tester.enterText(find.byType(TextField), '二元');
    await tester.pumpAndSettle();
    expect(find.text('1. 代数题干'), findsNothing);
    await app.text('2. 二元方程');
    await tester.enterText(find.widgetWithText(TextFormField, '题干'), '函数图像');
    await app.text('保存题目');
    await tester.enterText(find.byType(TextField), '函数');
    await tester.pumpAndSettle();
    expect(find.text('2. 函数图像'), findsOneWidget);

    await app.tap(find.byType(BackButton));
    await app.tap(find.byTooltip('题库操作'));
    await app.text('导出可打印试卷');
    expect(export.html, contains('函数图像'));
    expect(export.html, contains('A. 四'));
    expect(export.html, contains('打印 / 保存为 PDF'));
    expect(export.html, isNot(contains('难度')));
  });

  brushWidgetTest(
    'changes reading skin and keeps favorites linked to real questions',
    (app, tester) async {
      await app.launch();
      await app.tap(app.tab('我的'));
      await tester.ensureVisible(find.text('温润纸感'));
      await app.text('温润纸感');
      final warm = Theme.of(tester.element(find.byType(NavigationBar)));
      expect(warm.scaffoldBackgroundColor, const Color(0xfff5efe4));
      await app.text('静谧暗夜');
      final dark = Theme.of(tester.element(find.byType(NavigationBar)));
      expect(dark.brightness, Brightness.dark);
      expect(dark.scaffoldBackgroundColor, const Color(0xff0e1117));

      await app.tap(app.tab('刷题'));
      await app.text('开始刷题');
      await app.tap(find.byTooltip('收藏此题'));
      await app.tap(find.byType(BackButton));
      await app.text('我的收藏');
      expect(find.text('刷收藏题 (1 题)'), findsOneWidget);
      await app.text('刷收藏题 (1 题)');
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.byTooltip('取消收藏'), findsOneWidget);
      await app.tap(find.byType(BackButton));
      await app.tap(find.byTooltip('取消收藏'));
      expect(find.text('还没有收藏的题目'), findsOneWidget);
    },
  );
}
