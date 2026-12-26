import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/database/analytics_repository.dart';
import '../core/database/app_database.dart';
import '../core/database/category_repository.dart';
import '../core/database/deck_repository.dart';
import '../core/database/knowledge_repository.dart';
import '../core/database/mistake_repository.dart';
import '../core/database/practice_repository.dart';
import '../core/database/question_bank_repository.dart';
import '../core/import/exam_paper_parser.dart';
import '../core/network/deck_ai_service.dart';
import '../core/network/gateway_client.dart';
import '../core/network/gateway_settings.dart';
import '../core/network/local_demo_gateway.dart';
import '../core/pdf/exam_paper_builder.dart';
import '../core/storage/backup_service.dart';
import '../core/storage/file_export.dart';
import '../core/storage/media_store.dart';
import '../core/storage/sample_data_seeder.dart';
import '../core/storage/sample_deck_seeder.dart';
import '../core/storage/study_prefs.dart';
import '../features/bank/bank_import_parser.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.local();
  ref.onDispose(() => unawaited(db.close()));
  return db;
});
final mediaStoreProvider = Provider<MediaStore>(
  (_) => createPlatformMediaStore(),
);
final fileExportServiceProvider = Provider<FileExportService>(
  (_) => createPlatformFileExportService(),
);
final categoryRepositoryProvider = Provider<CategoryRepository>(
  (ref) => DriftCategoryRepository(ref.watch(databaseProvider)),
);
final userCategoriesProvider = StreamProvider<List<UserCategory>>(
  (ref) => ref.watch(categoryRepositoryProvider).watchCategories(),
);
final categoryCountsProvider = StreamProvider<List<CategoryWithCount>>(
  (ref) => ref.watch(categoryRepositoryProvider).watchCategoryCounts(),
);
final mistakeRepositoryProvider = Provider<MistakeRepository>(
  (ref) => DriftMistakeRepository(ref.watch(databaseProvider)),
);
final knowledgeRepositoryProvider = Provider<KnowledgeRepository>(
  (ref) => DriftKnowledgeRepository(ref.watch(databaseProvider)),
);
final questionBankRepositoryProvider = Provider<QuestionBankRepository>(
  (ref) => DriftQuestionBankRepository(ref.watch(databaseProvider)),
);
final practiceRepositoryProvider = Provider<PracticeRepository>(
  (ref) => DriftPracticeRepository(ref.watch(databaseProvider)),
);
final analyticsRepositoryProvider = Provider<AnalyticsRepository>(
  (ref) => DriftAnalyticsRepository(ref.watch(databaseProvider)),
);
final gatewaySettingsProvider = Provider<GatewaySettingsStore>(
  (_) => PluginGatewaySettingsStore(),
);
final gatewayStatusProvider = FutureProvider<GatewaySettings>(
  (ref) => ref.watch(gatewaySettingsProvider).load(),
);
final backupServiceProvider = Provider<BackupService>(
  (ref) =>
      BackupService(ref.watch(databaseProvider), ref.watch(mediaStoreProvider)),
);
final examPaperBuilderProvider = Provider<ExamPaperBuilder>(
  (_) => const ExamPaperBuilder(),
);
final bankImportParserProvider = Provider<BankImportParser>(
  (_) => const BankImportParser(),
);
final sampleDataSeederProvider = Provider<SampleDataSeeder>(
  (ref) => SampleDataSeeder(
    db: ref.watch(databaseProvider),
    mistakes: ref.watch(mistakeRepositoryProvider),
    knowledge: ref.watch(knowledgeRepositoryProvider),
    bank: ref.watch(questionBankRepositoryProvider),
  ),
);

final examPaperParserProvider = Provider<ExamPaperParser>(
  (_) => const ExamPaperParser(),
);

// Keep the database repository independent of device preferences.
class _StudyDeckRepository extends DriftDeckRepository {
  _StudyDeckRepository(super.db, this.clearPositions, {super.parser});

  final Future<void> Function(String) clearPositions;

  @override
  Future<void> resetDeckProgress(
    String deckId, {
    bool clearWrongBook = false,
  }) async {
    await super.resetDeckProgress(deckId, clearWrongBook: clearWrongBook);
    await clearPositions(deckId);
  }

  @override
  Future<void> deleteDeck(String deckId) async {
    await super.deleteDeck(deckId);
    await clearPositions(deckId);
  }
}

final deckRepositoryProvider = Provider<DeckRepository>(
  (ref) => _StudyDeckRepository(
    ref.watch(databaseProvider),
    (id) => ref
        .read(studyPrefsProvider.notifier)
        .updatePrefs((prefs) => prefs.withoutDeckTypePositions(id)),
    parser: ref.watch(examPaperParserProvider),
  ),
);
final decksWithStatsProvider = StreamProvider<List<DeckWithStats>>(
  (ref) => ref.watch(deckRepositoryProvider).watchDecksWithStats(),
);
final overallBrushStatsProvider = StreamProvider<OverallBrushStats>(
  (ref) => ref.watch(deckRepositoryProvider).watchOverallStats(),
);
final deckAiServiceProvider = Provider<DeckAiService>((ref) {
  final store = ref.watch(gatewaySettingsProvider);
  return DeckAiService(
    loadExplainPrompt: () async => (await store.load()).customExplainPrompt,
    parser: ref.watch(examPaperParserProvider),
    resolveClient: () async {
      final settings = await store.load();
      if (settings.mode != AiConnectionMode.directApi ||
          settings.directApiKey.trim().isEmpty) {
        return null;
      }
      return store.client(settings: settings);
    },
  );
});
final studyPrefsStoreProvider = Provider<StudyPrefsStore>(
  (_) => StudyPrefsStore(),
);
final studyPrefsProvider =
    AsyncNotifierProvider<StudyPrefsNotifier, StudyPrefs>(
      StudyPrefsNotifier.new,
    );

