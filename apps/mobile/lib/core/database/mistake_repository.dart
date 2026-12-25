import 'package:drift/drift.dart';

import 'app_database.dart';
import 'repository_support.dart';

class MistakeFilter {
  const MistakeFilter({
    this.subject,
    this.stage,
    this.questionType,
    this.difficulty,
    this.maxMastery,
    this.dueAt,
    this.tagIds = const {},
    this.keywords = '',
  });

  final String? subject;
  final String? stage;
  final String? questionType;
  final int? difficulty;
  final int? maxMastery;
  final DateTime? dueAt;
  final Set<String> tagIds;
  final String keywords;
}

abstract interface class MistakeRepository {
  Future<Mistake?> get(String id);
  Stream<List<Mistake>> watch([MistakeFilter filter = const MistakeFilter()]);
  Future<List<Mistake>> search([MistakeFilter filter = const MistakeFilter()]);
  Future<Mistake> create(
    MistakesCompanion values, {
    Set<String> tagIds = const {},
  });
  Future<void> update(
    String id,
    MistakesCompanion changes, {
    Set<String>? tagIds,
  });
  Future<void> delete(String id);
  Future<List<KnowledgeTag>> tagsForMistake(String mistakeId);
  Stream<List<KnowledgeTag>> watchTagsForMistake(String mistakeId);
}

class DriftMistakeRepository implements MistakeRepository {
  DriftMistakeRepository(this.db);
  final AppDatabase db;

  @override
  Future<Mistake?> get(String id) => (db.select(
    db.mistakes,
  )..where((m) => m.id.equals(id) & m.deletedAt.isNull())).getSingleOrNull();

  Selectable<Mistake> _select(MistakeFilter filter) {
    final dbFilters = ['m.deleted_at IS NULL'];
    final args = <Variable>[];
    void add(String clause, Variable arg) {
      dbFilters.add(clause);
      args.add(arg);
    }

    if (filter.subject case final value?) add('m.subject = ?', Variable(value));
    if (filter.stage case final value?) add('m.stage = ?', Variable(value));
    if (filter.questionType case final value?) {
      add('m.question_type = ?', Variable(value));
    }
    if (filter.difficulty case final value?) {
      add('m.difficulty = ?', Variable(value));
    }
    if (filter.maxMastery case final value?) {
      add('m.mastery_score <= ?', Variable(value));
    }
    if (filter.dueAt case final value?) {
      add(
        '(m.next_review_at IS NULL OR m.next_review_at <= ?)',
        Variable(value),
      );
    }
    for (final id in filter.tagIds) {
      add('''
        EXISTS(SELECT 1 FROM mistake_tags mt JOIN knowledge_tags kt ON kt.id = mt.tag_id
        WHERE mt.mistake_id = m.id AND mt.tag_id = ? AND mt.deleted_at IS NULL
          AND kt.deleted_at IS NULL)
      ''', Variable(id));
    }
    for (final word in filter.keywords.trim().split(RegExp(r'\s+'))) {
      if (word.isEmpty) continue;
      if (word.runes.length >= 3 && !word.contains('\u0000')) {
        add(
          'm.rowid IN (SELECT rowid FROM mistakes_fts WHERE mistakes_fts MATCH ?)',
          Variable('"${word.replaceAll('"', '""')}"'),
        );
      } else {
        final clauses = [
          'stem',
          'analysis',
          'error_note',
          'chapter_note',
        ].map((name) => 'instr(lower(m.$name), lower(?)) > 0');
        dbFilters.add('(${clauses.join(' OR ')})');
        args.addAll(List.generate(4, (_) => Variable(word)));
      }
    }
    return db
        .customSelect(
          'SELECT m.* FROM mistakes m WHERE ${dbFilters.join(' AND ')} ORDER BY m.created_at DESC, m.id',
          variables: args,
          readsFrom: {db.mistakes, db.mistakeTags, db.knowledgeTags},
        )
        .asyncMap((row) => db.mistakes.map(row.data));
  }

  @override
  Stream<List<Mistake>> watch([MistakeFilter filter = const MistakeFilter()]) =>
      _select(filter).watch();

  @override
  Future<List<Mistake>> search([
    MistakeFilter filter = const MistakeFilter(),
  ]) => _select(filter).get();

  @override
  Future<Mistake> create(
    MistakesCompanion values, {
    Set<String> tagIds = const {},
  }) => db.transaction(() async {
    _validateImages(values);
    final mistake = await db.into(db.mistakes).insertReturning(values);
    await _setTags(mistake.id, tagIds, DateTime.now().toUtc());
    return mistake;
  });

  @override
  Future<void> update(
    String id,
    MistakesCompanion changes, {
    Set<String>? tagIds,
  }) => db.transaction(() async {
    _validateImages(changes);
    final now = DateTime.now().toUtc();
    final matched =
        await (db.update(
          db.mistakes,
        )..where((m) => m.id.equals(id) & m.deletedAt.isNull())).write(
          changes.copyWith(id: const Value.absent(), updatedAt: Value(now)),
        );
    if (matched == 0) throw StateError('Mistake is missing.');
    if (tagIds != null) await _setTags(id, tagIds, now);
  });

  void _validateImages(MistakesCompanion values) {
    if (values.originalImagePath.present) {
      validateMediaPath(values.originalImagePath.value);
    }
    if (values.figureImagePath.present) {
      validateMediaPath(values.figureImagePath.value);
    }
  }

  Future<void> _setTags(String id, Set<String> tagIds, DateTime now) async {
    final links = await (db.select(
      db.mistakeTags,
    )..where((t) => t.mistakeId.equals(id))).get();
    for (final link in links) {
      final keep = tagIds.contains(link.tagId);
      if (keep != (link.deletedAt == null)) {
        await (db.update(
          db.mistakeTags,
        )..where((t) => t.id.equals(link.id))).write(
          MistakeTagsCompanion(
            deletedAt: Value(keep ? null : now),
            updatedAt: Value(now),
          ),
        );
      }
    }
    final added = tagIds.difference(links.map((link) => link.tagId).toSet());
    for (final tag in added) {
      await db
          .into(db.mistakeTags)
          .insert(MistakeTagsCompanion.insert(mistakeId: id, tagId: tag));
    }
  }

  @override
  Future<void> delete(String id) async {
    final now = DateTime.now().toUtc();
    await (db.update(db.mistakes)
          ..where((m) => m.id.equals(id) & m.deletedAt.isNull()))
        .write(MistakesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
  }

  Selectable<KnowledgeTag> _tagsForMistake(String mistakeId) => db
      .customSelect(
        '''
    SELECT kt.* FROM knowledge_tags kt
    JOIN mistake_tags mt ON mt.tag_id = kt.id
    WHERE mt.mistake_id = ? AND mt.deleted_at IS NULL AND kt.deleted_at IS NULL
    ORDER BY kt.exam_weight DESC, kt.name ASC
  ''',
        variables: [Variable(mistakeId)],
        readsFrom: {db.knowledgeTags, db.mistakeTags},
      )
      .asyncMap((row) => db.knowledgeTags.map(row.data));

  @override
  Future<List<KnowledgeTag>> tagsForMistake(String mistakeId) =>
      _tagsForMistake(mistakeId).get();

  @override
  Stream<List<KnowledgeTag>> watchTagsForMistake(String mistakeId) =>
      _tagsForMistake(mistakeId).watch();
}
