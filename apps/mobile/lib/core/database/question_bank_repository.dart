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
  Future<List<Question>> byIds(List<String> ids);
  Future<List<Question>> forTags(Set<String> tagIds);
  Stream<List<Question>> watchQuestions({String? sourceType, String? subject});
  Stream<List<ImportBatch>> watchBatches();
  Future<Question> add(BankEntry entry);
  Future<void> updateQuestion(String id, QuestionsCompanion changes);
  Future<void> deleteQuestion(String id);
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
    String? sourceMistakeId,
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
  Future<List<Question>> byIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final rows = await (db.select(
      db.questions,
    )..where((q) => q.id.isIn(ids) & q.deletedAt.isNull())).get();
    final map = {for (final q in rows) q.id: q};
    return [for (final id in ids) ?map[id]];
  }

  @override
  Future<List<Question>> forTags(Set<String> tagIds) async {
    if (tagIds.isEmpty) return const [];
    final placeholders = List.filled(tagIds.length, '?').join(',');
    final vars = [for (final id in tagIds) Variable(id)];
    return db
        .customSelect(
          '''
      SELECT DISTINCT q.* FROM questions q
      LEFT JOIN question_tags qt ON qt.question_id = q.id AND qt.deleted_at IS NULL
      WHERE q.deleted_at IS NULL
        AND (q.source_tag_id IN ($placeholders) OR qt.tag_id IN ($placeholders))
      ORDER BY CASE WHEN q.source_type = 'imported' THEN 0 ELSE 1 END, q.created_at DESC
    ''',
          variables: [...vars, ...vars],
          readsFrom: {db.questions, db.questionTags},
        )
        .asyncMap((row) => db.questions.map(row.data))
        .get();
  }

  @override
  Stream<List<Question>> watchQuestions({
    String? sourceType,
    String? subject,
  }) =>
      (db.select(db.questions)
            ..where(
              (q) =>
                  q.deletedAt.isNull() &
                  (sourceType == null
                      ? const Constant(true)
                      : q.sourceType.equals(sourceType)) &
                  (subject == null
                      ? const Constant(true)
                      : q.subject.equals(subject)),
            )
            ..orderBy([(q) => OrderingTerm.desc(q.createdAt)]))
          .watch();

  @override
  Stream<List<ImportBatch>> watchBatches() =>
      (db.select(db.importBatches)
            ..where((b) => b.deletedAt.isNull())
            ..orderBy([(b) => OrderingTerm.desc(b.createdAt)]))
          .watch();

  @override
  Future<Question> add(BankEntry entry) =>
      db.transaction(() => _insert(entry, entry.question));

  @override
  Future<void> updateQuestion(String id, QuestionsCompanion changes) async {
    await (db.update(
      db.questions,
    )..where((q) => q.id.equals(id) & q.deletedAt.isNull())).write(
      changes.copyWith(
        id: const Value.absent(),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  @override
  Future<void> deleteQuestion(String id) async {
    final now = DateTime.now().toUtc();
    await (db.update(
      db.questions,
    )..where((q) => q.id.equals(id) & q.deletedAt.isNull())).write(
      QuestionsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  }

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
    String? sourceMistakeId,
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
      WHERE q.deleted_at IS NULL AND (
        q.source_mistake_id = ? OR (q.subject = ? AND (? = 'other' OR q.stage = ?))
      )
    ''',
          variables: [
            Variable<String>(sourceMistakeId),
            Variable(subject),
            Variable(stage),
            Variable(stage),
          ],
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
