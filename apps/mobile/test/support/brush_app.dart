import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_mistake_book/app/app_providers.dart';
import 'package:smart_mistake_book/app/app_router.dart';
import 'package:smart_mistake_book/core/database/app_database.dart';
import 'package:smart_mistake_book/core/database/deck_repository.dart';
import 'package:smart_mistake_book/core/network/gateway_client.dart';
import 'package:smart_mistake_book/core/network/gateway_settings.dart';
import 'package:smart_mistake_book/core/storage/file_export.dart';
import 'package:smart_mistake_book/core/storage/sample_deck_seeder.dart';
import 'package:smart_mistake_book/core/storage/study_prefs.dart';
import 'package:smart_mistake_book/main.dart';

class _Preferences extends Fake implements SharedPreferencesAsync {
  final _values = <String, Object>{};

  @override
  Future<bool?> getBool(String key) async => _values[key] as bool?;
  @override
  Future<void> setBool(String key, bool value) async => _values[key] = value;
  @override
  Future<String?> getString(String key) async => _values[key] as String?;
  @override
  Future<void> setString(String key, String value) async =>
      _values[key] = value;
}

class MemoryGatewaySettings implements GatewaySettingsStore {
  GatewaySettings value = const GatewaySettings();
  int clientRequests = 0;

  @override
  Future<GatewaySettings> load({String? directProviderId}) async => value;

  @override
  Future<void> save(GatewaySettings settings) async => value = settings;

  @override
  Future<void> saveExplainPrompt(String prompt) async {
    value = GatewaySettings(
      mode: value.mode,
      hasExplicitMode: value.hasExplicitMode,
      url: value.url,
      token: value.token,
      providerId: value.providerId,
      directBaseUrl: value.directBaseUrl,
      directTextModel: value.directTextModel,
      directVisionModel: value.directVisionModel,
      directApiKey: value.directApiKey,
      customExplainPrompt: prompt.trim(),
    );
  }

  @override
  Future<GatewayClient?> client({GatewaySettings? settings}) async {
    clientRequests++;
    return null;
  }
}

class BrushAppFixture {
  BrushAppFixture(this.tester);

  final WidgetTester tester;
  final db = AppDatabase(NativeDatabase.memory());
  final settings = MemoryGatewaySettings();
  final _memory = _Preferences();
  late final prefs = StudyPrefsStore(preferences: _memory);
  late final repo = DriftDeckRepository(db);
  late ProviderContainer _container;

  GoRouter get router => _container.read(routerProvider);

  Future<void> launch({FileExportService? exporter}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          gatewaySettingsProvider.overrideWithValue(settings),
          studyPrefsStoreProvider.overrideWithValue(prefs),
          sampleDeckSeederProvider.overrideWithValue(
            SampleDeckSeeder(db: db, decks: repo, preferences: _memory),
          ),
          if (exporter != null)
            fileExportServiceProvider.overrideWithValue(exporter),
        ],
        child: const SmartMistakeBookApp(),
      ),
    );
    _container = ProviderScope.containerOf(
      tester.element(find.byType(SmartMistakeBookApp)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> push(String location, {Object? extra}) async {
    unawaited(router.push<void>(location, extra: extra));
    await tester.pumpAndSettle();
  }

  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));
    await db.close();
  }

  Finder tab(String label) => find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );

  Future<void> tap(Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> text(String label) => tap(find.text(label));
}

void brushWidgetTest(
  String description,
  Future<void> Function(BrushAppFixture app, WidgetTester tester) test,
) {
  testWidgets(description, (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final fixture = BrushAppFixture(tester);
    try {
      await test(fixture, tester);
      expect(tester.takeException(), isNull);
    } finally {
      await fixture.close();
    }
  });
}