class StudyPrefsNotifier extends AsyncNotifier<StudyPrefs> {
  @override
  Future<StudyPrefs> build() => ref.watch(studyPrefsStoreProvider).load();

  Future<void> updatePrefs(StudyPrefs Function(StudyPrefs) change) async {
    final value = await ref.read(studyPrefsStoreProvider).update(change);
    if (ref.mounted) state = AsyncData(value);
  }
}

final sampleDeckSeederProvider = Provider<SampleDeckSeeder>(
  (ref) => SampleDeckSeeder(
    db: ref.watch(databaseProvider),
    decks: ref.watch(deckRepositoryProvider),
  ),
);

/// The only hosts that use the developer's loopback mock by default.
bool isLocalPreviewHost(String host) =>
    host == 'localhost' || host == '127.0.0.1';

Future<GatewayClient?> resolveGatewayClient(WidgetRef ref) async {
  final store = ref.read(gatewaySettingsProvider);
  final settings = await store.load();
  switch (settings.mode) {
    case AiConnectionMode.directApi:
      if (!settings.hasDirectCredentials) throw missingDirectSettings;
      return await store.client(settings: settings) ??
          (throw missingDirectSettings);
    case AiConnectionMode.gateway:
      return await store.client(settings: settings) ??
          (throw missingGatewaySettings);
    case AiConnectionMode.demo:
      if (!settings.hasExplicitMode &&
          kIsWeb &&
          isLocalPreviewHost(Uri.base.host)) {
        return GatewayClient(
          baseUri: Uri.parse('http://127.0.0.1:8000'),
          appToken: 'local-smart-mistake-demo',
          deviceId: 'web-preview-device',
        );
      }
      return LocalDemoGatewayClient();
  }
}

final savedMistakesProvider = StreamProvider<List<Mistake>>(
  (ref) => ref.watch(mistakeRepositoryProvider).watch(),
);
final allTagsProvider = StreamProvider<List<KnowledgeTag>>(
  (ref) => ref.watch(knowledgeRepositoryProvider).watchTags(),
);
final mistakeTagsProvider = StreamProvider.family<List<KnowledgeTag>, String>(
  (ref, mistakeId) =>
      ref.watch(mistakeRepositoryProvider).watchTagsForMistake(mistakeId),
);
final courseTagsProvider = StreamProvider.family<List<KnowledgeTag>, String>(
  (ref, materialId) =>
      ref.watch(knowledgeRepositoryProvider).watchTags(materialId: materialId),
);
final courseCoverageProvider = StreamProvider<List<CourseCoverage>>(
  (ref) => ref.watch(knowledgeRepositoryProvider).watchCoverage(),
);

enum MistakesLibraryTab { mistakes, courses }

class _MistakesLibraryTabNotifier extends Notifier<MistakesLibraryTab> {
  @override
  MistakesLibraryTab build() => MistakesLibraryTab.mistakes;

  void select(MistakesLibraryTab tab) => state = tab;
}

final mistakesLibraryTabProvider =
    NotifierProvider<_MistakesLibraryTabNotifier, MistakesLibraryTab>(
      _MistakesLibraryTabNotifier.new,
    );
final dueFlashcardsProvider = StreamProvider<List<KnowledgeTag>>(
  (ref) => ref
      .watch(knowledgeRepositoryProvider)
      .watchDueFlashcards(
        DateTime.now().toUtc().add(const Duration(minutes: 1)),
      ),
);
final subjectMasteryProvider = StreamProvider<List<SubjectMastery>>(
  (ref) => ref.watch(analyticsRepositoryProvider).watchMastery(),
);
final weakTagsProvider = StreamProvider<List<WeakTagStat>>(
  (ref) => ref.watch(analyticsRepositoryProvider).watchWeakTags(),
);
final errorReasonsProvider = StreamProvider<List<ErrorReasonStat>>(
  (ref) => ref.watch(analyticsRepositoryProvider).watchErrorReasons(),
);
final studyOverviewProvider = StreamProvider<StudyOverviewStats>(
  (ref) => ref.watch(analyticsRepositoryProvider).watchOverview(),
);
final achievementsProvider = StreamProvider<List<Achievement>>(
  (ref) => ref.watch(analyticsRepositoryProvider).watchAchievements(),
);
final bankQuestionsProvider = StreamProvider<List<Question>>(
  (ref) => ref.watch(questionBankRepositoryProvider).watchQuestions(),
);
final importBatchesProvider = StreamProvider<List<ImportBatch>>(
  (ref) => ref.watch(questionBankRepositoryProvider).watchBatches(),
);
