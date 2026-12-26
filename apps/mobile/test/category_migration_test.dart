import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show MigrationStrategy, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/core/database/app_database.dart';
import 'package:smart_mistake_book/core/database/category_repository.dart';
import 'package:smart_mistake_book/core/database/knowledge_repository.dart';
import 'package:smart_mistake_book/core/database/mistake_repository.dart';
import 'package:smart_mistake_book/core/storage/backup_service.dart';
import 'package:smart_mistake_book/core/storage/media_store_io.dart';

/// Recreates the production v1 layout with the v1 subject/name constraint.
class _Version1Database extends AppDatabase {
  _Version1Database(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration {
    final current = super.migration;
    return MigrationStrategy(
      onCreate: (migrator) async {
        await current.onCreate(migrator);
        await customStatement('DROP TABLE deck_exam_records');
        await customStatement('DROP TABLE deck_questions');
        await customStatement('DROP TABLE question_decks');
        await customStatement('DROP TABLE user_categories');
        await customStatement('DROP INDEX knowledge_tags_subject_name');
        await customStatement('''
          CREATE UNIQUE INDEX knowledge_tags_subject_name ON
          knowledge_tags (subject, normalized_name)
          ''');
      },
      beforeOpen: current.beforeOpen,
    );
  }
}

const _legacy = [
  ('math', '数学'),
  ('physics', '物理'),
  ('chemistry', '化学'),
  ('english', '英语'),
  ('chinese', '语文'),
  ('biology', '生物'),
  ('history', '历史'),
  ('geography', '地理'),
  ('politics', '政治'),
  ('cs', '计算机'),
  ('economics', '经管'),
  ('other', '未分类'),
];

MistakesCompanion _mistake(String subject, int day, {DateTime? deletedAt}) =>
    MistakesCompanion.insert(
      stage: 'other',
      subject: subject,
      questionType: 'short_answer',
      difficulty: 2,
      stem: 'Legacy theorem $subject',
      createdAt: Value(DateTime.utc(2026, 12, day)),
      deletedAt: Value(deletedAt),
    );

Future<void> _populateV1(AppDatabase db) async {
  for (final (index, (code, _)) in _legacy.indexed) {
    await db.into(db.mistakes).insert(_mistake(code, index + 1));
  }
  await db.into(db.mistakes).insert(_mistake('数学', 15));
  await db
      .into(db.mistakes)
      .insert(_mistake('已删除科目', 16, deletedAt: DateTime.utc(2026, 12, 16)));
  final course = await db
      .into(db.studyMaterials)
      .insertReturning(
        StudyMaterialsCompanion.insert(
          stage: 'university',
          subject: 'math',
          title: '复习重点',
          sourceType: 'markdown',
          createdAt: Value(DateTime.utc(2026, 12, 20)),
        ),
      );
  await db
      .into(db.studyMaterials)
      .insert(
        StudyMaterialsCompanion.insert(
          stage: 'university',
          subject: '信号与系统',
          title: '信号与系统大纲',
          sourceType: 'markdown',
          createdAt: Value(DateTime.utc(2026, 12, 21)),
        ),
      );
  final tag = await db
      .into(db.knowledgeTags)
      .insertReturning(
        KnowledgeTagsCompanion.insert(
          materialId: Value(course.id),
          stage: 'university',
          subject: 'math',
          name: '极限',
          normalizedName: '极限',
        ),
      );
  await db
      .into(db.knowledgeTags)
      .insert(
        KnowledgeTagsCompanion.insert(
          stage: 'university',
          subject: '数学',
          name: '极限',
          normalizedName: '极限',
        ),
      );
  await db
      .into(db.questions)
      .insert(
        QuestionsCompanion.insert(
          subject: 'math',
          stage: 'university',
          questionType: 'short_answer',
          difficulty: 2,
          stem: '求极限',
          sourceType: 'ai_from_knowledge',
          sourceTagId: Value(tag.id),
        ),
      );
}

Future<void> _verifyMigratedData(AppDatabase db) async {
  final categories = await DriftCategoryRepository(db).listCategories();
  expect(categories.map((c) => c.name), [
    for (final (_, name) in _legacy) name,
    '信号与系统',
  ]);
  expect(categories.map((c) => c.sortOrder), List.generate(13, (i) => i));
  final active = await DriftMistakeRepository(db).search();
  expect(active.length, 13);
  expect(active.map((row) => row.subject).toSet(), {
    for (final (_, name) in _legacy) name,
  });
  final hits = await DriftMistakeRepository(db)
      .search(const MistakeFilter(keywords: 'Legacy theorem math'));
  expect(hits.single.subject, '数学');
  final knowledge = DriftKnowledgeRepository(db);
  final tags = await knowledge.listTags();
  expect(tags.map((t) => t.subject), ['数学', '数学']);
  final question = await db.select(db.questions).getSingle();
  expect(question.subject, '数学');
  final courseTag = (await knowledge.getTag(question.sourceTagId!))!;
  expect((await knowledge.getMaterial(courseTag.materialId!))!.subject, '数学');
  expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
}

Future<Uint8List> _v1Zip(_Version1Database db) async {
  final archive = Archive();
  void add(String name, Object data) {
    final bytes = utf8.encode(jsonEncode(data));
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  }

  add('manifest.json', {'format_version': 1, 'schema_version': 1});
  add('data.json', {
    'mistakes': [
      for (final row in await db.select(db.mistakes).get()) row.toJson(),
    ],
    'study_materials': [
      for (final row in await db.select(db.studyMaterials).get()) row.toJson(),
    ],
    'knowledge_tags': [
      for (final row in await db.select(db.knowledgeTags).get()) row.toJson(),
    ],
    'questions': [
      for (final row in await db.select(db.questions).get()) row.toJson(),
    ],
  });
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

void main() {
  test('opens a v1 SQLite database in place and retains migrated categories after reopening', () async {
    final temp = await Directory.systemTemp.createTemp('mistake-book-v1-');
    addTearDown(() => temp.delete(recursive: true));
    final file = File('${temp.path}/legacy.sqlite');
    final old = _Version1Database(NativeDatabase(file));
    try {
      await _populateV1(old);
    } finally {
      await old.close();
    }

    final upgraded = AppDatabase(NativeDatabase(file));
    try {
      await _verifyMigratedData(upgraded);
      expect(
        (await upgraded.customSelect('PRAGMA user_version').getSingle())
            .read<int>('user_version'),
        3,
      );
    } finally {
      await upgraded.close();
    }
    final reopened = AppDatabase(NativeDatabase(file));
    addTearDown(reopened.close);
    await _verifyMigratedData(reopened);
    await expectLater(
      reopened
          .into(reopened.userCategories)
          .insert(UserCategoriesCompanion.insert(name: '数学')),
      throwsException,
    );
  });

  test(
    'restores a v1 ZIP without user_categories and derives v2 categories',
    () async {
      final old = _Version1Database(NativeDatabase.memory());
      late Uint8List zip;
      try {
        await _populateV1(old);
        zip = await _v1Zip(old);
      } finally {
        await old.close();
      }
      final current = AppDatabase(NativeDatabase.memory());
      addTearDown(current.close);
      await DriftCategoryRepository(current).createCategory('本地旧分类');
      final summary = await BackupService(
        current,
        IoMediaStore(),
      ).restoreZip(zip);
      expect(summary.schemaVersion, 1);
      expect(summary.mistakeCount, 13);
      await _verifyMigratedData(current);
    },
  );
}
