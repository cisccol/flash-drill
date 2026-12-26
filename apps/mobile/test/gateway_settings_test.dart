import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_mistake_book/app/app_providers.dart';
import 'package:smart_mistake_book/core/database/app_database.dart';
import 'package:smart_mistake_book/core/network/direct_openai_gateway.dart';
import 'package:smart_mistake_book/core/network/gateway_client.dart';
import 'package:smart_mistake_book/core/network/gateway_dtos.dart';
import 'package:smart_mistake_book/core/network/gateway_settings.dart';
import 'package:smart_mistake_book/core/network/local_demo_gateway.dart';
import 'package:smart_mistake_book/core/storage/backup_service.dart';
import 'package:smart_mistake_book/core/storage/media_store.dart';
import 'package:smart_mistake_book/features/settings/settings_page.dart';
import 'package:uuid/uuid.dart';

class _Preferences extends Fake implements SharedPreferencesAsync {
  final values = <String, String>{};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }
}

class _NoMedia extends Fake implements MediaStore {
  @override
  Future<Map<String, Uint8List>> readAllReferenced(
    Iterable<String> paths,
  ) async => {};
}

class _TestGateway extends GatewayClient {
  _TestGateway(this.result)
    : super(
        baseUri: Uri.parse('https://example.test'),
        appToken: '',
        deviceId: '',
      );

  final Future<HealthResponse> result;

  @override
  Future<HealthResponse> health() => result;
}

class _SettingsWithTestConnection extends PluginGatewaySettingsStore {
  _SettingsWithTestConnection({required super.preferences});

  final health = Completer<HealthResponse>();
  GatewaySettings? testedDraft;

  @override
  Future<GatewayClient?> client({GatewaySettings? settings}) async {
    testedDraft = settings;
    return _TestGateway(health.future);
  }
}

