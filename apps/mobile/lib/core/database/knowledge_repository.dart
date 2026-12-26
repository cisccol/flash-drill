import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'app_database.dart';
import 'normalization.dart';
import 'repository_support.dart';

class CourseCoverage {
  const CourseCoverage(
    this.material,
    this.total,
    this.mastered,
    this.weight,
    this.masteredWeight,
  );
  final StudyMaterial material;
  final int total;
  final int mastered;
  final int weight;
  final int masteredWeight;
  double get fraction => weight == 0 ? 0 : masteredWeight / weight;
}

abstract interface class KnowledgeRepository {
  Stream<List<StudyMaterial>> watchMaterials();
  Future<StudyMaterial?> getMaterial(String id);
  Future<StudyMaterial> createMaterial(StudyMaterialsCompanion values);
  Future<void> updateMaterial(String id, StudyMaterialsCompanion changes);
  Future<void> deleteMaterial(String id);
  Future<KnowledgeTag?> getTag(String id);
  Future<List<KnowledgeTag>> listTags({String? materialId});
  Stream<List<KnowledgeTag>> watchTags({String? materialId, String? subject});
  Future<KnowledgeTag> upsertTag(KnowledgeTagsCompanion values);
  Future<void> updateTag(String id, KnowledgeTagsCompanion changes);
  Future<void> deleteTag(String id);
  Future<void> mergeTags({required String sourceId, required String targetId});
  Future<List<KnowledgeTag>> dueFlashcards(DateTime now, {String? materialId});
  Stream<List<KnowledgeTag>> watchDueFlashcards(
    DateTime now, {
    String? materialId,
  });
  Stream<List<CourseCoverage>> watchCoverage();
  Future<List<CourseCoverage>> coverage();
}

class DriftKnowledgeRepository implements KnowledgeRepository {
  DriftKnowledgeRepository(this.db);
  final AppDatabase db;

  @override
  Stream<List<StudyMaterial>> watchMaterials() =>
      (db.select(db.studyMaterials)
            ..where((m) => m.deletedAt.isNull())
            ..orderBy([(m) => OrderingTerm.desc(m.createdAt)]))
          .watch();

  @override
  Future<StudyMaterial?> getMaterial(String id) => (db.select(
    db.studyMaterials,
  )..where((m) => m.id.equals(id) & m.deletedAt.isNull())).getSingleOrNull();

  @override
  Future<StudyMaterial> createMaterial(StudyMaterialsCompanion values) {
    if (values.imagePathsJson.present) {
      validateMediaPaths(values.imagePathsJson.value);
    }
    return db.into(db.studyMaterials).insertReturning(values);
  }

  @override
  Future<void> updateMaterial(
    String id,
    StudyMaterialsCompanion changes,
  ) async {
    if (changes.imagePathsJson.present) {
      validateMediaPaths(changes.imagePathsJson.value);
    }
    await (db.update(
      db.studyMaterials,
    )..where((m) => m.id.equals(id) & m.deletedAt.isNull())).write(
      changes.copyWith(
        id: const Value.absent(),
        updatedAt: Value(DateTime.now().toUtc()),
      ),
    );
  }

