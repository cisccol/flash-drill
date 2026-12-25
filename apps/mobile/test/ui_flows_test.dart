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
import 'package:smart_mistake_book/features/analytics/analytics_page.dart';
import 'package:smart_mistake_book/main.dart';

class _MemorySettings implements GatewaySettingsStore {
  GatewaySettings value = const GatewaySettings();
  @override
  Future<GatewaySettings> load() async => value;
  @override
  Future<void> save(GatewaySettings settings) async => value = settings;
  @override
  Future<GatewayClient?> client() async => null;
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
        expect(find.text('导出试卷'), findsOneWidget);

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
}
