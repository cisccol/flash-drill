import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/app/app_providers.dart';
import 'package:smart_mistake_book/core/database/app_database.dart';
import 'package:smart_mistake_book/core/database/category_repository.dart';
import 'package:smart_mistake_book/core/database/knowledge_repository.dart';
import 'package:smart_mistake_book/core/database/mistake_repository.dart';
import 'package:smart_mistake_book/core/database/question_bank_repository.dart';
import 'package:smart_mistake_book/core/network/gateway_client.dart';
import 'package:smart_mistake_book/core/network/gateway_settings.dart';
import 'package:smart_mistake_book/core/storage/sample_data_seeder.dart';
import 'package:smart_mistake_book/features/analytics/analytics_page.dart';
import 'package:smart_mistake_book/main.dart';

class _MemorySettings implements GatewaySettingsStore {
  GatewaySettings value = const GatewaySettings();
  @override
  Future<GatewaySettings> load({String? directProviderId}) async => value;
  @override
  Future<void> save(GatewaySettings settings) async => value = settings;
  @override
  Future<GatewayClient?> client({GatewaySettings? settings}) async => null;
}

void main() {
  testWidgets(
    'end-to-end UI flow: seed demo data, browse mistakes & courses, flip flashcard, and view analytics',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      try {
        await SampleDataSeeder(
          db: db,
          mistakes: DriftMistakeRepository(db),
          knowledge: DriftKnowledgeRepository(db),
          bank: DriftQuestionBankRepository(db),
        ).seedDemoData();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              gatewaySettingsProvider.overrideWithValue(_MemorySettings()),
            ],
            child: const SmartMistakeBookApp(),
          ),
        );
        await tester.pumpAndSettle();

        // Home displays due count and university final-exam courses.
        expect(find.text('今日建议复习'), findsOneWidget);
        expect(find.text('高等数学（上）期末冲刺重点'), findsOneWidget);

        final nav = find.byType(NavigationBar);
        Finder tab(String label) =>
            find.descendant(of: nav, matching: find.text(label));

        // Mistakes tab displays seeded mistakes and course knowledge tab.
        await tester.tap(tab('错题本'));
        await tester.pumpAndSettle();
        expect(find.text('导出试卷'), findsNothing);
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('导出试卷'));
        await tester.pumpAndSettle();
        expect(find.text('生成试卷'), findsOneWidget);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('课程知识清单'));
        await tester.pumpAndSettle();
        expect(find.text('高等数学（上）期末冲刺重点'), findsOneWidget);
        expect(find.text('数据结构期末核心概念与算法'), findsOneWidget);

        // Flashcards tab flow: flip card and self-rate.
        await tester.tap(tab('刷题'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('知识点背诵卡'));
        await tester.pumpAndSettle();
        expect(find.text('翻面查看核心要点'), findsOneWidget);
        await tester.tap(find.text('翻面查看核心要点'));
        await tester.pumpAndSettle();
        expect(find.text('完全掌握'), findsOneWidget);
        await tester.tap(find.text('完全掌握'));
        await tester.pumpAndSettle();

        // Return to root and check Analytics tab.
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(tab('学情'));
        await tester.pumpAndSettle();
        expect(find.text('个性化复习建议'), findsOneWidget);
        expect(find.text('薄弱知识点排行'), findsOneWidget);
        final analyticsScroll = find.descendant(
          of: find.byType(AnalyticsPage),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('学习成就（无强制打卡）'),
          300,
          scrollable: analyticsScroll.first,
        );
        expect(find.text('学习成就（无强制打卡）'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 50));
        await db.close();
      }
    },
  );

  testWidgets('manages custom categories, reorders them, and moves content', (
    tester,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    final categories = DriftCategoryRepository(db);
    final mistakes = DriftMistakeRepository(db);
    await categories.createCategory('数学');
    await categories.createCategory('期末');
    final mistake = await mistakes.create(
      MistakesCompanion.insert(
        stage: 'university',
        subject: '数学',
        questionType: 'short_answer',
        difficulty: 2,
        stem: 'Unique practice stem',
      ),
    );
    await _pumpApp(tester, db);

    await _tap(tester, find.text('错题本'));
    await _tap(tester, find.text('调整分类'));
    expect(find.text('1 道错题'), findsOneWidget);
    await _tap(tester, find.text('新建分类'));
    await tester.enterText(find.byType(TextField).last, ' 数学 ');
    await _tap(tester, find.text('保存'));
    expect(find.text('分类「数学」已存在。'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '随手记');
    await _tap(tester, find.text('保存'));
    expect(find.text('随手记'), findsOneWidget);

    await _tap(tester, find.byTooltip('操作 随手记'));
    await _tap(tester, find.text('重命名'));
    await tester.enterText(find.byType(TextField).last, '复习夹');
    await _tap(tester, find.text('保存'));
    await _tap(tester, find.byTooltip('操作 复习夹'));
    await _tap(tester, find.text('上移'));
    expect(
      tester.getTopLeft(find.text('复习夹')).dy,
      lessThan(tester.getTopLeft(find.text('期末')).dy),
    );
    final handle = find.descendant(
      of: find.ancestor(of: find.text('复习夹'), matching: find.byType(ListTile)),
      matching: find.byTooltip('拖动排序'),
    );
    final drag = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 650));
    await drag.moveBy(const Offset(0, -20));
    await tester.pump();
    await drag.moveBy(const Offset(0, -45));
    await tester.pumpAndSettle();
    await drag.up();
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('复习夹')).dy,
      lessThan(tester.getTopLeft(find.text('数学')).dy),
    );

    await _tap(tester, find.byTooltip('操作 数学'));
    await _tap(tester, find.text('删除'));
    expect(find.textContaining('1 道错题和 0 门课程'), findsOneWidget);
    await _tap(tester, find.byType(DropdownButtonFormField<String>));
    await _tap(tester, find.text('期末').last);
    await _tap(tester, find.text('删除'));
    expect(find.text('数学'), findsNothing);
    expect((await mistakes.get(mistake.id))!.subject, '期末');
    expect(find.text('1 道错题'), findsOneWidget);

    await _tap(tester, find.byType(BackButton));
    await _tap(tester, find.widgetWithText(ChoiceChip, '复习夹'));
    expect(find.text('Unique practice stem'), findsNothing);
    await _tap(tester, find.widgetWithText(ChoiceChip, '期末'));
    expect(find.text('Unique practice stem'), findsOneWidget);
    await _tap(tester, find.byTooltip('错题操作'));
    await _tap(tester, find.text('移动分类'));
    await _tap(tester, find.text('复习夹').last);
    expect(find.text('Unique practice stem'), findsNothing);

    await _tap(tester, find.widgetWithText(ChoiceChip, '复习夹'));
    await _tap(tester, find.text('Unique practice stem'));
    expect(find.text('复习夹 · 待巩固 0%'), findsOneWidget);
    await _tap(tester, find.text('移动分类'));
    await _tap(tester, find.text('＋ 新建分类'));
    await tester.enterText(find.byType(TextField).last, '本周错题');
    await _tap(tester, find.text('保存'));
    expect(find.text('本周错题 · 待巩固 0%'), findsOneWidget);
    expect((await mistakes.get(mistake.id))!.subject, '本周错题');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'quick capture creates and selects a category and hides advanced fields',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      await DriftCategoryRepository(db).createCategory('math');
      await _pumpApp(tester, db, phone: true);

      await _tap(tester, find.text('拍题 / 录错题'));
      expect(find.text('所属分类'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'math'), findsOneWidget);
      expect(find.text('学段（可选）'), findsNothing);
      expect(find.text('选项 A'), findsNothing);
      expect(find.text('更多选项（题型、难度、标签、错因）'), findsOneWidget);

      await _tap(tester, find.text('新建分类'));
      await tester.enterText(find.byType(TextField).last, '每周复盘');
      await _tap(tester, find.text('保存').last);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '每周复盘'))
            .selected,
        isTrue,
      );
      await tester.enterText(find.widgetWithText(TextField, '题干'), '化简根式');
      await _tap(tester, find.text('预览公式'));
      expect(find.text('化简根式'), findsOneWidget);
      await _tap(tester, find.text('编辑'));

      final more = find.text('更多选项（题型、难度、标签、错因）');
      final scroll = find.byType(Scrollable).first;
      await _scrollTo(tester, more, scroll, 160);
      await _tap(tester, more);
      await _scrollTo(tester, find.text('计算 / 解答'), scroll, 150);
      await _tap(tester, find.text('计算 / 解答'));
      await _tap(tester, find.text('单选题').last);
      await tester.scrollUntilVisible(
        find.text('选项 A'),
        -210,
        scrollable: scroll,
      );
      await tester.enterText(find.widgetWithText(TextField, '选项 A'), '1');
      await tester.enterText(find.widgetWithText(TextField, '选项 B'), '2');
      await _tap(tester, find.text('保存'));

      final saved = (await DriftMistakeRepository(db).search()).single;
      expect(saved.subject, '每周复盘');
      expect(saved.questionType, 'single_choice');
      expect(saved.optionsJson, '["1","2"]');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'outline import can select an existing category and register a new one',
    (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      final categories = DriftCategoryRepository(db);
      await categories.createCategory('错题复盘');
      await _pumpApp(tester, db);

      await _tap(tester, find.text('导入期末重点'));
      await _tap(tester, find.text('填入高校样例'));
      await _tap(tester, find.byTooltip('选用已有分类'));
      await _tap(tester, find.text('错题复盘'));
      expect(find.widgetWithText(TextField, '错题复盘'), findsOneWidget);
      expect(
        find.widgetWithText(DropdownButtonFormField<String>, '学段'),
        findsNothing,
      );
      await tester.enterText(find.widgetWithText(TextField, '课程或分类'), '线代期末');
      final scroll = find.byType(Scrollable).first;
      await _scrollTo(tester, find.text('离线直接解析'), scroll, 200);
      await _tap(tester, find.text('离线直接解析'));
      await _scrollTo(tester, find.text('确认入库'), scroll, 180);
      await _tap(tester, find.text('确认入库'));
      expect((await categories.listCategories()).map((row) => row.name), [
        '错题复盘',
        '线代期末',
      ]);
      final course = (await DriftKnowledgeRepository(db).coverage()).single;
      expect(course.material.subject, '线代期末');
      expect(course.total, greaterThan(0));
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _pumpApp(
  WidgetTester tester,
  AppDatabase db, {
  bool phone = false,
}) async {
  if (phone) {
    tester.view.physicalSize = const Size(390, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        gatewaySettingsProvider.overrideWithValue(_MemorySettings()),
      ],
      child: const SmartMistakeBookApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(
  WidgetTester tester,
  Finder target,
  Finder scroll,
  double delta,
) async {
  final position = tester.state<ScrollableState>(scroll).position;
  for (var i = 0; i < 12 && target.hitTestable().evaluate().isEmpty; i++) {
    position.jumpTo(
      (position.pixels + delta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
    await tester.pumpAndSettle();
  }
  expect(target.hitTestable(), findsOneWidget);
}
