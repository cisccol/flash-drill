import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_mistake_book/core/import/exam_paper_parser.dart';
import 'package:smart_mistake_book/core/network/ai_provider_presets.dart';
import 'package:smart_mistake_book/features/brush/brush_models.dart';
import 'package:smart_mistake_book/features/brush/scratchpad_overlay.dart';
import 'package:smart_mistake_book/features/settings/settings_page.dart';

import 'support/brush_app.dart';

Finder option(String key) => find.byKey(ValueKey('option-$key')).hitTestable();
Finder answerCell(int index) => find.byKey(ValueKey('answer-sheet-$index'));
Finder answerSheet() => find.textContaining(RegExp(r'^答题卡  '));
int pageCount(WidgetTester tester) => tester
    .widget<PageView>(find.byType(PageView))
    .childrenDelegate
    .estimatedChildCount!;

void main() {
  brushWidgetTest(
    '390 × 844 shows exactly three tabs and uncluttered practice modes',
    (app, tester) async {
      await app.launch();
      expect(
        tester
            .widgetList<NavigationDestination>(
              find.byType(NavigationDestination),
            )
            .map((destination) => destination.label),
        ['刷题', '题库', '我的'],
      );
      for (final mode in ['顺序刷题', '随机刷题', '模拟考试']) {
        expect(find.text(mode), findsOneWidget);
      }
      expect(find.textContaining('背题模式'), findsNothing);
      expect(find.textContaining('难度等级'), findsNothing);
      await app.text('开始刷题');
      expect(find.byType(PageView), findsOneWidget);
      expect(find.textContaining('背题模式'), findsNothing);
      expect(find.textContaining('难度等级'), findsNothing);
    },
  );

  brushWidgetTest(
    'all 16 starter questions are reachable and a corrected wrong question is slain',
    (app, tester) async {
      await app.launch();
      final id = (await app.repo.listDecksWithStats()).single.deck.id;
      await app.text('开始刷题');
      expect(pageCount(tester), 16);
      await app.tap(option('A'));
      expect(find.text('已自动加入错题本'), findsOneWidget);
      expect((await app.repo.listWrongBook(deckId: id)).single.wrongCount, 1);
      await app.tap(answerSheet());
      await app.tap(answerCell(16));
      expect(find.text('16 / 16'), findsOneWidget);
      expect(find.text('完成本轮'), findsOneWidget);
      await app.tap(find.byType(BackButton));
      expect((await app.repo.getDeck(id))!.lastPosition, 15);
      await app.text('错题本');
      await app.text('重刷错题 (1 题)');
      await app.tap(option('C'));
      expect(find.text('已斩除 ✓'), findsOneWidget);
      expect(await app.repo.listWrongBook(deckId: id), isEmpty);
    },
  );

  brushWidgetTest(
    'opens, draws, clears, and closes scratchpad before jumping via answer sheet',
    (app, tester) async {
      await app.launch();
      await app.text('开始刷题');
      await app.tap(find.byTooltip('草稿纸'));
      final canvas = find.byKey(ScratchpadOverlay.canvasKey);
      expect(canvas, findsOneWidget);
      final clear = find.widgetWithIcon(
        IconButton,
        Icons.delete_outline_rounded,
      );
      expect(tester.widget<IconButton>(clear).onPressed, isNull);
      await tester.dragFrom(tester.getCenter(canvas), const Offset(44, 64));
      await tester.pump();
      expect(tester.widget<IconButton>(clear).onPressed, isNotNull);
      await app.tap(find.byTooltip('撤销'));
      expect(tester.widget<IconButton>(clear).onPressed, isNull);
      await tester.dragFrom(tester.getCenter(canvas), const Offset(-36, 51));
      await tester.pump();
      await app.tap(find.byTooltip('清空'));
      expect(tester.widget<IconButton>(clear).onPressed, isNull);
      await app.tap(find.byTooltip('收起'));
      expect(canvas, findsNothing);
      await app.tap(answerSheet());
      await app.tap(answerCell(11));
      expect(find.text('11 / 16'), findsOneWidget);
      expect(find.text('正确'), findsOneWidget);
    },
  );

  brushWidgetTest(
    'exam holds answers until submission, saves its result, and reviews mistakes',
    (app, tester) async {
      final deck = await app.repo.createDeckWithQuestions(
        title: '模拟题库',
        questions: const [
          ParsedExamQuestion(stem: '第一道选择题', options: ['一', '二'], answer: 'A'),
          ParsedExamQuestion(stem: '第二道选择题', options: ['一', '二'], answer: 'A'),
        ],
      );
      await app.launch();
      await app.text('模拟考试');
      expect(find.text('全部 2 题'), findsOneWidget);
      await app.text('开始考试');
      await app.tap(find.byType(BackButton));
      expect(find.text('退出本次考试？'), findsOneWidget);
      await app.text('继续考试');
      await app.tap(option('B'));
      expect(find.text('答案与解析'), findsNothing);
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.text('交卷'), findsNothing);
      await app.text('下一题');
      expect(find.text('2 / 2'), findsOneWidget);
      expect(find.text('交卷'), findsOneWidget);
      expect(find.text('下一题'), findsNothing);
      await app.tap(option('A'));
      expect(
        (await app.repo.listDeckQuestions(deck.id))
            .every((q) => q.attemptCount == 0),
        isTrue,
      );
      expect(await app.repo.listWrongBook(), isEmpty);

      await app.text('交卷');
      expect(find.text('50 分'), findsOneWidget);
      expect(find.text('答对 1 / 2 题'), findsOneWidget);
      expect((await app.repo.listWrongBook()).single.attemptCount, 1);
      final exam = await app.db.select(app.db.deckExamRecords).getSingle();
      expect(exam.deckId, deck.id);
      expect(exam.totalCount, 2);
      expect(exam.wrongCount, 1);
      await app.text('只看错题');
      expect(pageCount(tester), 1);
      expect(find.text('答案与解析'), findsOneWidget);
      await app.text('考试结果');
      await app.text('返回首页');
      expect(app.tab('刷题'), findsOneWidget);
    },
  );

  brushWidgetTest('answer sheet can submit an exam from the first question', (
    app,
    tester,
  ) async {
    await app.repo.createDeckWithQuestions(
      title: '提前交卷题库',
      questions: const [
        ParsedExamQuestion(stem: '第一道选择题', options: ['一', '二'], answer: 'A'),
        ParsedExamQuestion(stem: '第二道选择题', options: ['一', '二'], answer: 'A'),
      ],
    );
    await app.launch();
    await app.text('模拟考试');
    await app.text('开始考试');
    await app.tap(option('A'));
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('交卷'), findsNothing);

    await app.tap(answerSheet());
    expect(find.text('已答 1 · 未答 1'), findsOneWidget);
    await app.text('交卷');
    expect(find.text('答题卡'), findsNothing);
    expect(find.text('答对 1 / 2 题'), findsOneWidget);
  });

  brushWidgetTest(
    'previews parsed Chinese text, separates answers, and practices all imported items',
    (app, tester) async {
      await app.launch();
      await app.tap(app.tab('题库'));
      await app.text('导入题库');
      await app.text('粘贴文本');
      await tester.enterText(
        find.byType(TextField),
        [
          '一、判断题',
          '1. 地球绕太阳公转。(√)',
          '二、单选题',
          '2. 下列哪项是行星？(A)',
          'A. 地球 B. 太阳',
          '答案：A',
          '解析：地球是行星。',
          '三、简答题',
          for (var i = 3; i <= 20; i++) ...[
            '$i. 简述概念 $i。',
            '答案：概念 $i 的说明。',
            '解析：示例解析 $i。',
          ],
        ].join('\n'),
      );
      await app.text('本地极速解析');
      expect(find.text('核对题目'), findsOneWidget);
      expect(find.text('共识别 20 题'), findsOneWidget);
      expect((await app.repo.listDecksWithStats()), hasLength(1));
      await tester.enterText(find.widgetWithText(TextField, '题库名称'), '导入验证题库');
      await app.tap(find.textContaining('确认导入并开刷'));
      expect(pageCount(tester), 20);
      expect(find.text('1 / 20'), findsOneWidget);
      final deck = (await app.repo.listDecksWithStats()).singleWhere(
        (item) => item.deck.title == '导入验证题库',
      );
      final stored = await app.repo.listDeckQuestions(deck.deck.id);
      expect(stored.first.questionType, 'judge');
      expect(stored.first.answer, 'true');
      expect(stored[1].answer, 'A');
      expect(stored[1].analysis, '地球是行星。');
      expect(
        stored.every(
          (q) => !RegExp(r'\(√\)|\(A\)|答案[:：]|解析[:：]').hasMatch(q.stem),
        ),
        isTrue,
      );
      expect((await app.prefs.load()).activeDeckId, deck.deck.id);
    },
  );

  brushWidgetTest(
    'preserves nine BYOK presets and links missing AI credentials to settings',
    (app, tester) async {
      await app.launch();
      await app.tap(app.tab('我的'));
      await app.text('AI 模型接入（导入 API Key）');
      expect(find.byType(SettingsPage), findsOneWidget);
      await app.text('直连大模型');
      final dropdown = tester.widget<DropdownButtonFormField<String>>(
        find.byKey(const ValueKey('provider:aliyun_bailian')),
      );
      expect(dropdown.key, const ValueKey('provider:aliyun_bailian'));
      final button = tester.widget<DropdownButton<String>>(
        find.byType(DropdownButton<String>),
      );
      expect(
        button.items!.map((item) => item.value),
        kAiProviderPresets.map((item) => item.id),
      );
      expect(button.items, hasLength(9));
      await app.tap(find.byType(BackButton));
      await app.tap(app.tab('刷题'));
      await app.text('开始刷题');
      await app.tap(option('A'));
      await tester.ensureVisible(find.text('AI 讲透这题'));
      await app.text('AI 讲透这题');
      expect(find.text('请先配置自己的 API Key，再使用这项 AI 功能。'), findsOneWidget);
      expect(app.settings.clientRequests, 0);
      await app.tap(find.text('去填写 API Key').hitTestable());
      expect(find.byType(SettingsPage), findsOneWidget);
    },
  );

  brushWidgetTest(
    'cancels correct-answer auto-advance on manual navigation and advances on the next correct answer',
    (app, tester) async {
      await app.launch();
      await app.text('开始刷题');
      await tester.tap(option('C'));
      await tester.pump();
      await tester.drag(find.byType(PageView), const Offset(-320, 0));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 520));
      expect(find.text('2 / 16'), findsOneWidget);

      await tester.tap(option('B'));
      await tester.pump(const Duration(milliseconds: 520));
      await tester.pumpAndSettle();
      expect(find.text('3 / 16'), findsOneWidget);
    },
  );

  brushWidgetTest(
    'similar questions in a pushed custom session stay transient and cannot be starred',
    (app, tester) async {
      await app.launch();
      await app.text('开始刷题');
      await app.push(
        BrushMode.custom.location(),
        extra: const [
          ParsedExamQuestion(stem: '额外练习', options: ['甲', '乙'], answer: 'A'),
        ],
      );
      expect(pageCount(tester), 1);
      final star = find.widgetWithIcon(IconButton, Icons.star_border_rounded);
      expect(tester.widget<IconButton>(star).onPressed, isNull);
      await app.tap(option('B'));
      expect(find.text('答案与解析'), findsOneWidget);
      expect(await app.repo.listWrongBook(), isEmpty);
      expect((await app.repo.listDecksWithStats()).single.totalCount, 16);
      await app.text('完成本轮');
      expect(pageCount(tester), 16);
    },
  );

  brushWidgetTest(
    'opens the final question of a 1,001-question imported deck',
    (app, tester) async {
      final deck = await app.repo.createDeckWithQuestions(
        title: '大型题库',
        questions: [
          for (var i = 1; i <= 1001; i++)
            ParsedExamQuestion(
              stem: '第 $i 个概念是什么？',
              options: const ['甲', '乙'],
              answer: 'A',
            ),
        ],
      );
      await app.launch();
      await app.push(
        BrushMode.sequential.location(deckId: deck.id, startIndex: 999),
      );
      expect(pageCount(tester), 1001);
      expect(find.text('1000 / 1001'), findsOneWidget);
      await app.text('下一题');
      expect(find.text('1001 / 1001'), findsOneWidget);
      expect(find.text('完成本轮'), findsOneWidget);
    },
  );
}