GatewaySettings _aliyun(String key) => GatewaySettings(
  mode: AiConnectionMode.directApi,
  directApiKey: key,
  directBaseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
  directTextModel: 'qwen-plus',
  directVisionModel: 'qwen3-vl-plus',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secure = FlutterSecureStorage();
  late _Preferences prefs;
  late PluginGatewaySettingsStore store;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    prefs = _Preferences();
    store = PluginGatewaySettingsStore(
      preferences: prefs,
      secureStorage: secure,
    );
  });

  test(
    'all modes store trimmed explanation prompts outside secure storage',
    () async {
      expect((await store.load()).customExplainPrompt, isEmpty);
      for (final mode in AiConnectionMode.values) {
        await store.save(
          GatewaySettings(mode: mode, customExplainPrompt: '  ${mode.name}  '),
        );
        expect((await store.load()).customExplainPrompt, mode.name);
        expect(prefs.values['ai_explain_prompt'], mode.name);
        expect(await secure.read(key: 'ai_explain_prompt'), isNull);
      }
    },
  );

  testWidgets(
    '390 × 844 saves and resets prompts without activating draft credentials',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final key = const Uuid().v4();
      await store.save(_aliyun(key));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [gatewaySettingsProvider.overrideWithValue(store)],
          child: const MaterialApp(home: SettingsPage()),
        ),
      );
      await tester.pumpAndSettle();
      final field = find.widgetWithText(TextField, '自定义解析提示词（可选）');
      Future<void> tap(String text) async {
        final target = find.text(text);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tester.enterText(field, '  用两句话  ');
      await tap('保存并启用');
      expect((await store.load()).customExplainPrompt, '用两句话');
      await tap('离线演示');
      await tester.enterText(field, '只说关键步骤');
      await tap('仅保存提示词');
      expect((await store.load()).customExplainPrompt, '只说关键步骤');
      await tap('恢复默认');
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      await tap('仅保存提示词');
      final saved = await store.load();
      expect(saved.customExplainPrompt, isEmpty);
      expect(saved.mode, AiConnectionMode.directApi);
      expect(saved.directApiKey, key);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'all three modes persist and credentials are isolated from preferences',
    () async {
      final directKey = const Uuid().v4();
      final gatewayToken = const Uuid().v4();
      final initial = await store.load();
      expect(initial.mode, AiConnectionMode.demo);
      expect(initial.hasExplicitMode, isFalse);
      expect(initial.directTextModel, 'qwen-plus');

      await store.save(
        GatewaySettings(
          mode: AiConnectionMode.gateway,
          url: 'https://gateway.example',
          token: gatewayToken,
        ),
      );
      final gateway = await store.load();
      expect(gateway.mode, AiConnectionMode.gateway);
      expect(gateway.token, gatewayToken);
      final gatewayClient = (await store.client())!;
      expect(gatewayClient.appToken, gatewayToken);
      expect(gatewayClient.baseUri.host, 'gateway.example');
      expect((await store.client())!.deviceId, gatewayClient.deviceId);

      await store.save(_aliyun(directKey));
      final direct = await store.load();
      expect(direct.mode, AiConnectionMode.directApi);
      expect(direct.directApiKey, directKey);
      expect(await store.client(), isA<DirectOpenAiGatewayClient>());
      expect(direct.url, gateway.url);

      await store.save(const GatewaySettings(mode: AiConnectionMode.demo));
      final demo = await store.load();
      expect(demo.mode, AiConnectionMode.demo);
      expect(demo.hasExplicitMode, isTrue);
      expect(demo.directApiKey, directKey);
      expect(demo.token, gatewayToken);
      expect(await store.client(), isNull);
      expect(prefs.values['ai_connection_mode'], 'demo');
      expect(
        prefs.values.keys,
        isNot(contains('direct_api_key_aliyun_bailian')),
      );
      expect(prefs.values.keys, isNot(contains('gateway_app_token')));
      expect(prefs.values.values, isNot(contains(directKey)));
      expect(prefs.values.values, isNot(contains(gatewayToken)));
      expect(await secure.readAll(), {
        'direct_api_key_aliyun_bailian': directKey,
        'gateway_app_token': gatewayToken,
      });
    },
  );

  test('per-provider keys and overrides survive provider switching', () async {
    final aliyunKey = const Uuid().v4();
    final deepSeekKey = const Uuid().v4();
    await store.save(_aliyun(aliyunKey));
    await store.save(
      GatewaySettings(
        mode: AiConnectionMode.directApi,
        providerId: 'deepseek',
        directApiKey: deepSeekKey,
        directBaseUrl: 'https://api.deepseek.com/v1',
        directTextModel: 'deepseek-v4-pro',
        directVisionModel: '',
      ),
    );
    expect((await store.load()).providerId, 'deepseek');
    final aliyun = await store.load(directProviderId: 'aliyun_bailian');
    expect(aliyun.directApiKey, aliyunKey);
    expect(aliyun.directVisionModel, 'qwen3-vl-plus');
    final deepSeek = await store.load(directProviderId: 'deepseek');
    expect(deepSeek.directApiKey, deepSeekKey);
    expect(deepSeek.directTextModel, 'deepseek-v4-pro');
    expect(deepSeek.directVisionModel, isEmpty);
    expect(await store.loadApiKeyForProvider('deepseek'), deepSeekKey);
    final custom = await store.load(directProviderId: 'custom');
    expect(custom.directApiKey, isEmpty);
    expect(custom.directBaseUrl, isEmpty);
    expect(custom.directTextModel, isEmpty);
    expect((await store.load()).providerId, 'deepseek');
  });

  test('legacy valid gateway URL migrates on load and explicit demo takes precedence', () async {
    final token = const Uuid().v4();
    prefs.values['gateway_url'] = ' https://gateway.example/prefix ';
    await secure.write(key: 'gateway_app_token', value: token);
    final legacy = await store.load();
    expect(legacy.mode, AiConnectionMode.gateway);
    expect(legacy.hasExplicitMode, isFalse);
    expect(legacy.token, token);
    expect((await store.client())!.baseUri.path, '/prefix');

    prefs.values['gateway_url'] = 'https://gateway.example/v1?query=1';
    expect((await store.load()).mode, AiConnectionMode.demo);

    prefs.values['gateway_url'] = 'https://gateway.example';
    await store.save(const GatewaySettings(mode: AiConnectionMode.demo));
    expect((await store.load()).mode, AiConnectionMode.demo);
    expect(prefs.values['gateway_url'], 'https://gateway.example');
  });

  test(
    'ZIP backup excludes configured credentials and connection settings',
    () async {
      final directKey = const Uuid().v4();
      final token = const Uuid().v4();
      await store.save(
        GatewaySettings(
          mode: AiConnectionMode.gateway,
          url: 'https://gateway.example',
          token: token,
        ),
      );
      await store.save(_aliyun(directKey));
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final (bytes, _) = await BackupService(db, _NoMedia()).exportZip();
      for (final file in ZipDecoder().decodeBytes(bytes).files) {
        final contents = utf8.decode(file.content as List<int>);
        for (final excluded in [
          directKey,
          token,
          'direct_api_key_',
          'gateway_app_token',
          'ai_connection_mode',
        ]) {
          expect(contents, isNot(contains(excluded)));
        }
      }
    },
  );

  testWidgets(
    'resolver uses the active mode immediately and surfaces missing direct settings',
    (tester) async {
      late WidgetRef widgetRef;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [gatewaySettingsProvider.overrideWithValue(store)],
          child: Consumer(
            builder: (_, ref, _) {
              widgetRef = ref;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(
        await resolveGatewayClient(widgetRef),
        isA<LocalDemoGatewayClient>(),
      );
      await store.save(const GatewaySettings(mode: AiConnectionMode.directApi));
      await expectLater(
        resolveGatewayClient(widgetRef),
        throwsA(
          isA<GatewayException>().having(
            (e) => e.code,
            'code',
            'missing_api_key',
          ),
        ),
      );
      await store.save(_aliyun(const Uuid().v4()));
      expect(
        await resolveGatewayClient(widgetRef),
        isA<DirectOpenAiGatewayClient>(),
      );
      await store.save(
        const GatewaySettings(
          mode: AiConnectionMode.gateway,
          url: 'https://gateway.example',
        ),
      );
      expect(
        (await resolveGatewayClient(widgetRef))?.baseUri.host,
        'gateway.example',
      );
      await store.save(const GatewaySettings(mode: AiConnectionMode.demo));
      expect(
        await resolveGatewayClient(widgetRef),
        isA<LocalDemoGatewayClient>(),
      );
    },
  );

  testWidgets(
    'Settings edits, tests, and saves direct presets on a narrow phone',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final key = const Uuid().v4();
      final widgetStore = _SettingsWithTestConnection(preferences: prefs);
      await widgetStore.save(_aliyun(key));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [gatewaySettingsProvider.overrideWithValue(widgetStore)],
          child: const MaterialApp(home: SettingsPage()),
        ),
      );
      await tester.pumpAndSettle();

      Finder field(String label) =>
          find.ancestor(of: find.text(label), matching: find.byType(TextField));
      Future<void> tapText(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final keyField = field('API Key');
      expect(
        find.byKey(const ValueKey('provider:aliyun_bailian')),
        findsOneWidget,
      );
      expect(find.text('当前接入：阿里云百炼（通义千问）'), findsOneWidget);
      expect(tester.widget<TextField>(keyField).obscureText, isTrue);
      expect(find.text('接口地址（Base URL）'), findsNothing);
      await tester.tap(find.byTooltip('显示 API Key'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(keyField).obscureText, isFalse);
      await tester.tap(find.byTooltip('清空 API Key'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(keyField).controller!.text, isEmpty);
      await tapText('保存并启用');
      expect(find.text('请先填写 API Key。'), findsOneWidget);

      final aliyunDropdown = find.byKey(
        const ValueKey('provider:aliyun_bailian'),
      );
      await tester.ensureVisible(aliyunDropdown);
      await tester.pumpAndSettle();
      await tester.tap(aliyunDropdown);
      await tester.pumpAndSettle();
      await tapText('自定义 OpenAI 兼容接口');
      expect(find.byKey(const ValueKey('provider:custom')), findsOneWidget);
      expect(find.text('接口地址（Base URL）'), findsOneWidget);
      expect(tester.widget<TextField>(keyField).obscureText, isTrue);

      final customKey = const Uuid().v4();
      const modelLabel = '文本模型（同类出题 / 期末自测）';
      await tester.enterText(keyField, customKey);
      await tester.enterText(
        field('接口地址（Base URL）'),
        'https://example.test/v1',
      );
      await tester.enterText(field(modelLabel), 'sample-model');
      await tapText('恢复默认模型');
      expect(
        tester.widget<TextField>(field(modelLabel)).controller!.text,
        isEmpty,
      );
      expect(tester.widget<TextField>(keyField).controller!.text, customKey);
      await tester.enterText(
        field('接口地址（Base URL）'),
        'https://example.test/v1',
      );
      await tester.enterText(field(modelLabel), 'sample-model');

      final testButton = find.text('测试 API Key 连接');
      await tester.ensureVisible(testButton);
      await tester.pumpAndSettle();
      await tester.tap(testButton);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(widgetStore.testedDraft!.directApiKey, customKey);
      expect((await widgetStore.load()).providerId, 'aliyun_bailian');
      widgetStore.health.complete(
        const HealthResponse(provider: '测试接口 (sample-model)'),
      );
      await tester.pumpAndSettle();
      expect(find.text('连接成功！测试接口 (sample-model)'), findsOneWidget);
      await tapText('保存并启用');
      expect((await widgetStore.load()).providerId, 'custom');
      expect(await widgetStore.loadApiKeyForProvider('custom'), customKey);
      expect(find.text('当前接入：自定义 OpenAI 兼容接口'), findsOneWidget);

      final dropdown = find.byKey(const ValueKey('provider:custom'));
      await tester.ensureVisible(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tapText('阿里云百炼（通义千问）');
      expect(tester.widget<TextField>(keyField).controller!.text, key);
      await tapText('离线演示');
      await tapText('启用离线演示');
      expect((await widgetStore.load()).mode, AiConnectionMode.demo);
      expect((await widgetStore.load()).directApiKey, customKey);
      expect(find.text('当前接入：离线演示'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