  @override
  Future<void> deleteMaterial(String id) => db.transaction(() async {
    final now = DateTime.now().toUtc();
    await (db.update(
      db.studyMaterials,
    )..where((m) => m.id.equals(id) & m.deletedAt.isNull())).write(
      StudyMaterialsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
    await (db.update(
      db.knowledgeTags,
    )..where((t) => t.materialId.equals(id) & t.deletedAt.isNull())).write(
      KnowledgeTagsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  });

  @override
  Future<KnowledgeTag?> getTag(String id) => (db.select(
    db.knowledgeTags,
  )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();

  @override
  Future<List<KnowledgeTag>> listTags({String? materialId}) =>
      _tagsQuery(materialId: materialId).get();

  @override
  Stream<List<KnowledgeTag>> watchTags({String? materialId, String? subject}) =>
      _tagsQuery(materialId: materialId, subject: subject).watch();

  SimpleSelectStatement<$KnowledgeTagsTable, KnowledgeTag> _tagsQuery({
    String? materialId,
    String? subject,
  }) => db.select(db.knowledgeTags)
    ..where(
      (t) =>
          t.deletedAt.isNull() &
          (materialId == null
              ? const Constant(true)
              : t.materialId.equals(materialId)) &
          (subject == null ? const Constant(true) : t.subject.equals(subject)),
    )
    ..orderBy([
      (t) => OrderingTerm.desc(t.examWeight),
      (t) => OrderingTerm.asc(t.name),
      (t) => OrderingTerm.asc(t.id),
    ]);

  @override
  Future<KnowledgeTag> upsertTag(KnowledgeTagsCompanion values) =>
      db.transaction(() async {
        final name = _normalized(values.name.value);
        final materialId = values.materialId.value;
        final existing =
            await (db.select(db.knowledgeTags)
                  ..where(
                    (t) =>
                        t.subject.equals(values.subject.value) &
                        t.normalizedName.equals(name) &
                        (values.materialId.present
                            ? t.materialId.equalsNullable(materialId)
                            : const Constant(true)),
                  )
                  ..orderBy([
                    (t) => OrderingTerm.desc(t.deletedAt.isNull()),
                    (t) => OrderingTerm.desc(t.materialId.isNull()),
                    (t) => OrderingTerm.asc(t.createdAt),
                    (t) => OrderingTerm.asc(t.id),
                  ])
                  ..limit(1))
                .getSingleOrNull();
        final now = DateTime.now().toUtc();
        final id =
            existing?.id ??
            (values.id.present ? values.id.value : const Uuid().v4());
        await _validateRelations(id, values);
        final data = values.copyWith(
          id: Value(id),
          name: Value(existing?.name ?? values.name.value.trim()),
          normalizedName: Value(name),
          deletedAt: const Value(null),
          updatedAt: Value(now),
        );
        if (existing == null) {
          return db.into(db.knowledgeTags).insertReturning(data);
        }
        await (db.update(db.knowledgeTags)..where((t) => t.id.equals(id)))
            .write(data.copyWith(createdAt: const Value.absent()));
        return (await getTag(id))!;
      });

  String _normalized(String name) {
    final normalized = normalizeTagName(name);
    if (normalized.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Tag name is blank.');
    }
    return normalized;
  }

  @override
  Future<void> updateTag(String id, KnowledgeTagsCompanion changes) =>
      db.transaction(() async {
        await _validateRelations(id, changes);
        final name = changes.name.present ? changes.name.value.trim() : null;
        await (db.update(
          db.knowledgeTags,
        )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).write(
          changes.copyWith(
            id: const Value.absent(),
            name: name == null ? const Value.absent() : Value(name),
            normalizedName: name == null
                ? const Value.absent()
                : Value(_normalized(name)),
            updatedAt: Value(DateTime.now().toUtc()),
          ),
        );
      });

  Future<bool> _hasAncestor(String? parent, String child) async {
    final seen = <String>{};
    while (parent != null) {
      if (parent == child || !seen.add(parent)) return true;
      parent = (await getTag(parent))?.parentId;
    }
    return false;
  }

  Future<void> _validateRelations(
    String id,
    KnowledgeTagsCompanion values,
  ) async {
    if (values.materialId.present &&
        values.materialId.value != null &&
        await getMaterial(values.materialId.value!) == null) {
      throw StateError('Course material is missing.');
    }
    if (values.parentId.present && values.parentId.value != null) {
      final parent = values.parentId.value!;
      if (await getTag(parent) == null || await _hasAncestor(parent, id)) {
        throw StateError('Invalid parent tag.');
      }
    }
  }

  @override
  Future<void> deleteTag(String id) => db.transaction(() async {
    final now = DateTime.now().toUtc();
    final tag = await getTag(id);
    if (tag == null) return;
    await (db.update(
      db.knowledgeTags,
    )..where((t) => t.parentId.equals(id))).write(
      KnowledgeTagsCompanion(
        parentId: Value(tag.parentId),
        updatedAt: Value(now),
      ),
    );
    await (db.update(db.knowledgeTags)..where((t) => t.id.equals(id))).write(
      KnowledgeTagsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  });

  @override
  Future<void> mergeTags({
    required String sourceId,
    required String targetId,
  }) => db.transaction(() async {
    if (sourceId == targetId) return;
    final source = await getTag(sourceId);
    final target = await getTag(targetId);
    if (source == null || target == null || source.subject != target.subject) {
      throw StateError(
        'Tag merge requires two active tags in the same subject.',
      );
    }
    final now = DateTime.now().toUtc();
    final targetParent = await _hasAncestor(target.parentId, sourceId)
        ? source.parentId
        : target.parentId;
    await (db.update(
      db.knowledgeTags,
    )..where((t) => t.id.equals(targetId))).write(
      KnowledgeTagsCompanion(
        parentId: Value(targetParent),
        summary: Value(
          target.summary.isEmpty ? source.summary : target.summary,
        ),
        examWeight: Value(
          target.examWeight >= source.examWeight
              ? target.examWeight
              : source.examWeight,
        ),
        updatedAt: Value(now),
      ),
    );
    await (db.update(
      db.knowledgeTags,
    )..where((t) => t.parentId.equals(sourceId))).write(
      KnowledgeTagsCompanion(parentId: Value(targetId), updatedAt: Value(now)),
    );

    await _moveLinks(
      table: 'mistake_tags',
      owner: 'mistake_id',
      changes: db.mistakeTags,
      source: sourceId,
      target: targetId,
      now: now,
    );
    await _moveLinks(
      table: 'question_tags',
      owner: 'question_id',
      changes: db.questionTags,
      source: sourceId,
      target: targetId,
      now: now,
    );
    await (db.update(
      db.questions,
    )..where((q) => q.sourceTagId.equals(sourceId))).write(
      QuestionsCompanion(sourceTagId: Value(targetId), updatedAt: Value(now)),
    );
    await (db.update(
      db.practiceAttempts,
    )..where((a) => a.tagId.equals(sourceId))).write(
      PracticeAttemptsCompanion(tagId: Value(targetId), updatedAt: Value(now)),
    );
    await (db.update(
      db.knowledgeTags,
    )..where((t) => t.id.equals(sourceId))).write(
      KnowledgeTagsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  });

  Future<void> _moveLinks({
    required String table,
    required String owner,
    required TableInfo changes,
    required String source,
    required String target,
    required DateTime now,
  }) async {
    // A former target association is revived. Otherwise the original link
    // keeps its UUID and moves to the canonical tag.
    await db.customUpdate(
      '''
      UPDATE $table AS existing SET deleted_at = NULL, updated_at = ?
      WHERE existing.tag_id = ? AND existing.deleted_at IS NOT NULL AND EXISTS(
        SELECT 1 FROM $table AS old WHERE old.$owner = existing.$owner
        AND old.tag_id = ? AND old.deleted_at IS NULL)
    ''',
      variables: [Variable(now), Variable(target), Variable(source)],
      updates: {changes},
    );
    await db.customUpdate(
      '''
      UPDATE $table AS old SET tag_id = ?, updated_at = ?
      WHERE old.tag_id = ? AND old.deleted_at IS NULL AND NOT EXISTS(
        SELECT 1 FROM $table AS existing WHERE existing.$owner = old.$owner AND existing.tag_id = ?)
    ''',
      variables: [
        Variable(target),
        Variable(now),
        Variable(source),
        Variable(target),
      ],
      updates: {changes},
    );
    await db.customUpdate(
      'UPDATE $table SET deleted_at = ?, updated_at = ? WHERE tag_id = ? AND deleted_at IS NULL',
      variables: [Variable(now), Variable(now), Variable(source)],
      updates: {changes},
    );
  }

  SimpleSelectStatement<$KnowledgeTagsTable, KnowledgeTag> _dueFlashcardsQuery(
    DateTime now, {
    String? materialId,
  }) => db.select(db.knowledgeTags)
    ..where(
      (t) =>
          t.deletedAt.isNull() &
          t.summary.equals('').not() &
          (t.nextReviewAt.isNull() |
              t.nextReviewAt.isSmallerOrEqualValue(now)) &
          (materialId == null
              ? const Constant(true)
              : t.materialId.equals(materialId)),
    )
    ..orderBy([
      (t) => OrderingTerm.desc(t.examWeight),
      (t) => OrderingTerm.asc(t.nextReviewAt),
      (t) => OrderingTerm.asc(t.id),
    ]);

  @override
  Future<List<KnowledgeTag>> dueFlashcards(
    DateTime now, {
    String? materialId,
  }) => _dueFlashcardsQuery(now, materialId: materialId).get();

  @override
  Stream<List<KnowledgeTag>> watchDueFlashcards(
    DateTime now, {
    String? materialId,
  }) => _dueFlashcardsQuery(now, materialId: materialId).watch();

  Selectable<CourseCoverage> _coverage() => db
      .customSelect(
        '''
    SELECT m.*, COUNT(t.id) AS total,
      COALESCE(SUM(CASE WHEN t.mastery_score >= 80 THEN 1 ELSE 0 END), 0) AS mastered,
      COALESCE(SUM(t.exam_weight), 0) AS total_weight,
      COALESCE(SUM(CASE WHEN t.mastery_score >= 80 THEN t.exam_weight ELSE 0 END), 0) AS mastered_weight
    FROM study_materials m LEFT JOIN knowledge_tags t ON t.material_id = m.id AND t.deleted_at IS NULL
    WHERE m.deleted_at IS NULL GROUP BY m.id ORDER BY m.exam_date IS NULL, m.exam_date, m.title, m.id
  ''',
        readsFrom: {db.studyMaterials, db.knowledgeTags},
      )
      .map(
        (row) => CourseCoverage(
          db.studyMaterials.map(row.data),
          row.read<int>('total'),
          row.read<int>('mastered'),
          row.read<int>('total_weight'),
          row.read<int>('mastered_weight'),
        ),
      );

  @override
  Stream<List<CourseCoverage>> watchCoverage() => _coverage().watch();

  @override
  Future<List<CourseCoverage>> coverage() => _coverage().get();
}
