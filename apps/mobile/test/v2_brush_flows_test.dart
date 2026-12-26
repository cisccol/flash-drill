import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_mistake_book/app/app_theme.dart';
import 'package:smart_mistake_book/core/import/exam_paper_parser.dart';
import 'package:smart_mistake_book/core/network/ai_provider_presets.dart';
import 'package:smart_mistake_book/core/storage/study_prefs.dart';
import 'package:smart_mistake_book/core/widgets/safe_math_markdown.dart';
import 'package:smart_mistake_book/features/brush/brush_models.dart';
import 'package:smart_mistake_book/features/brush/brush_session_page.dart';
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

const _writtenQuestions = [
  ParsedExamQuestion(
    questionType: 'fill_blank',
    stem: '水的化学式是____',
    answer: 'H₂O',
  ),
  ParsedExamQuestion(
    questionType: 'fill_blank',
    stem: '空气中最多的气体是____',
    answer: '氮气',
  ),
];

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
      expect(find.text('按题型刷'), findsOneWidget);
      for (final label in ['选择题 12', '单选题 10', '多选题 2', '判断题 4']) {
        expect(find.widgetWithText(ActionChip, label), findsOneWidget);
      }
      expect(find.textContaining('填空题'), findsNothing);
      expect(find.textContaining('简答题'), findsNothing);
      expect(find.textContaining('背题模式'), findsNothing);
      expect(find.textContaining('难度等级'), findsNothing);
      await app.text('开始刷题');
      expect(find.byType(PageView), findsOneWidget);
      expect(find.textContaining('背题模式'), findsNothing);
      expect(find.textContaining('难度等级'), findsNothing);
    },
  );

  brushWidgetTest('390 × 844 shows the About sheet and both credits', (
    app,
    tester,
  ) async {
    await app.launch();
    await app.tap(app.tab('我的'));
    final about = find.widgetWithText(ListTile, '关于');
    await tester.scrollUntilVisible(about, 150);
    await tester.drag(
      find.byType(ListView).hitTestable().last,
      const Offset(0, -100),
    );
    await tester.pumpAndSettle();
    expect(find.text('Flash Drill · v2.2.1'), findsOneWidget);
    await app.tap(about);

    final sheet = find.byType(BottomSheet);
    for (final label in [
      '错题小助手 · Flash Drill',
      '版本 v2.2.1',
      '制作人员',
      'caishen',
      'jacksakuya',
    ]) {
      expect(
        find.descendant(of: sheet, matching: find.text(label)).hitTestable(),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });

  brushWidgetTest('shows only present types and hides filters for one type', (
    app,
    tester,
  ) async {
    await app.repo.createDeckWithQuestions(
      title: '填空与简答',
      questions: const [
        ..._writtenQuestions,
        ParsedExamQuestion(
          questionType: 'short_answer',
          stem: '解释水循环',
          answer: '蒸发、凝结和降水',
        ),
      ],
    );
    await app.repo.createDeckWithQuestions(
      title: '只含填空',
      questions: _writtenQuestions,
    );
    await app.launch();
    expect(find.text('按题型刷'), findsOneWidget);
    expect(
      tester
          .widgetList<ActionChip>(find.byType(ActionChip))
          .map((chip) => (chip.label as Text).data),
      ['填空题 2', '简答题 1'],
    );

    await app.tap(find.widgetWithText(OutlinedButton, '填空与简答'));
    await app.text('只含填空');
    expect(find.text('按题型刷'), findsNothing);
    expect(find.byType(ActionChip), findsNothing);
    await app.text('模拟考试');
    expect(find.text('全部题型'), findsNothing);
    expect(find.text('全部 2 题'), findsOneWidget);
  });

  brushWidgetTest(
    'type chips resume independently of full deck and reset with it',
    (app, tester) async {
      await app.launch();
      final deck = (await app.repo.listDecksWithStats()).single.deck;
      await app.repo.updateLastPosition(deck.id, 5);
      await tester.pumpAndSettle();
      Future<void> back() => app.tap(find.byType(BackButton));
      await app.text('单选题 10');
      await app.text('下一题');
      await app.text('下一题');
      expect(find.text('单选题 · 3 / 10'), findsOneWidget);
      await back();
      await app.text('选择题 12');
      expect(find.text('选择题 · 1 / 12'), findsOneWidget);
      await app.text('下一题');
      await back();
      await app.text('继续刷题');
      expect(find.text('6 / 16'), findsOneWidget);
      await back();
      await app.text('单选题 10');
      expect(find.text('单选题 · 3 / 10'), findsOneWidget);
      await back();
      await app.text('选择题 12');
      expect(find.text('选择题 · 2 / 12'), findsOneWidget);
      await back();
      await app.tap(app.tab('题库'));
      await app.tap(find.byTooltip('题库操作'));
      await app.text('重置进度');
      await app.text('重置');
      expect((await app.prefs.load()).typePositions, isEmpty);
      await app.tap(app.tab('刷题'));
      await app.text('单选题 10');
      expect(find.text('单选题 · 1 / 10'), findsOneWidget);
    },
  );

  brushWidgetTest(
    'mastering the final typed question clamps detail resume and deletion clears it',
    (app, tester) async {
      await app.launch();
      final deck = (await app.repo.listDecksWithStats()).single.deck;
      await app.text('判断题 4');
      await app.tap(answerSheet());
      await app.tap(answerCell(4));
      await app.text('标熟');
      expect(find.text('判断题 · 3 / 3'), findsOneWidget);
      expect((await app.prefs.load()).typePositionFor(deck.id, 'judge'), 2);
      await app.tap(find.byType(BackButton));
      await app.tap(app.tab('题库'));
      await app.text(deck.title);
      final judge = find.widgetWithText(ChoiceChip, '判断题');
      await tester.ensureVisible(judge);
      await tester.pumpAndSettle();
      await app.tap(judge);
      await app.text('刷判断题 (3)');
      expect(find.text('判断题 · 3 / 3'), findsOneWidget);
      await app.tap(find.byType(BackButton));
      await app.tap(find.byType(BackButton));
      await app.tap(find.byTooltip('题库操作'));
      await app.text('删除题库');
      await app.text('删除');
      expect((await app.prefs.load()).typePositions, isEmpty);
    },
  );

  brushWidgetTest(
    'one-tap judge practice records a wrong answer and preserves deck resume',
    (app, tester) async {
      await app.launch();
      final id = (await app.repo.listDecksWithStats()).single.deck.id;
      final judges = await app.repo.listDeckQuestions(
        id,
        questionType: 'judge',
      );
      await app.repo.updateLastPosition(id, 7);
      await tester.pumpAndSettle();
      await app.text('判断题 4');

      expect(find.byType(BrushSessionPage), findsOneWidget);
      expect(find.text('判断题 · 1 / 4'), findsOneWidget);
      expect(pageCount(tester), judges.length);
      expect(option('A'), findsNothing);
      expect((await app.repo.getDeck(id))!.lastPosition, 7);
      await app.tap(option(judges.first.answer == 'true' ? 'false' : 'true'));
      expect(find.text('已自动加入错题本'), findsOneWidget);
      expect(
        (await app.repo.listWrongBook(deckId: id)).single.id,
        judges.first.id,
      );

      await app.text('下一题');
      expect(find.text('判断题 · 2 / 4'), findsOneWidget);
      await app.tap(answerSheet());
      await app.tap(answerCell(4));
      expect(find.text('判断题 · 4 / 4'), findsOneWidget);
      expect(find.text('完成本轮'), findsOneWidget);
      await app.tap(find.byType(BackButton));
      expect((await app.repo.getDeck(id))!.lastPosition, 7);
      await app.text('继续刷题');
      expect(find.text('8 / 16'), findsOneWidget);
      expect(pageCount(tester), 16);
    },
  );

  brushWidgetTest(
    'deck detail combines search and type filters and launches practice',
    (app, tester) async {
      await app.repo.createDeckWithQuestions(
        title: '综合复习',
        questions: const [
          ParsedExamQuestion(stem: '选出行星', options: ['地球', '太阳'], answer: 'A'),
          ..._writtenQuestions,
        ],
      );
      await app.launch();
      await app.tap(app.tab('题库'));
      await app.text('综合复习');
      expect(find.text('1. 选出行星'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, '选择题'), findsNothing);
      await app.tap(find.widgetWithText(ChoiceChip, '填空题'));
      expect(find.text('1. 选出行星'), findsNothing);
      expect(find.text('2. 水的化学式是____'), findsOneWidget);
      expect(find.text('3. 空气中最多的气体是____'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '空气');
      await tester.pumpAndSettle();
      expect(find.text('2. 水的化学式是____'), findsNothing);
      expect(find.text('3. 空气中最多的气体是____'), findsOneWidget);
      await app.text('刷填空题 (2)');
      expect(find.text('填空题 · 1 / 2'), findsOneWidget);
      expect(pageCount(tester), 2);
      expect(find.byType(TextFormField), findsOneWidget);
    },
  );

  brushWidgetTest(
    'type selection updates exam sizes and limits exam questions',
    (app, tester) async {
      final deck = await app.repo.createDeckWithQuestions(
        title: '分题型模拟',
        questions: [
          for (var i = 0; i < 55; i++)
            ParsedExamQuestion(
              stem: '选择练习 $i',
              options: ['甲', '乙'],
              answer: 'A',
            ),
          const ParsedExamQuestion(
            questionType: 'judge',
            stem: '地球绕太阳公转',
            answer: 'true',
          ),
          const ParsedExamQuestion(
            questionType: 'judge',
            stem: '太阳绕地球公转',
            answer: 'false',
          ),
        ],
      );
      await app.launch();
      await app.text('模拟考试');
      final allTypes = find.widgetWithText(ChoiceChip, '全部题型');
      expect(tester.widget<ChoiceChip>(allTypes).selected, isTrue);
      for (final size in ['20 题', '50 题', '全部 57 题']) {
        expect(find.widgetWithText(ChoiceChip, size), findsOneWidget);
      }
      final judgeType = find.widgetWithText(ChoiceChip, '判断题');
      await app.tap(judgeType);
      expect(tester.widget<ChoiceChip>(judgeType).selected, isTrue);
      expect(find.text('20 题'), findsNothing);
      expect(find.text('50 题'), findsNothing);
      expect(find.text('全部 57 题'), findsNothing);
      final allJudges = find.widgetWithText(ChoiceChip, '全部 2 题');
      expect(tester.widget<ChoiceChip>(allJudges).selected, isTrue);

      await app.text('开始考试');
      expect(find.text('判断题 · 1 / 2'), findsOneWidget);
      expect(pageCount(tester), 2);
      await app.tap(option('true'));
      await app.text('下一题');
      expect(find.text('判断题 · 2 / 2'), findsOneWidget);
      await app.tap(option('true'));
      await app.text('交卷');
      expect(find.text('答对 1 / 2 题'), findsOneWidget);
      final exam = await app.db.select(app.db.deckExamRecords).getSingle();
      expect(exam.deckId, deck.id);
      expect(exam.totalCount, 2);
      expect((await app.repo.listWrongBook()).single.questionType, 'judge');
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
  brushWidgetTest(
    'correct single choice advances after 280 ms with no explanation flash',
    (app, tester) async {
      await app.launch();
      await app.text('开始刷题');
      await tester.tap(option('C'));
      await tester.pump(const Duration(milliseconds: 279));
      expect(find.text('1 / 16'), findsOneWidget);
      expect(find.text('答案与解析'), findsNothing);
      expect(
        find.byIcon(Icons.check_circle_outline_rounded).hitTestable(),
        findsOneWidget,
      );
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump(const Duration(milliseconds: 221));
      await tester.pumpAndSettle();
      expect(find.text('2 / 16'), findsOneWidget);
      expect(find.text('答案与解析'), findsNothing);
      await app.text('上一题');
      expect(find.text('查看解析'), findsOneWidget);
      expect(find.text('答案与解析'), findsNothing);
      await tester.ensureVisible(find.text('查看解析'));
      await app.text('查看解析');
      expect(find.text('答案与解析'), findsOneWidget);
    },
  );

  brushWidgetTest(
    'reveals correct answers when requested and keeps a fast correct last answer collapsed',
    (app, tester) async {
      await app.prefs.save(const StudyPrefs(autoAdvanceOnCorrect: false));
      await app.repo.createDeckWithQuestions(
        title: '解析显示',
        questions: const [
          ParsedExamQuestion(stem: '单选', options: ['甲', '乙'], answer: 'A'),
          ParsedExamQuestion(
            questionType: 'multi_choice',
            stem: '多选',
            options: ['甲', '乙', '丙'],
            answer: 'A,C',
          ),
          ParsedExamQuestion(questionType: 'judge', stem: '判断', answer: 'true'),
        ],
      );
      await app.launch();
      await app.text('开始刷题');
      await app.tap(option('A'));
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.text('答案与解析'), findsOneWidget);

      await app.tap(find.byTooltip('刷题设置'));
      await app.text('答对自动下一题');
      await tester.tapAt(const Offset(10, 120));
      await tester.pumpAndSettle();
      await app.text('下一题');
      await app.tap(option('A'));
      await app.tap(option('C'));
      await app.text('确认提交');
      await tester.pump(const Duration(milliseconds: 520));
      expect(find.text('2 / 3'), findsOneWidget);
      expect(find.text('答案与解析'), findsOneWidget);

      await app.text('下一题');
      await app.tap(option('true'));
      expect(find.text('3 / 3'), findsOneWidget);
      expect(find.text('答案与解析'), findsNothing);
      await app.text('查看解析');
      expect(find.text('答案与解析'), findsOneWidget);
    },
  );

  brushWidgetTest(
    '标熟 removes a middle question from practice and retains it for exams',
    (app, tester) async {
      final deck = await app.repo.createDeckWithQuestions(
        title: '标熟验证题库',
        questions: const [
          ParsedExamQuestion(stem: '保留的单选', options: ['甲', '乙'], answer: 'A'),
          ParsedExamQuestion(stem: '标熟的单选', options: ['甲', '乙'], answer: 'A'),
          ParsedExamQuestion(
            questionType: 'judge',
            stem: '判断题一',
            answer: 'true',
          ),
          ParsedExamQuestion(
            questionType: 'judge',
            stem: '判断题二',
            answer: 'false',
          ),
        ],
      );
      final questions = await app.repo.listDeckQuestions(deck.id);
      await app.launch();
      expect(find.text('待刷 4 题'), findsOneWidget);
      await app.text('开始刷题');
      await app.text('下一题');
      expect(find.text('2 / 4'), findsOneWidget);

      await tester.tap(find.text('标熟'));
      await tester.pump();
      expect(find.text('2 / 3'), findsOneWidget);
      expect(pageCount(tester), 3);
      expect(find.text('判断题一'), findsOneWidget);
      expect(find.text('已标熟，后续刷题不再出现（模拟考仍保留）'), findsOneWidget);
      await tester.pumpAndSettle();

      await app.tap(find.byType(BackButton));
      expect(find.text('待刷 3 题'), findsOneWidget);
      expect(find.text('已标熟 1 题'), findsOneWidget);
      await app.text('顺序刷题');
      expect(pageCount(tester), 3);
      await app.text('下一题');
      expect(find.text('判断题一'), findsOneWidget);
      await app.tap(find.byType(BackButton));

      await app.text('单选题 1');
      expect(pageCount(tester), 1);
      expect(find.text('保留的单选'), findsOneWidget);
      await app.tap(find.byType(BackButton));

      await app.text('模拟考试');
      expect(find.text('全部 4 题'), findsOneWidget);
      await app.text('开始考试');
      expect(pageCount(tester), 4);
      expect(find.text('标熟'), findsNothing);
      await app.tap(find.byType(BackButton));
      await app.text('退出考试');

      await app.tap(app.tab('题库'));
      await app.text('标熟验证题库');
      expect(find.text('已标熟'), findsOneWidget);
      await app.text('取消标熟');
      expect(find.text('已标熟'), findsNothing);
      expect(
        (await app.repo.listDeckQuestions(
          deck.id,
          excludeMastered: true,
        )).map((q) => q.id),
        questions.map((q) => q.id),
      );
    },
  );

  brushWidgetTest(
    'marking the last page clamps the position and mastering all keeps mock exam enabled',
    (app, tester) async {
      await app.repo.createDeckWithQuestions(
        title: '两题',
        questions: _writtenQuestions,
      );
      await app.launch();
      await app.text('开始刷题');
      await app.text('下一题');
      await app.text('标熟');
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.text('水的化学式是____'), findsOneWidget);
      await app.text('标熟');
      expect(find.text('本组题目已全部标熟！'), findsOneWidget);
      await app.text('返回');
      expect(find.text('全部 2 题已标熟！'), findsOneWidget);
      expect(
        tester
            .widget<InkWell>(
              find
                  .ancestor(
                    of: find.text('顺序刷题'),
                    matching: find.byType(InkWell),
                  )
                  .first,
            )
            .onTap,
        isNull,
      );
      await app.text('模拟考试');
      expect(find.text('全部 2 题'), findsOneWidget);
    },
  );

  brushWidgetTest(
    'sets a future exam date, displays a countdown, and clears it from Home',
    (app, tester) async {
      await app.launch();
      final deck = (await app.repo.listDecksWithStats()).single.deck;
      await app.text('设考试日');
      final dialog = find.byType(DatePickerDialog);
      expect(dialog, findsOneWidget);
      final localizations = MaterialLocalizations.of(tester.element(dialog));
      await app.tap(find.byTooltip(localizations.inputDateModeButtonLabel));
      final today = DateTime.now();
      final future = DateTime(today.year, today.month, today.day + 3);
      await tester.enterText(
        find.byType(TextFormField),
        localizations.formatCompactDate(future),
      );
      await app.text(localizations.okButtonLabel);
      expect(find.text('距考试 3 天'), findsOneWidget);
      expect(
        (await app.repo.getDeck(deck.id))!.examDate?.toUtc(),
        DateTime.utc(future.year, future.month, future.day),
      );
      await app.tap(app.tab('题库'));
      await app.tap(find.byTooltip('题库操作'));
      await app.text('设置考试日期');
      expect(find.text('更改日期'), findsOneWidget);
      await tester.tapAt(const Offset(10, 120));
      await tester.pumpAndSettle();
      await app.tap(app.tab('刷题'));
      await app.text('距考试 3 天');
      await app.text('清除日期');
      expect(find.text('设考试日'), findsOneWidget);
      expect((await app.repo.getDeck(deck.id))!.examDate, isNull);
      await app.repo.setDeckExamDate(deck.id, today);
      await tester.pumpAndSettle();
      expect(find.text('今天考试'), findsOneWidget);
      await app.repo.setDeckExamDate(
        deck.id,
        DateTime(today.year, today.month, today.day - 2),
      );
      await tester.pumpAndSettle();
      expect(find.text('已过 2 天'), findsOneWidget);
    },
  );

  brushWidgetTest(
    'switches all four designer themes in Me and in the practice tune sheet',
    (app, tester) async {
      await app.launch();
      await app.tap(app.tab('我的'));
      const skins = [
        ('温润纸感', ReadingSkin.paper, Color(0xfff5efe4)),
        ('静谧暗夜', ReadingSkin.midnight, Color(0xff0e1117)),
        ('森系薄荷', ReadingSkin.mint, Color(0xfff1f7f5)),
        ('清透苹果白', ReadingSkin.apple, Color(0xfff4f6fa)),
      ];
      for (final (label, skin, canvas) in skins) {
        await tester.ensureVisible(find.text(label));
        await app.text(label);
        final theme = Theme.of(tester.element(find.byType(NavigationBar)));
        expect(theme.scaffoldBackgroundColor, canvas);
        expect(
          theme.brightness,
          skin == ReadingSkin.midnight ? Brightness.dark : Brightness.light,
        );
        expect((await app.prefs.load()).readingSkin, skin);
      }
      await app.tap(app.tab('刷题'));
      await app.text('开始刷题');
      await app.tap(find.byTooltip('刷题设置'));
      await app.text('森系薄荷');
      final actual = Theme.of(tester.element(find.byType(PageView)));
      expect(actual.scaffoldBackgroundColor, const Color(0xfff1f7f5));
      expect(actual.extension<BrushColors>()!.heroAction, Colors.white);
    },
  );

  brushWidgetTest(
    'global search surfaces Markdown answers across decks and clears back to the list',
    (app, tester) async {
      await app.repo.createDeckWithQuestions(
        title: '化学题库',
        questions: const [
          ParsedExamQuestion(
            questionType: 'short_answer',
            stem: '解释化学反应',
            answer: '催化剂',
            analysis: 'Common 检索标记来自解析。',
          ),
        ],
      );
      await app.repo.createDeckWithQuestions(
        title: '数学题库',
        questions: const [
          ParsedExamQuestion(
            questionType: 'short_answer',
            stem: r'Common 函数 $x^2$',
            answer: '二次函数',
            analysis: '指数为二。',
          ),
        ],
      );
      await app.launch();
      await app.tap(app.tab('题库'));
      final field = find.byType(TextField);
      await tester.enterText(field, '查无此结果');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(field, 'cOmMoN');
      await tester.pumpAndSettle();
      expect(find.text('化学题库'), findsOneWidget);
      expect(find.text('数学题库'), findsOneWidget);
      final markdown = tester
          .widgetList<SafeMathMarkdown>(find.byType(SafeMathMarkdown))
          .map((widget) => widget.data);
      expect(
        markdown,
        containsAll([
          '解释化学反应',
          r'Common 函数 $x^2$',
          '**正确答案：** 催化剂',
          '**正确答案：** 二次函数',
          '指数为二。',
        ]),
      );
      await app.text('数学题库');
      expect(find.textContaining('Common 函数'), findsOneWidget);
      await app.tap(find.byType(BackButton));
      await app.tap(find.byTooltip('清除搜索'));
      expect(find.text('化学题库'), findsOneWidget);
      expect(find.byType(SafeMathMarkdown), findsNothing);
    },
  );

  brushWidgetTest(
    'wrong book and exam diagnosis link to BYOK settings with no API key',
    (app, tester) async {
      final deck = await app.repo.createDeckWithQuestions(
        title: '诊断题库',
        questions: const [
          ParsedExamQuestion(stem: '选甲', options: ['甲', '乙'], answer: 'A'),
        ],
      );
      final question = (await app.repo.listDeckQuestions(deck.id)).single;
      await app.repo.recordAnswer(
        questionId: question.id,
        userAnswer: 'B',
        isCorrect: false,
      );
      await app.launch();

      await app.text('错题本');
      await app.text('AI 考情复盘');
      expect(find.text('去填写 API Key'), findsOneWidget);
      await app.text('去填写 API Key');
      expect(find.byType(SettingsPage), findsOneWidget);
      await app.tap(find.byType(BackButton));
      await app.tap(find.byType(BackButton));

      await app.text('模拟考试');
      await app.text('开始考试');
      await app.tap(option('B'));
      await app.text('交卷');
      expect(find.text('答对 0 / 1 题'), findsOneWidget);
      await app.text('AI 考情复盘');
      expect(find.text('去填写 API Key'), findsOneWidget);
      await app.text('去填写 API Key');
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(app.settings.clientRequests, 0);
    },
  );
}
