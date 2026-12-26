import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/core/database/app_database.dart';
import 'package:smart_mistake_book/core/database/category_repository.dart';
import 'package:smart_mistake_book/core/database/knowledge_repository.dart';
import 'package:smart_mistake_book/core/database/mistake_repository.dart';

void main() {
  late AppDatabase db;
  late DriftCategoryRepository categories;
  late DriftKnowledgeRepository knowledge;
  late DriftMistakeRepository mistakes;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    categories = DriftCategoryRepository(db);
    knowledge = DriftKnowledgeRepository(db);
    mistakes = DriftMistakeRepository(db);
  });

  tearDown(() => db.close());

  Future<Mistake> mistake(String category) => mistakes.create(
    MistakesCompanion.insert(
      stage: 'university',
      subject: category,
      questionType: 'short_answer',
      difficulty: 2,
      stem: '求极限。',
    ),
  );

  Future<(StudyMaterial, KnowledgeTag, Question)> addCourse(String name) async {
    final course = await knowledge.createMaterial(
      StudyMaterialsCompanion.insert(
        stage: 'university',
        subject: name,
        title: '$name 复习大纲',
        sourceType: 'markdown',
      ),
    );
    final card = await knowledge.upsertTag(
      KnowledgeTagsCompanion.insert(
        materialId: Value(course.id),
        stage: 'university',
        subject: name,
        name: '极限',
        normalizedName: '',
        summary: Value('$name 的笔记'),
        masteryScore: const Value(65),
      ),
    );
    final question = await db
        .into(db.questions)
        .insertReturning(
          QuestionsCompanion.insert(
            subject: name,
            stage: 'university',
            questionType: 'short_answer',
            difficulty: 2,
            stem: '用夹逼定理求极限。',
            sourceType: 'ai_from_knowledge',
            sourceTagId: Value(card.id),
          ),
        );
    return (course, card, question);
  }

  test('create trims names, rejects blank and active duplicates, and revives IDs at the end', () async {
    final first = await categories.createCategory('  期末复习  ');
    expect(first.name, '期末复习');
    await expectLater(categories.createCategory('  '), throwsArgumentError);
    await expectLater(categories.createCategory('期末复习 '), throwsArgumentError);
    expect((await categories.ensureCategory(' 期末复习')).id, first.id);

    final added = await Future.wait([
      categories.ensureCategory('专项复习'),
      categories.ensureCategory(' 专项复习 '),
    ]);
    expect(added.first.id, added.last.id);
    await categories.deleteCategory(first.id);
    final revived = await categories.createCategory('期末复习');
    expect(revived.id, first.id);
    expect(revived.deletedAt, isNull);
    expect(await categories.listCategories(), [added.first, revived]);
  });

  test('rename cascades to all four tables and preserves tag links and course membership', () async {
    final category = await categories.createCategory('高等数学');
    final other = await categories.createCategory('应用数学');
    final row = await mistake(category.name);
    final archived = await mistake(category.name);
    await mistakes.delete(archived.id);
    final (course, card, question) = await addCourse(category.name);
    await mistakes.update(row.id, const MistakesCompanion(), tagIds: {card.id});

    await expectLater(
      categories.renameCategory(category.id, other.name),
      throwsArgumentError,
    );
    expect((await mistakes.get(row.id))!.subject, category.name);

    await categories.renameCategory(category.id, ' 极限进阶 ');
    expect((await categories.listCategories()).first.name, '极限进阶');
    expect(
      (await db.select(db.mistakes).get()).map((item) => item.subject),
      everyElement('极限进阶'),
    );
    expect((await knowledge.getMaterial(course.id))!.subject, '极限进阶');
    expect((await knowledge.getTag(card.id))!.subject, '极限进阶');
    final movedQuestion = await db.select(db.questions).getSingle();
    expect(movedQuestion.subject, '极限进阶');
    expect(movedQuestion.id, question.id);
    expect(movedQuestion.sourceTagId, card.id);
    expect((await mistakes.tagsForMistake(row.id)).single.id, card.id);
    expect(
      (await knowledge.listTags(materialId: course.id)).single.id,
      card.id,
    );
  });

  test(
    'rename rolls back earlier row updates if a later cascade fails',
    () async {
      final category = await categories.createCategory('数学');
      final row = await mistake(category.name);
      await addCourse(category.name);
      await db.customStatement('''
      CREATE TRIGGER reject_category_change BEFORE UPDATE OF subject ON questions
      BEGIN SELECT RAISE(ABORT, 'test rollback'); END
      ''');
      await expectLater(
        categories.renameCategory(category.id, '新分类'),
        throwsException,
      );
      expect((await categories.listCategories()).single.name, '数学');
      expect((await mistakes.get(row.id))!.subject, '数学');
      expect((await db.select(db.studyMaterials).getSingle()).subject, '数学');
    },
  );

  test(
    'reorder persists consecutive sort orders and rejects stale lists',
    () async {
      final a = await categories.createCategory('甲');
      final b = await categories.createCategory('乙');
      final c = await categories.createCategory('丙');
      await categories.reorderCategories([c.id, a.id, b.id]);
      await expectLater(
        categories.reorderCategories([a.id, a.id, b.id]),
        throwsArgumentError,
      );
      final ordered = await DriftCategoryRepository(db).listCategories();
      expect(ordered.map((row) => row.id), [c.id, a.id, b.id]);
      expect(ordered.map((row) => row.sortOrder), [0, 1, 2]);
      final appended = await categories.createCategory('丁');
      expect(appended.sortOrder, 3);
    },
  );

  test('delete moves active records to a chosen fallback while keeping both sets of flashcards', () async {
    final removed = await categories.createCategory('高数');
    final kept = await categories.createCategory('期末');
    final active = await mistake(removed.name);
    final archived = await mistake(removed.name);
    await mistakes.delete(archived.id);
    final (course, card, question) = await addCourse(removed.name);
    final (otherCourse, otherCard, _) = await addCourse(kept.name);

    await expectLater(
      categories.deleteCategory(removed.id, fallbackName: removed.name),
      throwsArgumentError,
    );
    await categories.deleteCategory(removed.id, fallbackName: ' 期末 ');
    expect((await categories.listCategories()).map((row) => row.id), [kept.id]);
    expect((await mistakes.get(active.id))!.subject, kept.name);
    final archivedRow = await (db.select(
      db.mistakes,
    )..where((m) => m.id.equals(archived.id))).getSingle();
    expect(archivedRow.subject, removed.name);
    expect((await knowledge.getMaterial(course.id))!.subject, kept.name);
    expect(
      (await knowledge.listTags(materialId: course.id)).single.id,
      card.id,
    );
    expect(
      (await knowledge.listTags(materialId: otherCourse.id)).single.id,
      otherCard.id,
    );
    final movedCard = (await knowledge.getTag(card.id))!;
    expect(movedCard.subject, kept.name);
    expect(movedCard.summary, card.summary);
    expect(movedCard.masteryScore, card.masteryScore);
    final movedQuestion = await (db.select(
      db.questions,
    )..where((q) => q.id.equals(question.id))).getSingle();
    expect(movedQuestion.subject, kept.name);
    expect(movedQuestion.sourceTagId, card.id);
    final coverage = await knowledge.coverage();
    expect(coverage.map((entry) => entry.total), [1, 1]);
  });

  test(
    'delete creates the default fallback only if active content exists',
    () async {
      final empty = await categories.createCategory('空分类');
      await categories.deleteCategory(empty.id);
      expect(await categories.listCategories(), isEmpty);

      final questionOnly = await categories.createCategory('自有题库');
      await db
          .into(db.questions)
          .insert(
            QuestionsCompanion.insert(
              subject: questionOnly.name,
              stage: 'other',
              questionType: 'short_answer',
              difficulty: 1,
              stem: '题库题目',
              sourceType: 'imported',
            ),
          );
      await categories.deleteCategory(questionOnly.id);
      expect(
        (await categories.listCategories()).single.name,
        uncategorizedName,
      );
      expect(
        (await db.select(db.questions).getSingle()).subject,
        uncategorizedName,
      );
    },
  );

  test('move ensures the destination and reactive counts track active records in sort order', () async {
    final first = await categories.createCategory('数学');
    final empty = await categories.createCategory('待整理');
    final row = await mistake(first.name);
    final hidden = await mistake(first.name);
    await mistakes.delete(hidden.id);
    await addCourse(first.name);
    await categories.reorderCategories([empty.id, first.id]);

    final counts = StreamIterator(categories.watchCategoryCounts());
    final names = StreamIterator(categories.watchCategories());
    addTearDown(counts.cancel);
    addTearDown(names.cancel);
    expect(await names.moveNext(), isTrue);
    expect(names.current.map((entry) => entry.name), ['待整理', '数学']);
    expect(await counts.moveNext(), isTrue);
    expect(counts.current.map((entry) => entry.mistakeCount), [0, 1]);
    expect(counts.current.last.materialCount, 1);
    expect(counts.current.last.questionCount, 1);
    expect(counts.current.last.tagCount, 1);

    await categories.moveMistakeToCategory(row.id, ' 错题回顾 ');
    expect(await counts.moveNext(), isTrue);
    expect(counts.current.map((entry) => entry.category.name), [
      '待整理',
      '数学',
      '错题回顾',
    ]);
    expect(counts.current.map((entry) => entry.mistakeCount), [0, 0, 1]);
    expect((await mistakes.get(row.id))!.subject, '错题回顾');

    await expectLater(
      categories.moveMistakeToCategory(hidden.id, '不会创建'),
      throwsStateError,
    );
    expect(
      (await categories.listCategories()).map((item) => item.name),
      isNot(contains('不会创建')),
    );
  });
}
