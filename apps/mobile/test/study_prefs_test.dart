import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_mistake_book/app/app_providers.dart';
import 'package:smart_mistake_book/core/database/app_database.dart';
import 'package:smart_mistake_book/core/database/deck_repository.dart';
import 'package:smart_mistake_book/core/storage/sample_deck_seeder.dart';
import 'package:smart_mistake_book/core/storage/study_prefs.dart';

class _MemoryPrefs extends Fake implements SharedPreferencesAsync {
  final values = <String, Object>{};

  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;

  @override
  Future<void> setBool(String key, bool value) async => values[key] = value;

  @override
  Future<String?> getString(String key) async => values[key] as String?;

  @override
  Future<void> setString(String key, String value) async => values[key] = value;
}

void main() {
  test(
    'type positions are immutable, isolated by deck and validated on load',
    () async {
      final preferences = _MemoryPrefs();
      final store = StudyPrefsStore(preferences: preferences);
      const key = 'study_prefs_v2';
      preferences.values[key] = '{"activeDeckId":"d"}';
      final legacy = await store.load();
      expect(legacy.typePositions, isEmpty);
      final prefs = legacy
          .withTypePosition('d', 'choice', 8)
          .withTypePosition('d', 'single_choice', 5)
          .withTypePosition('d2', 'choice', 3)
          .copyWith(fontScale: 1.2);
      await store.save(prefs);
      final restored = await store.load();
      expect(restored.typePositions, {
        'd:choice': 8,
        'd:single_choice': 5,
        'd2:choice': 3,
      });
      expect(() => restored.typePositions.clear(), throwsUnsupportedError);
      expect(restored.typePositionFor('d', 'single_choice'), 5);
      expect(
        restored
            .withTypePosition('d', 'choice', -1)
            .typePositionFor('d', 'choice'),
        0,
      );
      expect(restored.withoutDeckTypePositions('d').typePositions, {
        'd2:choice': 3,
      });
      preferences.values[key] = jsonEncode({
        'typePositions': {
          'd:choice': 2,
          'd:judge': -1,
          'd:fill_blank': 1.2,
          'd:short_answer': '3',
        },
      });
      expect((await store.load()).typePositions, {'d:choice': 2});
    },
  );

  test(
    'loads defaults and persists concurrent Riverpod preference updates',
    () async {
      final prefs = _MemoryPrefs();
      final store = StudyPrefsStore(preferences: prefs);
      final providers = ProviderContainer(
        overrides: [studyPrefsStoreProvider.overrideWithValue(store)],
      );
      addTearDown(providers.dispose);

      final defaults = await providers.read(studyPrefsProvider.future);
      expect(defaults.activeDeckId, isNull);
      expect(defaults.autoAdvanceOnCorrect, isTrue);
      expect(defaults.slayThreshold, 1);
      expect(defaults.readingSkin, ReadingSkin.apple);
      expect(defaults.fontScale, 1);

      final notifier = providers.read(studyPrefsProvider.notifier);
      await Future.wait([
        notifier.updatePrefs(
          (p) => p.copyWith(activeDeckId: 'math', slayThreshold: 2),
        ),
        notifier.updatePrefs(
          (p) => p.copyWith(
            autoAdvanceOnCorrect: false,
            readingSkin: ReadingSkin.paper,
            fontScale: 1.2,
          ),
        ),
      ]);
      expect(
        providers.read(studyPrefsProvider).requireValue.readingSkin,
        ReadingSkin.paper,
      );
      final persisted = await StudyPrefsStore(preferences: prefs).load();
      expect(persisted.activeDeckId, 'math');
      expect(persisted.autoAdvanceOnCorrect, isFalse);
      expect(persisted.slayThreshold, 2);
      expect(persisted.readingSkin, ReadingSkin.paper);
      expect(persisted.fontScale, 1.2);
      await notifier.updatePrefs(
        (p) => p.copyWith(
          clearActiveDeckId: true,
          readingSkin: ReadingSkin.midnight,
        ),
      );
      final cleared = await store.load();
      expect(cleared.activeDeckId, isNull);
      expect(cleared.readingSkin, ReadingSkin.midnight);
    },
  );

  test('maps legacy skins and persists all four designer skins', () async {
    const key = 'study_prefs_v2';
    final preferences = _MemoryPrefs();
    final store = StudyPrefsStore(preferences: preferences);
    for (final entry in {
      'light': ReadingSkin.apple,
      'warm': ReadingSkin.paper,
      'dark': ReadingSkin.midnight,
      'unknown': ReadingSkin.apple,
    }.entries) {
      preferences.values[key] = jsonEncode({
        'readingSkin': entry.key,
        'activeDeckId': 'my-deck',
        'autoAdvanceOnCorrect': false,
      });
      final prefs = await store.load();
      expect(prefs.readingSkin, entry.value);
      expect(prefs.activeDeckId, 'my-deck');
      expect(prefs.autoAdvanceOnCorrect, isFalse);
    }
    expect(ReadingSkin.values.map((skin) => skin.name), [
      'apple',
      'paper',
      'midnight',
      'mint',
    ]);
    for (final skin in ReadingSkin.values) {
      await store.update((prefs) => prefs.copyWith(readingSkin: skin));
      expect(
        jsonDecode(preferences.values[key]! as String)['readingSkin'],
        skin.name,
      );
      expect((await store.load()).readingSkin, skin);
    }
  });

  test('seeds exactly once, preserves the flag after deletion, and permits a manual reload', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = DriftDeckRepository(db);
    final prefs = _MemoryPrefs();
    SampleDeckSeeder createSeeder() =>
        SampleDeckSeeder(db: db, decks: repo, preferences: prefs);
    final provider = createSeeder();

    final results = await Future.wait([
      provider.ensureStarterDeckSeeded(),
      createSeeder().ensureStarterDeckSeeded(),
    ]);
    final deck = results.nonNulls.single;
    expect(deck.title, '体验题库 · 数学与通识精选');
    expect(deck.category, '体验题库');
    final questions = await repo.listDeckQuestions(deck.id);
    expect(questions, hasLength(16));
    expect(
      questions.where((q) => q.questionType == 'single_choice'),
      hasLength(10),
    );
    expect(questions.where((q) => q.questionType == 'judge'), hasLength(4));
    expect(
      questions.where((q) => q.questionType == 'multi_choice'),
      hasLength(2),
    );
    expect(questions.map((q) => q.answer), [
      'C',
      'B',
      'A',
      'D',
      'B',
      'C',
      'D',
      'A',
      'C',
      'A',
      'true',
      'false',
      'false',
      'true',
      'A,C',
      'B,D',
    ]);
    expect(
      questions.every(
        (q) =>
            q.analysis.isNotEmpty &&
            !RegExp(r'【演示】|答案[:：]|解析[:：]').hasMatch(q.stem),
      ),
      isTrue,
    );
    expect(await prefs.getBool(SampleDeckSeeder.seededFlag), isTrue);
    await repo.deleteDeck(deck.id);
    expect(await createSeeder().ensureStarterDeckSeeded(), isNull);
    expect(await repo.listDecksWithStats(), isEmpty);
    final manual = await provider.seedStarterDeck();
    expect(manual.id, isNot(deck.id));
    expect(await repo.listDeckQuestions(manual.id), hasLength(16));
  });

  test('does not add a starter deck over an existing deck', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = DriftDeckRepository(db);
    final prefs = _MemoryPrefs();
    final seeder = SampleDeckSeeder(db: db, decks: repo, preferences: prefs);
    final userDeck = await repo.createDeckWithQuestions(
      title: '我的题库',
      questions: [],
    );
    expect(await seeder.ensureStarterDeckSeeded(), isNull);
    expect((await repo.listDecksWithStats()).single.deck.id, userDeck.id);
    expect(await prefs.getBool(SampleDeckSeeder.seededFlag), isTrue);
  });
}
