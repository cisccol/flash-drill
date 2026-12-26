import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/core/database/app_database.dart';
import 'package:smart_mistake_book/core/database/category_repository.dart';
import 'package:smart_mistake_book/core/database/knowledge_repository.dart';
import 'package:smart_mistake_book/core/database/mistake_repository.dart';
import 'package:smart_mistake_book/core/database/normalization.dart';
import 'package:smart_mistake_book/core/database/practice_repository.dart';
import 'package:smart_mistake_book/core/database/question_bank_repository.dart';
import 'package:smart_mistake_book/core/review/sm2_scheduler.dart';

void main() {
  late AppDatabase db;
  late DriftKnowledgeRepository knowledge;
  late DriftMistakeRepository mistakes;
  late DriftQuestionBankRepository bank;
  late DriftPracticeRepository practice;
  final today = DateTime.utc(2026, 12, 25, 10);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    knowledge = DriftKnowledgeRepository(db);
    mistakes = DriftMistakeRepository(db);
    bank = DriftQuestionBankRepository(db);
    practice = DriftPracticeRepository(db);
  });
  tearDown(() async => db.close());

  Future<StudyMaterial> material() => knowledge.createMaterial(
    StudyMaterialsCompanion.insert(
      stage: 'university',
      subject: 'math',
      title: '高数期末',
      sourceType: 'markdown',
    ),
  );

  Future<KnowledgeTag> tag(
    String name, {
    String? course,
    int mastery = 0,
    int weight = 1,
    String? parent,
  }) => knowledge.upsertTag(
    KnowledgeTagsCompanion(
      stage: const Value('university'),
      subject: const Value('math'),
      name: Value(name),
      materialId: Value(course),
      summary: const Value('核心概念摘要'),
      examWeight: Value(weight),
      masteryScore: Value(mastery),
      parentId: Value(parent),
    ),
  );

  MistakesCompanion problem({String stem = 'Evaluate the integral 定积分换元'}) =>
      MistakesCompanion.insert(
        stage: 'university',
        subject: 'math',
        questionType: 'short_answer',
        difficulty: 3,
        stem: stem,
        analysis: const Value('Use substitution.'),
        chapterNote: const Value('calculus chapter'),
        errorNote: const Value('Forgot bounds'),
        answer: const Value('3'),
      );

  BankEntry entry({
    String? tagId,
    String stem = 'What is the integral?',
    Set<String> tags = const {},
  }) => BankEntry(
    QuestionsCompanion.insert(
      sourceType: 'ai_from_knowledge',
      sourceTagId: Value(tagId),
      stage: 'university',
      subject: 'math',
      questionType: 'short_answer',
      difficulty: 3,
      stem: stem,
      answer: const Value('2'),
      analysis: const Value('Check derivative.'),
    ),
    tagIds: tags,
  );

  test(
    'creates fourteen main tables, FTS5, indexes and gentle achievements',
    () async {
      final tables = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
          .get();
      final names = tables.map((row) => row.read<String>('name')).toSet();
      expect(db.allTables.length, 14);
      expect(
        names,
        containsAll([
          'user_categories',
          'study_materials',
          'knowledge_tags',
          'mistakes',
          'mistake_tags',
          'questions',
          'question_tags',
          'import_batches',
          'practice_sessions',
          'practice_attempts',
          'achievements',
          'question_decks',
          'deck_questions',
          'deck_exam_records',
          'mistakes_fts',
        ]),
      );
      final index = await db
          .customSelect(
            "SELECT sql FROM sqlite_master WHERE name = 'knowledge_tags_subject_name'",
          )
          .getSingle();
      expect(index.read<String>('sql'), contains('subject, normalized_name'));
      final achievements = await db.select(db.achievements).get();
      expect(achievements.length, 3);
      expect(achievements.every((item) => item.progress == 0), isTrue);
      expect(
        achievements.first.id,
        matches(
          RegExp(
            r'^[\da-f]{8}-[\da-f]{4}-4[\da-f]{3}-[89ab][\da-f]{3}-[\da-f]{12}$',
          ),
        ),
      );
      expect(
        await db
            .customSelect('PRAGMA foreign_keys')
            .getSingle()
            .then((row) => row.read<int>('foreign_keys')),
        1,
      );
    },
  );

  test(
    'Unicode uniqueness and tag merge preserve problem links and hierarchy',
    () async {
      final source = await tag('Ｓｔｒａße');
      final equivalent = await tag(' S T R A S S E ');
      expect(normalizeTagName(' Ｓｔｒａße \u00a0 ς '), 'strasseσ');
      expect(equivalent.id, source.id);
      final target = await tag('导数', parent: source.id, weight: 3);
      final child = await tag('切线', parent: source.id);
      final a = await mistakes.create(
        problem(),
        tagIds: {source.id, target.id},
      );
      final b = await mistakes.create(
        problem(stem: 'Second example'),
        tagIds: {source.id},
      );
      final question = await bank.add(
        entry(tagId: source.id, tags: {source.id}),
      );
      await knowledge.mergeTags(sourceId: source.id, targetId: target.id);
      expect(await knowledge.getTag(source.id), isNull);
      expect((await knowledge.getTag(target.id))!.parentId, isNull);
      expect((await knowledge.getTag(child.id))!.parentId, target.id);
      expect((await bank.get(question.id))!.sourceTagId, target.id);
      expect(
        (await mistakes.search(MistakeFilter(tagIds: {target.id})))
            .map((row) => row.id),
        unorderedEquals([a.id, b.id]),
      );
      final activeLinks = await (db.select(
        db.mistakeTags,
      )..where((t) => t.deletedAt.isNull())).get();
      expect(activeLinks.map((row) => row.tagId), everyElement(target.id));
      expect(activeLinks.length, 2);
    },
  );

  test(
    'FTS covers all columns, filters Chinese and updates on edits and deletion',
    () async {
      final a = await mistakes.create(problem());
      final other = await mistakes.create(
        problem(stem: 'A different topic').copyWith(subject: const Value('cs')),
      );
      for (final keyword in [
        'Integral',
        'substitution',
        'forgot',
        'chapter',
        '积分换',
        '积分',
      ]) {
        final found = await mistakes.search(
          MistakeFilter(
            keywords: keyword,
            subject: 'math',
            stage: 'university',
            maxMastery: 0,
            difficulty: 3,
          ),
        );
        expect(found.map((row) => row.id), [a.id], reason: keyword);
      }
      await mistakes.update(
        a.id,
        const MistakesCompanion(stem: Value('Differential equations')),
      );
      expect(
        await mistakes.search(const MistakeFilter(keywords: 'integral')),
        isEmpty,
      );
      expect(
        await mistakes.search(const MistakeFilter(keywords: 'Differential')),
        hasLength(1),
      );
      await mistakes.delete(a.id);
      expect(
        await mistakes.search(const MistakeFilter(keywords: 'Differential')),
        isEmpty,
      );
      await (db.delete(db.mistakes)..where((m) => m.id.equals(other.id))).go();
      expect(
        await db.customSelect('SELECT rowid FROM mistakes_fts').get(),
        isEmpty,
      );
      await expectLater(
        mistakes.create(
          problem().copyWith(figureImagePath: const Value('../escape.png')),
        ),
        throwsArgumentError,
      );
    },
  );

  test(
    'batch import is atomic and rollback is scoped and repeatable',
    () async {
      final known = await tag('积分');
      final imported = await bank.importBatch(
        fileName: 'review.json',
        format: 'json',
        entries: [
          entry(tags: {known.id}),
          entry(stem: 'Second item'),
        ],
        failedCount: 1,
      );
      final cached = await bank.add(entry());
      final pool = await bank.candidates(subject: 'math', stage: 'university');
      expect(imported.importedCount, 2);
      expect(imported.failedCount, 1);
      expect(pool.length, 3);
      expect(
        pool.where((item) => item.tagIds.contains(known.id)),
        hasLength(1),
      );
      await expectLater(
        bank.importBatch(
          fileName: 'bad.json',
          format: 'json',
          entries: [
            entry(),
            entry(tags: {'missing-tag'}),
          ],
        ),
        throwsA(isA<Exception>()),
      );
      expect(await db.select(db.importBatches).get(), hasLength(1));
      expect(await db.select(db.questions).get(), hasLength(3));
      expect(await bank.rollbackBatch(imported.id), 2);
      expect(await bank.rollbackBatch(imported.id), 0);
      expect(await bank.get(cached.id), isNotNull);
      expect(
        await bank.candidates(subject: 'math', stage: 'university'),
        hasLength(1),
      );
      final links = await db.select(db.questionTags).get();
      expect(links.single.deletedAt, isNotNull);
    },
  );

  test('similar practice keeps category matches without a stage and retains cached variants after a move', () async {
    final original = await mistakes.create(
      problem().copyWith(stage: const Value('other')),
    );
    final cached = await bank.add(
      BankEntry(
        entry().question.copyWith(
          sourceType: const Value('ai_variant'),
          sourceMistakeId: Value(original.id),
        ),
      ),
    );
    final nearby = await bank.add(
      BankEntry(entry().question.copyWith(subject: const Value('期末复盘'))),
    );
    await bank.add(entry());
    await DriftCategoryRepository(db)
        .moveMistakeToCategory(original.id, '期末复盘');
    final moved = (await mistakes.get(original.id))!;
    final candidates = await bank.candidates(
      subject: moved.subject,
      stage: moved.stage,
      sourceMistakeId: moved.id,
    );
    expect(
      candidates.map((candidate) => candidate.id),
      unorderedEquals([cached.id, nearby.id]),
    );
    expect(
      await bank.candidates(subject: moved.subject, stage: 'primary'),
      isEmpty,
    );
  });

  test('material CRUD, due cards and weighted exam coverage', () async {
    final course = await material();
    final learned = await tag('换元', course: course.id, mastery: 85, weight: 3);
    final pending = await tag('余项', course: course.id, weight: 1);
    await knowledge.updateMaterial(
      course.id,
      const StudyMaterialsCompanion(title: Value('微积分期末')),
    );
    await knowledge.updateTag(
      learned.id,
      KnowledgeTagsCompanion(
        nextReviewAt: Value(today.add(const Duration(days: 1))),
      ),
    );
    final rows = await knowledge.coverage();
    expect(rows.single.material.title, '微积分期末');
    expect(rows.single.total, 2);
    expect(rows.single.mastered, 1);
    expect(rows.single.fraction, .75);
    expect(
      (await knowledge.dueFlashcards(
        today,
        materialId: course.id,
      )).map((row) => row.id),
      [pending.id],
    );
    await knowledge.deleteMaterial(course.id);
    expect(await knowledge.getMaterial(course.id), isNull);
    expect(await knowledge.getTag(pending.id), isNull);
    expect(await knowledge.coverage(), isEmpty);
  });

  test(
    'practice atomically records an attempt and schedules a review',
    () async {
      final row = await mistakes.create(problem());
      final session = await practice.start(
        PracticeMode.mistakeReview,
        totalCount: 2,
      );
      final input = AttemptInput(
        sessionId: session.id,
        target: PracticeTarget.mistake,
        targetId: row.id,
        outcome: ReviewOutcome.correct,
        durationSec: 12,
      );
      await db.customStatement('''
      CREATE TRIGGER reject_attempt BEFORE INSERT ON practice_attempts BEGIN
        SELECT RAISE(ABORT, 'test rollback');
      END
    ''');
      await expectLater(
        practice.record(input, now: today),
        throwsA(isA<Exception>()),
      );
      expect((await mistakes.get(row.id))!.masteryScore, 0);
      expect(await practice.attempts(session.id), isEmpty);
      expect(
        (await db.select(db.practiceSessions).getSingle()).completedCount,
        0,
      );
      await db.customStatement('DROP TRIGGER reject_attempt');

      final saved = await practice.record(input, now: today);
      expect(saved.outcome, 'correct');
      final scheduled = (await mistakes.get(row.id))!;
      expect(scheduled.masteryScore, 20);
      expect(
        scheduled.nextReviewAt!.toUtc(),
        today.add(const Duration(days: 1)),
      );
      final updated = await db.select(db.practiceSessions).getSingle();
      expect(updated.completedCount, 1);
      expect(updated.durationSec, 12);
    },
  );

  test(
    'wrong quiz answer becomes a scheduled mistake with source tags',
    () async {
      final sourced = await tag('换元', mastery: 50);
      final question = await bank.add(entry(tagId: sourced.id));
      final session = await practice.start(
        PracticeMode.knowledgeQuiz,
        totalCount: 2,
      );
      final input = AttemptInput(
        sessionId: session.id,
        target: PracticeTarget.question,
        targetId: question.id,
        outcome: ReviewOutcome.wrong,
        userAnswer: '4',
      );
      final saved = await practice.record(input, now: today);
      final retried = await practice.record(input, now: today);
      expect(saved.mistakeId, isNotNull);
      expect(retried.mistakeId, saved.mistakeId);
      final row = (await mistakes.get(saved.mistakeId!))!;
      expect(row.stem, question.stem);
      expect(row.answer, '2');
      expect(row.source, 'knowledge_quiz');
      expect(row.nextReviewAt!.toUtc(), today.add(const Duration(days: 1)));
      expect((await knowledge.getTag(sourced.id))!.masteryScore, 0);
      expect(
        await mistakes.search(MistakeFilter(tagIds: {sourced.id})),
        hasLength(1),
      );
    },
  );
}
