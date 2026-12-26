import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show MigrationStrategy, Value;
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_mistake_book/core/database/app_database.dart';
import 'package:smart_mistake_book/core/database/deck_repository.dart';
import 'package:smart_mistake_book/core/import/exam_paper_parser.dart';
import 'package:smart_mistake_book/core/network/gateway_settings.dart';
import 'package:smart_mistake_book/core/storage/backup_service.dart';
import 'package:smart_mistake_book/core/storage/media_store.dart';

class _Version2Database extends AppDatabase {
  _Version2Database(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration {
    final strategy = super.migration;
    return MigrationStrategy(
      onCreate: (migrator) async {
        await strategy.onCreate(migrator);
        await customStatement('DROP TABLE deck_exam_records');
        await customStatement('DROP TABLE deck_questions');
        await customStatement('DROP TABLE question_decks');
      },
      beforeOpen: strategy.beforeOpen,
    );
  }
}

class _RestoreTarget extends AppDatabase {
  _RestoreTarget() : super(NativeDatabase.memory());
}

class _MemoryMedia extends Fake implements MediaStore {
  final files = <String, Uint8List>{};

  @override
  Future<Map<String, Uint8List>> readAllReferenced(
    Iterable<String> paths,
  ) async => {for (final path in paths) path: ?files[path]};

  @override
  Future<void> writeRelative(String relativePath, Uint8List bytes) async {
    files[relativePath] = bytes;
  }
}

class _Preferences extends Fake implements SharedPreferencesAsync {
  final values = <String, String>{};

  @override
  Future<String?> getString(String key) async => values[key];

