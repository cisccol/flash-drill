import 'package:drift/drift.dart';

import '../review/recommendation_scorer.dart';
import 'app_database.dart';
import 'repository_support.dart';

class BankEntry {
  const BankEntry(this.question, {this.tagIds = const {}});
  final QuestionsCompanion question;
  final Set<String> tagIds;
}

abstract interface class QuestionBankRepository {
  Future<Question?> get(String id);
  Future<Question> add(BankEntry entry);
  Future<ImportBatch> importBatch({
    required String fileName,
    required String format,
    required List<BankEntry> entries,
    int failedCount = 0,
  });
  Future<int> rollbackBatch(String batchId);
  Future<List<RecommendationCandidate>> candidates({
    required String subject,
    required String stage,
  });
}

class DriftQuestionBankRepository implements QuestionBankRepository {
  DriftQuestionBankRepository(this.db);
  final AppDatabase db;

  @override
  Future<Question?> get(String id) => (db.select(
    db.questions,
  )..where((q) => q.id.equals(id) & q.deletedAt.isNull())).getSingleOrNull();

  @override
  Future<Question> add(BankEntry entry) =>
      db.transaction(() => _insert(entry, entry.question));

  Future<Question> _insert(BankEntry entry, QuestionsCompanion values) async {
    if (values.figureImagePath.present) {
      validateMediaPath(values.figureImagePath.value);
    }
    final row = await db.into(db.questions).insertReturning(values);
    await db.batch(
      (batch) => batch.insertAll(db.questionTags, [
        for (final tag in entry.tagIds)
          QuestionTagsCompanion.insert(questionId: row.id, tagId: tag),
      ]),
    );
    return row;
  }

  @override
  Future<ImportBatch> importBatch({
    required String fileName,
    required String format,
    required List<BankEntry> entries,
    int failedCount = 0,
  }) => db.transaction(() async {
    if (failedCount < 0) throw ArgumentError.value(failedCount, 'failedCount');
    final batch = await db
        .into(db.importBatches)
        .insertReturning(
          ImportBatchesCompanion.insert(
            fileName: fileName,
            format: format,
            importedCount: Value(entries.length),
            failedCount: Value(failedCount),
          ),
        );
    for (final entry in entries) {
      await _insert(
        entry,
        entry.question.copyWith(
          sourceType: Value(QuestionOrigin.imported.wire),
          importBatchId: Value(batch.id),
        ),
      );
    }
    return batch;
  });

  @override
  Future<int> rollbackBatch(String batchId) => db.transaction(() async {
    final now = DateTime.now().toUtc();
    final questions = db.selectOnly(db.questions)
      ..addColumns([db.questions.id])
      ..where(db.questions.importBatchId.equals(batchId));
    await (db.update(db.questionTags)..where(
          (t) => t.questionId.isInQuery(questions) & t.deletedAt.isNull(),
        ))
        .write(
          QuestionTagsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
        );
    final count =
        await (db.update(db.questions)..where(
              (q) => q.importBatchId.equals(batchId) & q.deletedAt.isNull(),
            ))
            .write(
              QuestionsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
            );
    await (db.update(
      db.importBatches,
    )..where((b) => b.id.equals(batchId) & b.deletedAt.isNull())).write(
      ImportBatchesCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
    return count;
  });

  @override
  Future<List<RecommendationCandidate>> candidates({
    required String subject,
    required String stage,
  }) async {
    final rows = await db
        .customSelect(
          '''
      SELECT q.id, q.source_type, q.difficulty, k.id AS tag_id,
              (SELECT max(a.created_at) FROM practice_attempts a
               WHERE a.question_id = q.id AND a.deleted_at IS NULL) AS practiced_at
      FROM questions q
      LEFT JOIN question_tags t ON t.question_id = q.id AND t.deleted_at IS NULL
      LEFT JOIN knowledge_tags k ON k.id = t.tag_id AND k.deleted_at IS NULL
      WHERE q.subject = ? AND q.stage = ? AND q.deleted_at IS NULL
    ''',
          variables: [Variable(subject), Variable(stage)],
        )
        .get();
    final candidates = <String, RecommendationCandidate>{};
    for (final row in rows) {
      final id = row.read<String>('id');
      final candidate = candidates.putIfAbsent(
        id,
        () => RecommendationCandidate(
          id: id,
          origin: QuestionOrigin.values.byNameOrWire(
            row.read<String>('source_type'),
          ),
          difficulty: row.read<int>('difficulty'),
          lastPracticedAt: row.readNullable<DateTime>('practiced_at'),
          tagIds: <String>{},
        ),
      );
      if (row.readNullable<String>('tag_id') case final tag?) {
        candidate.tagIds.add(tag);
      }
    }
    return candidates.values.toList();
  }
}

extension on List<QuestionOrigin> {
  QuestionOrigin byNameOrWire(String value) =>
      firstWhere((origin) => origin.wire == value);
}
