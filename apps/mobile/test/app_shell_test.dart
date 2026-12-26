import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/app/app_providers.dart';
import 'package:smart_mistake_book/core/database/app_database.dart';
import 'package:smart_mistake_book/core/network/gateway_client.dart';
import 'package:smart_mistake_book/core/network/gateway_settings.dart';
import 'package:smart_mistake_book/features/analytics/analytics_page.dart';
import 'package:smart_mistake_book/main.dart';

class _Settings implements GatewaySettingsStore {
  GatewaySettings value = const GatewaySettings(
    mode: AiConnectionMode.gateway,
    url: 'https://gateway.example',
  );

  @override
  Future<GatewaySettings> load({String? directProviderId}) async => value;

  @override
  Future<void> save(GatewaySettings settings) async => value = settings;

  @override
  Future<GatewayClient?> client({GatewaySettings? settings}) async => null;
}

void main() {
  testWidgets(
    'renders and switches four destinations, retains the segment, and opens settings',
    (tester) async {
      final settings = _Settings();
      final db = AppDatabase(NativeDatabase.memory());
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseProvider.overrideWithValue(db),
              gatewaySettingsProvider.overrideWithValue(settings),
            ],
            child: const SmartMistakeBookApp(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(NavigationDestination), findsNWidgets(4));
        expect(find.text('错题小助手'), findsOneWidget);
        final navigation = find.byType(NavigationBar);
        Finder tab(String label) =>
            find.descendant(of: navigation, matching: find.text(label));

        await tester.tap(tab('错题本'));
        await tester.pumpAndSettle();
        expect(find.text('错题列表'), findsOneWidget);
        expect(find.text('搜索错题、解析或笔记…'), findsOneWidget);
        expect(find.text('全部学段'), findsNothing);
        expect(find.text('导出试卷'), findsNothing);
        await tester.tap(find.byTooltip('更多'));
        await tester.pumpAndSettle();
        for (final item in ['管理分类', '导出试卷', '题库管理', '合并重复标签']) {
          expect(find.text(item), findsOneWidget);
        }
        await tester.tap(find.text('管理分类'));
        await tester.pumpAndSettle();
        expect(find.byType(ReorderableListView), findsOneWidget);
        expect(find.text('还没有分类。'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('课程知识清单'));
        await tester.pumpAndSettle();
        expect(find.text('导入复习大纲，生成背诵卡与期末自测。'), findsOneWidget);

        await tester.tap(tab('刷题'));
        await tester.pumpAndSettle();
        for (final mode in ['今日建议复习', '按错题练同类', '期末知识点自测', '知识点背诵卡']) {
          expect(find.text(mode), findsOneWidget);
        }
        await tester.tap(tab('学情'));
        await tester.pumpAndSettle();
        final analyticsScroll = find.descendant(
          of: find.byType(AnalyticsPage),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.text('期末重点覆盖率'),
          250,
          scrollable: analyticsScroll.first,
        );
        expect(find.text('期末重点覆盖率'), findsOneWidget);

        await tester.tap(tab('错题本'));
        await tester.pumpAndSettle();
        expect(find.text('导入复习大纲，生成背诵卡与期末自测。'), findsOneWidget);
        await tester.tap(tab('首页'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('设置'));
        await tester.pumpAndSettle();
        expect(find.text('网关地址'), findsOneWidget);
        expect(find.text('https://gateway.example'), findsOneWidget);
        final fields = find.byType(TextField);
        await tester.enterText(fields.first, 'https://new-gateway.example');
        await tester.enterText(fields.last, 'access-code');
        await tester.tap(find.text('保存设置'));
        await tester.pumpAndSettle();
        expect(settings.value.url, 'https://new-gateway.example');
        expect(settings.value.token, 'access-code');
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(milliseconds: 50));
        await db.close();
      }
    },
  );
}
