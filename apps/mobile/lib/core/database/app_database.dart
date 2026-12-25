import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    StudyMaterials,
    KnowledgeTags,
    Mistakes,
    MistakeTags,
    Questions,
    QuestionTags,
    ImportBatches,
    PracticeSessions,
    PracticeAttempts,
    Achievements,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  AppDatabase.local()
    : this(
        LazyDatabase(() async {
          final directory = await getApplicationDocumentsDirectory();
          return NativeDatabase.createInBackground(
            File(p.join(directory.path, 'smart_mistake_book.sqlite')),
          );
        }),
      );

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
    onCreate: (migrator) async {
      await migrator.createAll();
      await customStatement('''
        CREATE VIRTUAL TABLE mistakes_fts USING fts5(
          stem, analysis, error_note, chapter_note, tokenize = 'trigram'
        )
      ''');
      const indexNew = '''
        INSERT INTO mistakes_fts(rowid, stem, analysis, error_note, chapter_note)
        SELECT new.rowid, new.stem, new.analysis, new.error_note, new.chapter_note
        WHERE new.deleted_at IS NULL;
      ''';
      await customStatement('''
        CREATE TRIGGER mistakes_fts_insert AFTER INSERT ON mistakes BEGIN
          $indexNew
        END
      ''');
      await customStatement('''
        CREATE TRIGGER mistakes_fts_update AFTER UPDATE OF
          stem, analysis, error_note, chapter_note, deleted_at ON mistakes BEGIN
          DELETE FROM mistakes_fts WHERE rowid = old.rowid;
          $indexNew
        END
      ''');
      await customStatement('''
        CREATE TRIGGER mistakes_fts_delete AFTER DELETE ON mistakes BEGIN
          DELETE FROM mistakes_fts WHERE rowid = old.rowid;
        END
      ''');
      await batch(
        (batch) => batch.insertAll(achievements, [
          AchievementsCompanion.insert(
            code: 'first_review',
            title: '整理第一道错题',
            description: '完成一次错题复习。',
            target: 1,
          ),
          AchievementsCompanion.insert(
            code: 'recall_five',
            title: '温习五张卡片',
            description: '累计完成五次知识点背诵。',
            target: 5,
          ),
          AchievementsCompanion.insert(
            code: 'finish_first_quiz',
            title: '完成一次自测',
            description: '完成一组期末知识点自测。',
            target: 1,
          ),
        ]),
      );
    },
  );
}