  @override
  Future<void> setString(String key, String value) async => values[key] = value;
}

const _question = ParsedExamQuestion(
  stem: '一个选择题',
  options: ['甲', '乙'],
  answer: 'A',
);

Future<void> _legacyRows(AppDatabase db) async {
  await db
      .into(db.userCategories)
      .insert(UserCategoriesCompanion.insert(name: '数学'));
  await db
      .into(db.mistakes)
      .insert(
        MistakesCompanion.insert(
          stage: 'junior_high',
          subject: '数学',
          questionType: 'short_answer',
          difficulty: 2,
          stem: '保留的二元方程',
        ),
      );
}

Map<String, dynamic> _zipObject(Archive archive, String name) =>
    jsonDecode(utf8.decode(archive.findFile(name)!.content as List<int>))
        as Map<String, dynamic>;

Uint8List _legacyZip(Archive modern, {int version = 2}) {
  final data = _zipObject(modern, 'data.json');
  final manifest = _zipObject(modern, 'manifest.json')
    ..['schema_version'] = version;
  if (version < 3) {
    for (final key in [
      'question_decks',
      'deck_questions',
      'deck_exam_records',
    ]) {
      data.remove(key);
    }
  } else {
    for (final deck in data['question_decks'] as List) {
      (deck as Map).remove('exam_date');
    }
    for (final question in data['deck_questions'] as List) {
      (question as Map).remove('is_mastered');
    }
  }
  final archive = Archive();
  for (final file in modern.files) {
    if (file.name.startsWith('media/')) archive.addFile(file);
  }
  for (final entry in {'manifest.json': manifest, 'data.json': data}.entries) {
    final bytes = utf8.encode(jsonEncode(entry.value));
    archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'upgrades a v2 SQLite file to v4 with legacy rows and required indexes',
    () async {
      final dir = await Directory.systemTemp.createTemp('deck-v2-test-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/v2.sqlite');
      final old = _Version2Database(NativeDatabase(file));
      await _legacyRows(old);
      expect(
        (await old.customSelect('PRAGMA user_version').getSingle()).read<int>(
          'user_version',
        ),
        2,
      );
      await old.close();

      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final repository = DriftDeckRepository(db);
      expect(await repository.listDecksWithStats(), isEmpty);
      expect(
        (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
          'user_version',
        ),
        4,
      );
      expect((await db.select(db.mistakes).getSingle()).stem, '保留的二元方程');
      expect((await db.select(db.userCategories).getSingle()).name, '数学');
      expect((await db.select(db.achievements).get()).length, 3);

      for (final (name, columns) in [
        ('deck_questions_order', ['deck_id', 'order_index']),
        ('deck_questions_wrong_book', ['in_wrong_book', 'deleted_at']),
        (
          'deck_questions_deck_mastered',
          ['deck_id', 'is_mastered', 'deleted_at'],
        ),
      ]) {
        final rows = await db.customSelect('PRAGMA index_info($name)').get();
        expect(rows.map((row) => row.read<String>('name')), columns);
      }
      final deck = await repository.createDeckWithQuestions(
        title: '升级后题库',
        questions: [_question],
      );
      expect(await repository.listDeckQuestions(deck.id), hasLength(1));
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    },
  );

  test(
    'upgrades a v3 SQLite file with existing deck and question rows',
    () async {
      final dir = await Directory.systemTemp.createTemp('deck-v3-test-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/v3.sqlite');
      final old = AppDatabase(NativeDatabase(file));
      final legacyRepo = DriftDeckRepository(old);
      final deck = await legacyRepo.createDeckWithQuestions(
        title: '旧版题库',
        questions: [_question],
      );
      final question = (await legacyRepo.listDeckQuestions(deck.id)).single;
      await legacyRepo.recordAnswer(
        questionId: question.id,
        userAnswer: 'B',
        isCorrect: false,
      );
      // Recreate the v3 table layout and user_version on disk before reopening.
      await old.customStatement('DROP INDEX deck_questions_deck_mastered');
      await old.customStatement(
        'ALTER TABLE deck_questions DROP COLUMN is_mastered',
      );
      await old.customStatement(
        'ALTER TABLE question_decks DROP COLUMN exam_date',
      );
      await old.customStatement('PRAGMA user_version = 3');
      await old.close();

      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final repo = DriftDeckRepository(db);
      final restored = (await repo.listDeckQuestions(
        deck.id,
        excludeMastered: true,
      )).single;
      expect(restored.id, question.id);
      expect(restored.isMastered, isFalse);
      expect(restored.inWrongBook, isTrue);
      expect(restored.lastUserAnswer, 'B');
      expect((await repo.getDeck(deck.id))!.examDate, isNull);
      final index = await db
          .customSelect('PRAGMA index_info(deck_questions_deck_mastered)')
          .get();
      expect(index.map((row) => row.read<String>('name')), [
        'deck_id',
        'is_mastered',
        'deleted_at',
      ]);
      expect(
        (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
          'user_version',
        ),
        4,
      );
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    },
  );

  group('deck repository', () {
    late AppDatabase db;
    late DriftDeckRepository repository;
    late DateTime now;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      now = DateTime(2026, 12, 26, 12);
      repository = DriftDeckRepository(db, now: () => now);
      addTearDown(db.close);
    });

    Future<(QuestionDeck, List<DeckQuestion>)> createDeck([
      int count = 1,
    ]) async {
      final deck = await repository.createDeckWithQuestions(
        title: '数学',
        questions: List.filled(count, _question),
      );
      return (deck, await repository.listDeckQuestions(deck.id));
    }

    test(
      'tracks mastery independently from exam counts and clears the wrong book',
      () async {
        final deck = await repository.createDeckWithQuestions(
          title: '练习',
          questions: [
            _question,
            _question,
            const ParsedExamQuestion(
              questionType: 'judge',
              stem: '判断命题',
              answer: 'true',
            ),
          ],
        );
        final questions = await repository.listDeckQuestions(deck.id);
        final first = questions.first;
        await repository.recordAnswer(
          questionId: first.id,
          userAnswer: 'B',
          isCorrect: false,
        );
        final before = (await repository.listDecksWithStats()).single;
        expect(before.activeAnsweredCount, 1);
        now = now.add(const Duration(minutes: 1));
        await repository.setQuestionMastered(first.id, true);
        final stats = (await repository.listDecksWithStats()).single;
        expect(stats.totalCount, 3);
        expect(stats.masteredCount, 1);
        expect(stats.activeTotalCount, 2);
        expect(stats.activeAnsweredCount, 0);
        expect(stats.typeCounts, {'single_choice': 2, 'judge': 1});
        expect(stats.activeTypeCounts, {'single_choice': 1, 'judge': 1});
        expect(stats.hasMultipleActiveTypes, isTrue);
        expect(await repository.listWrongBook(), isEmpty);

        final active = await repository.listDeckQuestions(
          deck.id,
          questionType: 'single_choice',
          excludeMastered: true,
        );
        expect(active.map((q) => q.id), [questions[1].id]);
        final all = await repository.listDeckQuestions(
          deck.id,
          questionType: 'single_choice',
          excludeMastered: false,
        );
        expect(all, hasLength(2));
        expect(all.first.isMastered, isTrue);
        expect(all.first.updatedAt, now);
        final missedInExam = await repository.recordAnswer(
          questionId: first.id,
          userAnswer: 'B',
          isCorrect: false,
        );
        expect(missedInExam.question.wrongCount, 2);
        expect(await repository.listWrongBook(), isEmpty);
        await repository.setQuestionMastered(questions[1].id, true);
        final oneType = (await repository.listDecksWithStats()).single;
        expect(oneType.hasMultipleActiveTypes, isFalse);
        expect(oneType.hasMultipleQuestionTypes, isTrue);

        await repository.setQuestionMastered(first.id, false);
        final restored = (await repository.listDecksWithStats()).single;
        expect(restored.activeAnsweredCount, 1);
        expect(restored.activeTotalCount, 2);
        expect(await repository.listWrongBook(), isEmpty);
      },
    );

    test('sets and clears a calendar-only exam date', () async {
      final (deck, _) = await createDeck();
      expect(deck.examDate, isNull);
      await repository.setDeckExamDate(deck.id, DateTime(2027, 3, 14, 23, 50));
      final saved = (await repository.listDecksWithStats()).single.deck;
      expect(saved.examDate?.toUtc(), DateTime.utc(2027, 3, 14));
      await repository.setDeckExamDate(deck.id, null);
      expect((await repository.getDeck(deck.id))!.examDate, isNull);
    });

    test(
      'searches case-insensitive literal substrings across decks and fields',
      () async {
        final a = await repository.createDeckWithQuestions(
          title: '甲题库',
          questions: const [
            ParsedExamQuestion(
              stem: 'Déjà Vu 的读音',
              options: ['百分比 5%_甲', '乙'],
              answer: 'A',
            ),
            ParsedExamQuestion(stem: '删除项 Déjà Vu', answer: 'A'),
          ],
        );
        final b = await repository.createDeckWithQuestions(
          title: '乙题库',
          questions: const [
            ParsedExamQuestion(
              questionType: 'short_answer',
              stem: '解释现象',
              answer: 'Déjà vu',
              analysis: '这是 déjà vu 的解释，另有检索词。',
            ),
          ],
        );
        final deleted = await repository.createDeckWithQuestions(
          title: '已删题库',
          questions: const [ParsedExamQuestion(stem: 'Déjà vu')],
        );
        final aQuestions = await repository.listDeckQuestions(a.id);
        await repository.deleteQuestion(aQuestions.last.id);
        await repository.setQuestionMastered(aQuestions.first.id, true);
        // An active question row must still be skipped under a deleted deck.
        await (db.update(db.questionDecks)
              ..where((table) => table.id.equals(deleted.id)))
            .write(QuestionDecksCompanion(deletedAt: Value(now)));
        final results = await repository.searchAllQuestions('  DÉJÀ VU  ');
        expect(results, hasLength(2));
        expect(
          results.map((result) => result.deckId),
          unorderedEquals([a.id, b.id]),
        );
        expect(
          results.map((result) => result.deckTitle),
          unorderedEquals(['甲题库', '乙题库']),
        );
        expect(
          (await repository.searchAllQuestions('5%_')).single.question.id,
          aQuestions.first.id,
        );
        expect(
          (await repository.searchAllQuestions('检索词')).single.deckId,
          b.id,
        );
        expect(
          await repository.searchAllQuestions('déjà', limit: 1),
          hasLength(1),
        );
        expect(await repository.searchAllQuestions('   '), isEmpty);
        expect(await repository.searchAllQuestions('déjà', limit: 0), isEmpty);
      },
    );

    test(
      'counts active questions by type and filters them in deck order',
      () async {
        final deck = await repository.createDeckWithQuestions(
          title: '混合题库',
          questions: const [
            _question,
            ParsedExamQuestion(
              stem: '多项符合条件',
              options: ['甲', '乙'],
              answer: 'A,B',
            ),
            ParsedExamQuestion(
              questionType: 'judge',
              stem: '判断题干',
              answer: 'true',
            ),
            ParsedExamQuestion(
              questionType: 'fill_blank',
              stem: '填空题干',
              answer: '水',
            ),
            ParsedExamQuestion(
              questionType: 'short_answer',
              stem: '简答题干',
              answer: '说明',
            ),
            _question,
            ParsedExamQuestion(
              questionType: 'judge',
              stem: '删除这题',
              answer: 'false',
            ),
          ],
        );
        final beforeDeletion = await repository.listDeckQuestions(deck.id);
        await repository.deleteQuestion(beforeDeletion.last.id);
        final (singleTypeDeck, _) = await createDeck();
        final stats = {
          for (final item in await repository.listDecksWithStats())
            item.deck.id: item,
        };
        expect(stats[deck.id]!.totalCount, 6);
        expect(stats[deck.id]!.typeCounts, {
          'single_choice': 2,
          'multi_choice': 1,
          'judge': 1,
          'fill_blank': 1,
          'short_answer': 1,
        });
        expect(stats[singleTypeDeck.id]!.typeCounts, {'single_choice': 1});

        for (final (type, expectedOrder) in [
          (null, [0, 1, 2, 3, 4, 5]),
          ('', [0, 1, 2, 3, 4, 5]),
          ('choice', [0, 1, 5]),
          ('single_choice', [0, 5]),
          ('multi_choice', [1]),
          ('judge', [2]),
          ('fill_blank', [3]),
          ('short_answer', [4]),
          ('unknown', <int>[]),
        ]) {
          final questions = await repository.listDeckQuestions(
            deck.id,
            questionType: type,
          );
          expect(
            questions.map((q) => q.orderIndex),
            expectedOrder,
            reason: '$type',
          );
        }
      },
    );

    test('combines review membership, deck, and type filters', () async {
      final deck = await repository.createDeckWithQuestions(
        title: '复习题库',
        questions: const [
          _question,
          ParsedExamQuestion(
            stem: '多项符合条件',
            options: ['甲', '乙'],
            answer: 'A,B',
          ),
          ParsedExamQuestion(
            questionType: 'judge',
            stem: '判断题干',
            answer: 'true',
          ),
          _question,
        ],
      );
      final (_, otherQuestions) = await createDeck();
      final questions = await repository.listDeckQuestions(deck.id);
      for (final question in [...questions.take(3), ...otherQuestions]) {
        await repository.recordAnswer(
          questionId: question.id,
          userAnswer: '错误答案',
          isCorrect: false,
        );
        await repository.toggleFavorite(question.id);
      }
      for (final list in [repository.listWrongBook, repository.listFavorites]) {
        final choices = await list(deckId: deck.id, questionType: 'choice');
        expect(choices.map((q) => q.id), [questions[0].id, questions[1].id]);
        expect((await list(questionType: 'judge')).single.id, questions[2].id);
        expect(await list(deckId: deck.id, questionType: ''), hasLength(3));
        expect(await list(questionType: 'single_choice'), hasLength(2));
      }
    });

    test(
      'batch imports 120 ordered questions and appends more than 1000',
      () async {
        final deck = await repository.createDeckWithQuestions(
          title: '大量题目',
          questions: [
            for (var i = 0; i < 120; i++)
              ParsedExamQuestion(
                stem: '练习 $i (A) 答案：A',
                options: ['A. 甲', 'B. 乙'],
              ),
          ],
        );
        final initial = await repository.watchDeckQuestions(deck.id).first;
        expect(initial.map((q) => q.orderIndex), List.generate(120, (i) => i));
        expect(
          initial.map((q) => q.stem),
          List.generate(120, (i) => '练习 $i (  )'),
        );
        expect(initial.first.answer, 'A');
        expect(jsonDecode(initial.first.optionsJson), ['甲', '乙']);
        await repository.deleteQuestion(initial.last.id);
        expect(
          await repository.appendQuestionsToDeck(
            deck.id,
            List.filled(1050, _question),
          ),
          1050,
        );
        final questions = await repository.listDeckQuestions(deck.id);
        expect(questions.length, 1169);
        expect(questions[119].orderIndex, 120);
        expect(questions.last.orderIndex, 1169);
        expect((await repository.listDecksWithStats()).single.totalCount, 1169);
      },
    );

    test(
      'rolls back deck creation and append if any question is invalid',
      () async {
        const invalid = ParsedExamQuestion(stem: '答案：A');
        await expectLater(
          repository.createDeckWithQuestions(
            title: '失败题库',
            questions: [_question, invalid],
          ),
          throwsArgumentError,
        );
        expect(await repository.listDecksWithStats(), isEmpty);
        final (deck, _) = await createDeck();
        await expectLater(
          repository.appendQuestionsToDeck(deck.id, [_question, invalid]),
          throwsArgumentError,
        );
        expect(await repository.listDeckQuestions(deck.id), hasLength(1));
      },
    );

    test('records concurrent answers and slays after one correct attempt by default', () async {
      final (deck, questions) = await createDeck();
      final id = questions.single.id;
      final wrong = await Future.wait([
        repository.recordAnswer(
          questionId: id,
          userAnswer: 'B',
          isCorrect: false,
        ),
        repository.recordAnswer(
          questionId: id,
          userAnswer: 'C',
          isCorrect: false,
        ),
      ]);
      expect(wrong.map((r) => r.question.attemptCount), [1, 2]);
      final wrongBook = await repository.watchWrongBook(deckId: deck.id).first;
      expect(wrongBook.single.wrongCount, 2);
      expect(wrongBook.single.lastOutcome, 'wrong');
      expect(wrongBook.single.lastUserAnswer, 'C');
      final correct = await repository.recordAnswer(
        questionId: id,
        userAnswer: 'A',
        isCorrect: true,
      );
      expect(correct.slayed, isTrue);
      expect(correct.question.inWrongBook, isFalse);
      expect(correct.question.consecutiveCorrect, 1);
      expect(correct.question.correctCount, 1);
      expect(correct.question.attemptCount, 3);
      expect(correct.question.lastAnsweredAt!.isAtSameMomentAs(now), isTrue);
      expect(correct.question.lastOutcome, 'correct');
      expect(await repository.listWrongBook(), isEmpty);
    });

    test('threshold two requires consecutive correct answers and updates the wrong-book ordering', () async {
      final (deck, questions) = await createDeck(3);
      final [first, second, third] = questions;
      Future<AnswerRecordResult> answer(DeckQuestion q, bool correct) {
        now = now.add(const Duration(seconds: 1));
        return repository.recordAnswer(
          questionId: q.id,
          userAnswer: correct ? 'A' : 'B',
          isCorrect: correct,
          slayThreshold: 2,
        );
      }

      await answer(first, false);
      await answer(first, false);
      await answer(second, false);
      await answer(third, false);
      expect(
        (await repository.listWrongBook(deckId: deck.id)).map((q) => q.id),
        [first.id, third.id, second.id],
      );
      expect((await answer(first, true)).slayed, isFalse);
      expect((await answer(first, false)).question.consecutiveCorrect, 0);
      expect((await answer(first, true)).question.inWrongBook, isTrue);
      final slayed = await answer(first, true);
      expect(slayed.slayed, isTrue);
      expect(slayed.question.inWrongBook, isFalse);
      expect(slayed.question.consecutiveCorrect, 2);
      await repository.removeFromWrongBook(second.id);
      expect((await repository.listWrongBook()).single.id, third.id);
    });

    test(
      'watches deck stats and favorites, edits questions and resets progress',
      () async {
        final (deck, questions) = await createDeck(2);
        final id = questions.first.id;
        final stats = StreamIterator(repository.watchDecksWithStats());
        addTearDown(stats.cancel);
        expect(await stats.moveNext(), isTrue);
        expect(stats.current.single.answeredCount, 0);
        final favorites = StreamIterator(
          repository.watchFavorites(deckId: deck.id),
        );
        addTearDown(favorites.cancel);
        expect(await favorites.moveNext(), isTrue);
        expect(favorites.current, isEmpty);
        await repository.toggleFavorite(id);
        expect(await favorites.moveNext(), isTrue);
        expect(favorites.current.single.id, id);
        expect((await repository.listFavorites()).single.id, id);
        expect(await stats.moveNext(), isTrue);
        expect(stats.current.single.favoriteCount, 1);

        await repository.recordAnswer(
          questionId: id,
          userAnswer: 'B',
          isCorrect: false,
        );
        await repository.recordAnswer(
          questionId: questions.last.id,
          userAnswer: 'A',
          isCorrect: true,
        );
        final progress = (await repository.listDecksWithStats()).single;
        expect(
          [
            progress.answeredCount,
            progress.correctCount,
            progress.wrongBookCount,
          ],
          [2, 1, 1],
        );
        await repository.renameDeck(deck.id, '新名称');
        await repository.updateDeckCategory(deck.id, '新分类');
        await repository.updateLastPosition(deck.id, 1);
        await repository.updateQuestion(
          id,
          const DeckQuestionsCompanion(
            stem: Value('新题干（ B ）'),
            answer: Value('b'),
            optionsJson: Value('["A. 甲","B. 乙"]'),
          ),
        );
        final edited = (await repository.listDeckQuestions(deck.id)).first;
        expect(edited.stem, '新题干(  )');
        expect(edited.answer, 'B');
        expect(jsonDecode(edited.optionsJson), ['甲', '乙']);
        final updatedDeck = (await repository.getDeck(deck.id))!;
        expect(
          [updatedDeck.title, updatedDeck.category, updatedDeck.lastPosition],
          ['新名称', '新分类', 1],
        );

        await repository.resetDeckProgress(deck.id);
        final reset = (await repository.listDeckQuestions(deck.id)).first;
        expect(
          [reset.attemptCount, reset.correctCount, reset.consecutiveCorrect],
          [0, 0, 0],
        );
        expect(
          [reset.lastOutcome, reset.lastUserAnswer, reset.lastAnsweredAt],
          [null, null, null],
        );
        expect(reset.isFavorite, isTrue);
        expect(reset.inWrongBook, isTrue);
        expect(reset.wrongCount, 1);
        expect((await repository.getDeck(deck.id))!.lastPosition, 0);
        expect((await repository.watchOverallStats().first).todayAnswered, 0);
        await repository.resetDeckProgress(deck.id, clearWrongBook: true);
        expect(await repository.listWrongBook(), isEmpty);
        expect(
          (await repository.listDeckQuestions(deck.id)).first.wrongCount,
          0,
        );
      },
    );

    test(
      'counts attempts across local days and retains activity on earlier days',
      () async {
        final (deck, questions) = await createDeck(2);
        now = DateTime(2026, 12, 24, 18);
        final id = questions.first.id;
        await repository.recordAnswer(
          questionId: id,
          userAnswer: 'A',
          isCorrect: true,
        );
        now = DateTime(2026, 12, 25, 9);
        await repository.recordAnswer(
          questionId: id,
          userAnswer: 'A',
          isCorrect: true,
        );
        await repository.recordAnswer(
          questionId: id,
          userAnswer: 'A',
          isCorrect: true,
        );
        now = DateTime(2026, 12, 26, 7);
        await repository.recordAnswer(
          questionId: id,
          userAnswer: 'B',
          isCorrect: false,
        );
        await repository.toggleFavorite(questions.last.id);
        final stats = await repository.watchOverallStats().first;
        expect(stats.totalAnswered, 4);
        expect(stats.totalCorrect, 3);
        expect(stats.accuracy, .75);
        expect(stats.wrongBookCount, 1);
        expect(stats.favoriteCount, 1);
        expect(stats.streakDays, 3);
        expect(stats.todayAnswered, 1);
        expect(stats.last7DaysCounts, [0, 0, 0, 0, 1, 2, 1]);
        now = DateTime(2026, 12, 27, 7);
        expect((await repository.watchOverallStats().first).streakDays, 3);
        now = DateTime(2026, 12, 28, 7);
        expect((await repository.watchOverallStats().first).streakDays, 0);
        await repository.deleteDeck(deck.id);
        expect((await repository.watchOverallStats().first).totalAnswered, 0);
      },
    );

    test('lists exam records newest-first and soft deletes a deck and all children', () async {
      final (deck, questions) = await createDeck(2);
      Future<DeckExamRecord> record(int duration) => repository.saveExamRecord(
        deckId: deck.id,
        totalCount: 2,
        correctCount: 1,
        wrongCount: 1,
        durationSec: duration,
        wrongQuestionIds: [questions.last.id],
      );
      final first = await record(61);
      now = now.add(const Duration(seconds: 1));
      final second = await record(92);
      expect(jsonDecode(first.wrongQuestionIdsJson), [questions.last.id]);
      expect(
        (await repository.watchExamRecords(deckId: deck.id).first).map(
          (r) => r.id,
        ),
        [second.id, first.id],
      );
      await repository.deleteDeck(deck.id);
      expect(await repository.getDeck(deck.id), isNull);
      expect(await repository.listDeckQuestions(deck.id), isEmpty);
      expect(await repository.watchExamRecords().first, isEmpty);
      expect(
        (await db.select(db.deckQuestions).get()).every(
          (q) => q.deletedAt != null,
        ),
        isTrue,
      );
      expect(
        (await db.select(db.deckExamRecords).get()).every(
          (r) => r.deletedAt != null,
        ),
        isTrue,
      );
      await expectLater(record(0), throwsStateError);
      await expectLater(
        repository.appendQuestionsToDeck(deck.id, [_question]),
        throwsStateError,
      );
    });

    test('round-trips v4 backup and figures, excludes credentials, and restores v3/v2 ZIPs', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final settings = PluginGatewaySettingsStore(preferences: _Preferences());
      const secret = 'a-unique-test-api-key-which-must-stay-private';
      await settings.save(
        const GatewaySettings(
          mode: AiConnectionMode.directApi,
          providerId: 'openai',
          directApiKey: secret,
          directBaseUrl: 'https://api.openai.com/v1',
          directTextModel: 'gpt-5',
        ),
      );
      expect((await settings.load()).directApiKey, secret);
      await _legacyRows(db);
      final (deck, questions) = await createDeck();
      final id = questions.single.id;
      const figure = 'media/decks/figure.png';
      final media = _MemoryMedia()
        ..files[figure] = Uint8List.fromList([1, 2, 3]);
      await repository.updateQuestion(
        id,
        const DeckQuestionsCompanion(figureImagePath: Value(figure)),
      );
      await repository.recordAnswer(
        questionId: id,
        userAnswer: 'B',
        isCorrect: false,
      );
      await repository.saveExamRecord(
        deckId: deck.id,
        totalCount: 1,
        correctCount: 0,
        wrongCount: 1,
        durationSec: 12,
        wrongQuestionIds: [id],
      );

      await repository.setQuestionMastered(id, true);
      await repository.setDeckExamDate(deck.id, DateTime(2027, 1, 8));
      final (zip, exported) = await BackupService(db, media).exportZip();
      expect(exported.schemaVersion, 4);
      expect(exported.mediaCount, 1);
      final archive = ZipDecoder().decodeBytes(zip);
      expect(archive.files.map((f) => f.name), [
        'manifest.json',
        'data.json',
        figure,
      ]);
      for (final file in archive.files) {
        final contents = utf8.decode(file.content as List<int>);
        expect(contents, isNot(contains(secret)));
        expect(contents, isNot(contains('direct_api_key')));
      }
      expect(
        _zipObject(archive, 'data.json').keys,
        containsAll(['question_decks', 'deck_questions', 'deck_exam_records']),
      );

      expect(
        (_zipObject(archive, 'data.json')['deck_questions'] as List)
            .single['is_mastered'],
        isTrue,
      );
      expect(
        (_zipObject(archive, 'data.json')['question_decks'] as List)
            .single['exam_date'],
        isNotNull,
      );

      final target = _RestoreTarget();
      addTearDown(target.close);
      final targetRepository = DriftDeckRepository(target, now: () => now);
      final targetMedia = _MemoryMedia();
      final backups = BackupService(target, targetMedia);
      final restored = await backups.restoreZip(zip);
      expect(restored.schemaVersion, 4);
      expect(
        (await targetRepository.getDeck(deck.id))!.examDate?.toUtc(),
        DateTime.utc(2027, 1, 8),
      );
      final restoredQuestion = (await targetRepository.listDeckQuestions(
        deck.id,
      )).single;
      expect(restoredQuestion.id, id);
      expect(restoredQuestion.isMastered, isTrue);
      expect(await targetRepository.listWrongBook(), isEmpty);
      expect(
        (await targetRepository.watchExamRecords().first).single.durationSec,
        12,
      );
      expect(
        (await targetRepository.watchOverallStats().first).todayAnswered,
        1,
      );
      expect(targetMedia.files[figure], [1, 2, 3]);
      expect(
        await target.customSelect('PRAGMA foreign_key_check').get(),
        isEmpty,
      );

      final legacyV3 = await backups.restoreZip(
        _legacyZip(archive, version: 3),
      );
      expect(legacyV3.schemaVersion, 3);
      expect((await targetRepository.getDeck(deck.id))!.examDate, isNull);
      final legacyQuestion = (await targetRepository.listDeckQuestions(deck.id))
          .single;
      expect(legacyQuestion.id, id);
      expect(legacyQuestion.isMastered, isFalse);
      expect(legacyQuestion.attemptCount, 1);
      expect(legacyQuestion.lastUserAnswer, 'B');
      expect(targetMedia.files[figure], [1, 2, 3]);

      final legacy = await backups.restoreZip(_legacyZip(archive));
      expect(legacy.schemaVersion, 2);
      expect(await targetRepository.listDecksWithStats(), isEmpty);
      expect(await target.select(target.deckQuestions).get(), isEmpty);
      expect(await targetRepository.watchExamRecords().first, isEmpty);
      expect(
        (await target.select(target.mistakes).getSingle()).stem,
        '保留的二元方程',
      );
      expect(
        (await target.select(target.userCategories).getSingle()).name,
        '数学',
      );
    });
  });
}
