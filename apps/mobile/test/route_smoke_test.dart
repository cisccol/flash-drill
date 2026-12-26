import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/app/app_providers.dart';
import 'package:smart_mistake_book/core/database/app_database.dart';
import 'package:smart_mistake_book/core/database/knowledge_repository.dart';
import 'package:smart_mistake_book/core/database/mistake_repository.dart';
import 'package:smart_mistake_book/core/database/question_bank_repository.dart';
import 'package:smart_mistake_book/core/network/gateway_client.dart';
import 'package:smart_mistake_book/core/network/gateway_settings.dart';
import 'package:smart_mistake_book/core/storage/sample_data_seeder.dart';
import 'package:smart_mistake_book/main.dart';

class _MemSettings implements GatewaySettingsStore {
  @override
  Future<GatewaySettings> load({String? directProviderId}) async =>
      const GatewaySettings();
  @override
  Future<void> save(GatewaySettings settings) async {}
  @override
  Future<GatewayClient?> client({GatewaySettings? settings}) async => null;
}

void main() {
  testWidgets(
    'cross-tab practice pushes from Home, MistakeDetail, CourseDetail, and PracticeTab all succeed without duplicate page key crashes',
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
              gatewaySettingsProvider.overrideWithValue(_MemSettings()),
            ],
            child: const SmartMistakeBookApp(),
          ),
        );
        await tester.pumpAndSettle();

        // 1. From Home -> 开始错题复习 & 背诵重点卡片
        await tester.tap(find.text('开始错题复习'));
        await tester.pumpAndSettle();
        expect(find.text('今日建议复习'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        await tester.tap(find.text('背诵重点卡片'));
        await tester.pumpAndSettle();
        expect(find.text('知识点背诵卡'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        final nav = find.byType(NavigationBar);
        Finder tab(String label) =>
            find.descendant(of: nav, matching: find.text(label));

        // 2. From Practice tab -> 按错题练同类 -> open drill
        await tester.tap(tab('刷题'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('按错题练同类'));
        await tester.pumpAndSettle();
        expect(find.text('选择基准错题'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // 3. From Mistakes tab -> MistakeDetail -> 练同类变式题 (previously crashed!)
        await tester.tap(tab('错题本'));
        await tester.pumpAndSettle();
        final mistakeCard = find
            .descendant(of: find.byType(Card), matching: find.byType(InkWell))
            .first;
        await tester.tap(mistakeCard);
        await tester.pumpAndSettle();
        expect(find.text('错题详情'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('练同类变式题'),
          250,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.tap(find.text('练同类变式题'));
        await tester.pumpAndSettle();
        expect(find.text('选择基准错题'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // 4. From Courses view -> AI 期末自测
        await tester.tap(find.text('课程知识清单'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('期末自测').first);
        await tester.pumpAndSettle();
        expect(find.text('1. 选择备考课程与重点'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // 5. From Courses view -> CourseDetail -> back -> Import outline offline
        await tester.tap(find.text('高等数学（上）期末冲刺重点'));
        await tester.pumpAndSettle();
        expect(find.text('洛必达法则'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // 6. From Home -> 「全部」 next to courses lands directly on 课程知识清单
        await tester.tap(tab('首页'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('全部'));
        await tester.pumpAndSettle();
        expect(find.text('高等数学（上）期末冲刺重点'), findsOneWidget);

        // 7. Capture / Edit mistake dropdown reflects loaded stage & questionType
        await tester.tap(find.text('错题列表'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ChoiceChip, '高等数学上'));
        await tester.pumpAndSettle();
        await tester.tap(
          find
              .descendant(of: find.byType(Card), matching: find.byType(InkWell))
              .first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('编辑'));
        await tester.pumpAndSettle();
        expect(find.text('编辑错题'), findsOneWidget);
        expect(
          tester
              .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '高等数学上'))
              .selected,
          isTrue,
        );
        expect(find.text('学段（可选）'), findsNothing);
        final captureScroll = find.byType(Scrollable).first;
        final more = find.text('更多选项（题型、难度、标签、错因）');
        await tester.scrollUntilVisible(
          more.hitTestable(),
          180,
          scrollable: captureScroll,
        );
        await tester.pumpAndSettle();
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('学段（可选）:university')), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // 8. Question bank route opens cleanly
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('题库管理'));
        await tester.pumpAndSettle();
        expect(find.text('题库与 AI 缓存管理'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 50));
        await db.close();
      }
    },
  );
}
