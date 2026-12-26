import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_mistake_book/core/network/gateway_settings.dart';

import 'support/brush_app.dart';

void main() {
  brushWidgetTest(
    'switches the three tabs and saves existing gateway settings',
    (app, tester) async {
      app.settings.value = const GatewaySettings(
        mode: AiConnectionMode.gateway,
        url: 'https://gateway.example',
      );
      await app.launch();
      final destinations = tester.widgetList<NavigationDestination>(
        find.byType(NavigationDestination),
      );
      expect(destinations.map((tab) => tab.label), ['刷题', '题库', '我的']);

      await app.tap(app.tab('题库'));
      expect(find.text('导入题库'), findsOneWidget);
      await app.tap(app.tab('我的'));
      expect(find.text('累计刷题'), findsOneWidget);
      await app.text('AI 模型接入（导入 API Key）');
      expect(find.text('网关地址'), findsOneWidget);
      expect(find.text('https://gateway.example'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, '网关地址'),
        'https://new-gateway.example',
      );
      await tester.enterText(
        find.widgetWithText(TextField, '访问口令'),
        'access-code',
      );
      await tester.ensureVisible(find.text('保存设置'));
      await app.text('保存设置');
      expect(app.settings.value.url, 'https://new-gateway.example');
      expect(app.settings.value.token, 'access-code');

      await app.tap(find.byType(BackButton));
      expect(find.text('刷题偏好'), findsOneWidget);
      await app.tap(app.tab('刷题'));
      expect(find.text('开始刷题'), findsOneWidget);
      expect((await app.repo.listDecksWithStats()).single.totalCount, 16);
    },
  );
}
