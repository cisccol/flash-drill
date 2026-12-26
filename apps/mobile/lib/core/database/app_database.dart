import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'category_repository.dart';
import 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    UserCategories,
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
    QuestionDecks,
    DeckQuestions,
    DeckExamRecords,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  AppDatabase.local()
    : this(
        driftDatabase(
          name: 'smart_mistake_book',
          web: DriftWebOptions(
            sqlite3Wasm: Uri.parse('sqlite3.wasm'),
            driftWorker: Uri.parse('drift_worker.js'),
          ),
        ),
      );

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (migrator, from, _) async {
      if (from < 2) {
        await transaction(() async {
          await migrator.createTable(userCategories);
          await migrator.createIndex(userCategoriesActiveName);
          // Category moves can place distinct course cards under the same name.
          await customStatement('DROP INDEX knowledge_tags_subject_name');
          await migrator.createIndex(knowledgeTagsSubjectName);
          await DriftCategoryRepository(this).importLegacySubjects();
        });
      }
      if (from < 3) {
        await transaction(() async {
          await migrator.createTable(questionDecks);
          await migrator.createTable(deckQuestions);
          await migrator.createTable(deckExamRecords);
          await migrator.createIndex(deckQuestionsOrder);
          await migrator.createIndex(deckQuestionsWrongBook);
          await migrator.createIndex(deckQuestionsDeckMastered);
        });
      } else if (from < 4) {
        // Upgrades from before v3 create the deck tables with the current schema.
        await transaction(() async {
          await migrator.addColumn(deckQuestions, deckQuestions.isMastered);
          await migrator.createIndex(deckQuestionsDeckMastered);
          await migrator.addColumn(questionDecks, questionDecks.examDate);
        });
      }
    },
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
      await seedDefaultAchievements();
    },
  );

  Future<void> seedDefaultAchievements() async {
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
      ], mode: InsertMode.insertOrIgnore),
    );
  }
}
