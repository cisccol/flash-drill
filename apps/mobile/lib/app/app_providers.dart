import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/database/analytics_repository.dart';
import '../core/database/app_database.dart';
import '../core/database/knowledge_repository.dart';
import '../core/database/mistake_repository.dart';
import '../core/database/practice_repository.dart';
import '../core/database/question_bank_repository.dart';
import '../core/network/gateway_settings.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.local();
  ref.onDispose(() => unawaited(db.close()));
  return db;
});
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

final savedMistakesProvider = StreamProvider<List<Mistake>>(
  (ref) => ref.watch(mistakeRepositoryProvider).watch(),
);
final courseCoverageProvider = StreamProvider<List<CourseCoverage>>(
  (ref) => ref.watch(knowledgeRepositoryProvider).watchCoverage(),
);
final subjectMasteryProvider = StreamProvider<List<SubjectMastery>>(
  (ref) => ref.watch(analyticsRepositoryProvider).watchMastery(),
);
