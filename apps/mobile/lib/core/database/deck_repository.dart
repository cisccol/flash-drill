import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../import/exam_paper_parser.dart';
import 'app_database.dart';
import 'repository_support.dart';

class DeckWithStats {
  const DeckWithStats({
    required this.deck,
    required this.totalCount,
    required this.answeredCount,
    required this.correctCount,
    required this.wrongBookCount,
    required this.favoriteCount,
    this.typeCounts = const {},
    this.masteredCount = 0,
    this.activeAnsweredCount = 0,
    this.activeTypeCounts = const {},
  });

  final QuestionDeck deck;
  final int totalCount;
  final int answeredCount;

  /// Number of questions whose latest answer was correct.
  final int correctCount;
  final int wrongBookCount;
  final int favoriteCount;
  final Map<String, int> typeCounts;
  final int masteredCount;
  final int activeAnsweredCount;
  final Map<String, int> activeTypeCounts;

  int get activeTotalCount => totalCount - masteredCount;

  bool get hasMultipleActiveTypes =>
      activeTypeCounts.values.where((count) => count > 0).length >= 2;

  bool get hasMultipleQuestionTypes =>
      typeCounts.values.where((count) => count > 0).length >= 2;
}

class DeckQuestionSearchHit {
  const DeckQuestionSearchHit({
    required this.deckId,
    required this.deckTitle,
    required this.question,
  });

  final String deckId;
  final String deckTitle;
  final DeckQuestion question;
}

class OverallBrushStats {
  const OverallBrushStats({
    required this.totalAnswered,
    required this.totalCorrect,
    required this.accuracy,
    required this.wrongBookCount,
    required this.favoriteCount,
    required this.streakDays,
    required this.todayAnswered,
    required this.last7DaysCounts,
  });

  final int totalAnswered;
  final int totalCorrect;

  /// Ratio of correct answers to attempts, in the range 0 to 1.
  final double accuracy;
  final int wrongBookCount;
  final int favoriteCount;
  final int streakDays;
  final int todayAnswered;
  final List<int> last7DaysCounts;
}

class AnswerRecordResult {
  const AnswerRecordResult({required this.question, required this.slayed});

  final DeckQuestion question;
  final bool slayed;
}

abstract interface class DeckRepository {
  Stream<List<DeckWithStats>> watchDecksWithStats();
  Future<List<DeckWithStats>> listDecksWithStats();
  Future<QuestionDeck?> getDeck(String deckId);
  Stream<List<DeckQuestion>> watchDeckQuestions(String deckId);
  Future<List<DeckQuestion>> listDeckQuestions(
    String deckId, {
    String? questionType,
    bool excludeMastered = false,
  });
  Future<void> setQuestionMastered(String questionId, bool mastered);
  Future<void> setDeckExamDate(String deckId, DateTime? examDate);
  Future<List<DeckQuestionSearchHit>> searchAllQuestions(
    String query, {
    int limit = 60,
  });
  Stream<List<DeckQuestion>> watchWrongBook({String? deckId});
  Future<List<DeckQuestion>> listWrongBook({
    String? deckId,
    String? questionType,
  });
  Stream<List<DeckQuestion>> watchFavorites({String? deckId});
  Future<List<DeckQuestion>> listFavorites({
    String? deckId,
    String? questionType,
  });
  Future<QuestionDeck> createDeckWithQuestions({
    required String title,
    String category = '默认题库',
    required List<ParsedExamQuestion> questions,
  });
  Future<int> appendQuestionsToDeck(
    String deckId,
    List<ParsedExamQuestion> questions,
  );
  Future<void> renameDeck(String deckId, String newTitle);
  Future<void> updateDeckCategory(String deckId, String category);
  Future<void> updateLastPosition(String deckId, int position);
  Future<void> resetDeckProgress(String deckId, {bool clearWrongBook = false});
  Future<void> deleteDeck(String deckId);
  Future<AnswerRecordResult> recordAnswer({
    required String questionId,
    required String userAnswer,
    required bool isCorrect,
    int slayThreshold = 1,
  });
  Future<void> toggleFavorite(String questionId);
  Future<void> removeFromWrongBook(String questionId);
  Future<void> updateQuestion(
    String questionId,
    DeckQuestionsCompanion changes,
  );
  Future<void> deleteQuestion(String questionId);
  Future<DeckExamRecord> saveExamRecord({
    required String deckId,
    required int totalCount,
    required int correctCount,
    required int wrongCount,
    required int durationSec,
    required List<String> wrongQuestionIds,
  });
  Stream<List<DeckExamRecord>> watchExamRecords({String? deckId});
  Stream<OverallBrushStats> watchOverallStats();
}

class DriftDeckRepository implements DeckRepository {
  DriftDeckRepository(
    this.db, {
    DateTime Function()? now,
    ExamPaperParser? parser,
  }) : _now = now ?? DateTime.now,
       _parser = parser ?? const ExamPaperParser();

  final AppDatabase db;
  final DateTime Function() _now;
  final ExamPaperParser _parser;

  static const _questionTypes = [
    'single_choice',
    'multi_choice',
    'judge',
    'fill_blank',
    'short_answer',
  ];

  Map<String, int> _typeCounts(QueryRow row, {String prefix = ''}) => {
    for (final type in _questionTypes)
      if (row.read<int>('$prefix$type') case final count when count > 0)
        type: count,
  };

  Selectable<DeckWithStats> _decksWithStats() {
    final typeColumns = [
      for (final type in _questionTypes) ...[
        "count(CASE WHEN q.question_type = '$type' THEN 1 END) AS $type",
        "count(CASE WHEN q.question_type = '$type' AND NOT q.is_mastered "
            "THEN 1 END) AS active_$type",
      ],
    ].join(', ');
    return db
        .customSelect(
          """
      SELECT d.*,
        count(q.id) AS total_count,
        count(CASE WHEN q.attempt_count > 0 THEN 1 END) AS answered_count,
        count(CASE WHEN q.last_outcome = 'correct' THEN 1 END) AS correct_count,
        count(CASE WHEN q.in_wrong_book THEN 1 END) AS wrong_book_count,
        count(CASE WHEN q.is_favorite THEN 1 END) AS favorite_count,
        count(CASE WHEN q.is_mastered THEN 1 END) AS mastered_count,
        count(CASE WHEN NOT q.is_mastered AND q.attempt_count > 0
          THEN 1 END) AS active_answered_count,
        $typeColumns
      FROM question_decks d
      LEFT JOIN deck_questions q ON d.id = q.deck_id AND q.deleted_at IS NULL
      WHERE d.deleted_at IS NULL
      GROUP BY d.id
      ORDER BY d.sort_order, d.created_at, d.id
      """,
          readsFrom: {db.questionDecks, db.deckQuestions},
        )
        .map(
          (row) => DeckWithStats(
            deck: db.questionDecks.map(row.data),
            totalCount: row.read<int>('total_count'),
            answeredCount: row.read<int>('answered_count'),
            correctCount: row.read<int>('correct_count'),
            wrongBookCount: row.read<int>('wrong_book_count'),
            favoriteCount: row.read<int>('favorite_count'),
            masteredCount: row.read<int>('mastered_count'),
            activeAnsweredCount: row.read<int>('active_answered_count'),
            typeCounts: _typeCounts(row),
            activeTypeCounts: _typeCounts(row, prefix: 'active_'),
          ),
        );
  }

  @override
  Stream<List<DeckWithStats>> watchDecksWithStats() =>
      _decksWithStats().watch();

  @override
  Future<List<DeckWithStats>> listDecksWithStats() => _decksWithStats().get();

  @override
  Future<QuestionDeck?> getDeck(String deckId) =>
      (db.select(db.questionDecks)
            ..where((d) => d.id.equals(deckId) & d.deletedAt.isNull()))
          .getSingleOrNull();

  Future<void> _requireDeck(String deckId) async {
    if (await getDeck(deckId) == null) throw StateError('题库不存在或已删除。');
  }

  SimpleSelectStatement<$DeckQuestionsTable, DeckQuestion> _questions({
    String? deckId,
    String? questionType,
    bool wrong = false,
    bool favorite = false,
    bool excludeMastered = false,
  }) {
    return db.select(db.deckQuestions)
      ..where(
        (q) => Expression.and([
          q.deletedAt.isNull(),
          if (deckId != null) q.deckId.equals(deckId),
          if (wrong) q.inWrongBook.equals(true),
          if (favorite) q.isFavorite.equals(true),
          if (excludeMastered) q.isMastered.equals(false),
          if (questionType == 'choice')
            q.questionType.isIn(['single_choice', 'multi_choice'])
          else if (questionType != null && questionType.isNotEmpty)
            q.questionType.equals(questionType),
        ]),
      )
      ..orderBy([
        if (wrong) (q) => OrderingTerm.desc(q.wrongCount),
        if (wrong) (q) => OrderingTerm.desc(q.lastAnsweredAt),
        (q) => OrderingTerm.asc(q.orderIndex),
        (q) => OrderingTerm.asc(q.id),
      ]);
  }

  @override
  Stream<List<DeckQuestion>> watchDeckQuestions(String deckId) =>
      _questions(deckId: deckId).watch();

  @override
  Future<List<DeckQuestion>> listDeckQuestions(
    String deckId, {
    String? questionType,
    bool excludeMastered = false,
  }) => _questions(
    deckId: deckId,
    questionType: questionType,
    excludeMastered: excludeMastered,
  ).get();

  @override
  Future<List<DeckQuestionSearchHit>> searchAllQuestions(
    String query, {
    int limit = 60,
  }) async {
    final term = query.trim().toLowerCase();
    if (term.isEmpty || limit <= 0) return const [];

    final q = db.deckQuestions;
    final d = db.questionDecks;
    const pageSize = 128;
    final hits = <DeckQuestionSearchHit>[];
    String? afterId;
    // SQLite's built-in case folding only covers ASCII. Match Unicode in Dart
    // and page by ID so a broad search can stop as soon as it has enough hits.
    while (hits.length < limit) {
      final rows =
          await (db.select(q).join([
                  innerJoin(d, d.id.equalsExp(q.deckId), useColumns: false),
                ])
                ..addColumns([d.title])
                ..where(
                  q.deletedAt.isNull() &
                      d.deletedAt.isNull() &
                      (afterId == null
                          ? const Constant(true)
                          : q.id.isBiggerThanValue(afterId)),
                )
                ..orderBy([OrderingTerm.asc(q.id)])
                ..limit(pageSize))
              .get();
      for (final row in rows) {
        final question = row.readTable(q);
        if ([
          question.stem,
          question.optionsJson,
          question.answer,
          question.analysis,
        ].any((value) => value.toLowerCase().contains(term))) {
          hits.add(
            DeckQuestionSearchHit(
              deckId: question.deckId,
              deckTitle: row.read(d.title)!,
              question: question,
            ),
          );
          if (hits.length == limit) return hits;
        }
      }
      if (rows.length < pageSize) break;
      afterId = rows.last.readTable(q).id;
    }
    return hits;
  }

  @override
  Stream<List<DeckQuestion>> watchWrongBook({String? deckId}) =>
      _questions(deckId: deckId, wrong: true).watch();

  @override
  Future<List<DeckQuestion>> listWrongBook({
    String? deckId,
    String? questionType,
  }) =>
      _questions(deckId: deckId, questionType: questionType, wrong: true).get();

  @override
  Stream<List<DeckQuestion>> watchFavorites({String? deckId}) =>
      _questions(deckId: deckId, favorite: true).watch();

  @override
  Future<List<DeckQuestion>> listFavorites({
    String? deckId,
    String? questionType,
  }) => _questions(
    deckId: deckId,
    questionType: questionType,
    favorite: true,
  ).get();

  @override
  Future<QuestionDeck> createDeckWithQuestions({
    required String title,
    String category = '默认题库',
    required List<ParsedExamQuestion> questions,
  }) {
    return db.transaction(() async {
      final sort = db.questionDecks.sortOrder.max();
      final last =
          await (db.selectOnly(db.questionDecks)
                ..addColumns([sort])
                ..where(db.questionDecks.deletedAt.isNull()))
              .getSingle();
      final deck = await db
          .into(db.questionDecks)
          .insertReturning(
            QuestionDecksCompanion.insert(
              title: _title(title),
              category: Value(_category(category)),
              sortOrder: Value((last.read(sort) ?? -1) + 1),
            ),
          );
      await _insertQuestions(deck.id, questions, 0);
      return deck;
    });
  }

  @override
  Future<int> appendQuestionsToDeck(
    String deckId,
    List<ParsedExamQuestion> questions,
  ) {
    return db.transaction(() async {
      await _requireDeck(deckId);
      final table = db.deckQuestions;
      final maxOrder = table.orderIndex.max();
      final last =
          await (db.selectOnly(table)
                ..addColumns([maxOrder])
                ..where(table.deckId.equals(deckId)))
              .getSingle();
      await _insertQuestions(
        deckId,
        questions,
        (last.read(maxOrder) ?? -1) + 1,
      );
      return questions.length;
    });
  }

  Future<void> _insertQuestions(
    String deckId,
    List<ParsedExamQuestion> questions,
    int start,
  ) {
    return db.batch((batch) {
      batch.insertAll(db.deckQuestions, [
        for (final (index, input) in questions.indexed)
          _newQuestion(deckId, start + index, _parser.normalizeQuestion(input)),
      ]);
    });
  }

  DeckQuestionsCompanion _newQuestion(
    String deckId,
    int index,
    ParsedExamQuestion question,
  ) {
    return DeckQuestionsCompanion.insert(
      deckId: deckId,
      orderIndex: Value(index),
      questionType: Value(question.questionType),
      stem: _stem(question.stem),
      optionsJson: Value(jsonEncode(question.options)),
      answer: Value(question.answer),
      analysis: Value(question.analysis),
      sectionTitle: Value(question.sectionTitle),
    );
  }

  UpdateStatement<$QuestionDecksTable, QuestionDeck> _updateDeck(String id) =>
      db.update(db.questionDecks)
        ..where((d) => d.id.equals(id) & d.deletedAt.isNull());

  UpdateStatement<$DeckQuestionsTable, DeckQuestion> _updateQuestion(
    String id,
  ) =>
      db.update(db.deckQuestions)
        ..where((q) => q.id.equals(id) & q.deletedAt.isNull());

  UpdateStatement<$DeckQuestionsTable, DeckQuestion> _updateDeckQuestions(
    String id,
  ) =>
      db.update(db.deckQuestions)
        ..where((q) => q.deckId.equals(id) & q.deletedAt.isNull());

  @override
  Future<void> renameDeck(String deckId, String newTitle) => _updateDeck(deckId)
      .write(
        QuestionDecksCompanion(
          title: Value(_title(newTitle)),
          updatedAt: Value(_now()),
        ),
      );

  @override
  Future<void> updateDeckCategory(String deckId, String category) =>
      _updateDeck(deckId).write(
        QuestionDecksCompanion(
          category: Value(_category(category)),
          updatedAt: Value(_now()),
        ),
      );

  @override
  Future<void> setDeckExamDate(String deckId, DateTime? examDate) =>
      _updateDeck(deckId).write(
        QuestionDecksCompanion(
          examDate: Value(
            examDate == null
                ? null
                : DateTime.utc(examDate.year, examDate.month, examDate.day),
          ),
          updatedAt: Value(_now()),
        ),
      );

  @override
  Future<void> setQuestionMastered(String questionId, bool mastered) =>
      _updateQuestion(questionId).write(
        DeckQuestionsCompanion(
          isMastered: Value(mastered),
          inWrongBook: mastered ? const Value(false) : const Value.absent(),
          updatedAt: Value(_now()),
        ),
      );

  @override
  Future<void> updateLastPosition(String deckId, int position) {
    RangeError.checkNotNegative(position, 'position');
    return _updateDeck(deckId).write(
      QuestionDecksCompanion(
        lastPosition: Value(position),
        updatedAt: Value(_now()),
      ),
    );
  }

  @override
  Future<void> resetDeckProgress(String deckId, {bool clearWrongBook = false}) {
    return db.transaction(() async {
      final now = _now();
      await _updateDeck(deckId).write(
        QuestionDecksCompanion(
          lastPosition: const Value(0),
          updatedAt: Value(now),
        ),
      );
      await _updateDeckQuestions(deckId).write(
        DeckQuestionsCompanion(
          attemptCount: const Value(0),
          correctCount: const Value(0),
          wrongCount: clearWrongBook ? const Value(0) : const Value.absent(),
          consecutiveCorrect: const Value(0),
          inWrongBook: clearWrongBook
              ? const Value(false)
              : const Value.absent(),
          lastUserAnswer: const Value(null),
          lastOutcome: const Value(null),
          lastAnsweredAt: const Value(null),
          dailyAttemptsJson: const Value('{}'),
          updatedAt: Value(now),
        ),
      );
    });
  }

  @override
  Future<void> deleteDeck(String deckId) {
    return db.transaction(() async {
      final now = _now();
      await _updateDeck(deckId).write(
        QuestionDecksCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
      await _updateDeckQuestions(deckId).write(
        DeckQuestionsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
      await (db.update(
        db.deckExamRecords,
      )..where((r) => r.deckId.equals(deckId) & r.deletedAt.isNull())).write(
        DeckExamRecordsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
      );
    });
  }

  Future<DeckQuestion> _requireQuestion(String id) async {
    final row = await (db.select(
      db.deckQuestions,
    )..where((q) => q.id.equals(id) & q.deletedAt.isNull())).getSingleOrNull();
    return row ?? (throw StateError('题目不存在或已删除。'));
  }

  @override
  Future<AnswerRecordResult> recordAnswer({
    required String questionId,
    required String userAnswer,
    required bool isCorrect,
    int slayThreshold = 1,
  }) {
    if (slayThreshold < 1) {
      throw ArgumentError.value(slayThreshold, 'slayThreshold');
    }
    return db.transaction(() async {
      final previous = await _requireQuestion(questionId);
      final now = _now();
      final date = _calendarDate(now);
      final dailyAttempts = _dailyAttempts(previous.dailyAttemptsJson);
      dailyAttempts.update(
        _dateKey(date),
        (count) => count + 1,
        ifAbsent: () => 1,
      );
      final consecutive = isCorrect ? previous.consecutiveCorrect + 1 : 0;
      final slayed =
          previous.inWrongBook && isCorrect && consecutive >= slayThreshold;
      final rows = await _updateQuestion(questionId).writeReturning(
        DeckQuestionsCompanion(
          attemptCount: Value(previous.attemptCount + 1),
          correctCount: Value(previous.correctCount + (isCorrect ? 1 : 0)),
          wrongCount: Value(previous.wrongCount + (isCorrect ? 0 : 1)),
          consecutiveCorrect: Value(consecutive),
          inWrongBook: Value(
            !previous.isMastered &&
                (!isCorrect || (previous.inWrongBook && !slayed)),
          ),
          lastUserAnswer: Value(userAnswer),
          lastOutcome: Value(isCorrect ? 'correct' : 'wrong'),
          lastAnsweredAt: Value(now),
          updatedAt: Value(now),
          dailyAttemptsJson: Value(jsonEncode(dailyAttempts)),
        ),
      );
      return AnswerRecordResult(question: rows.single, slayed: slayed);
    });
  }

  @override
  Future<void> toggleFavorite(String questionId) => db.transaction(() async {
    final previous = await _requireQuestion(questionId);
    await _updateQuestion(questionId).write(
      DeckQuestionsCompanion(
        isFavorite: Value(!previous.isFavorite),
        updatedAt: Value(_now()),
      ),
    );
  });

  @override
  Future<void> removeFromWrongBook(String questionId) =>
      _updateQuestion(questionId).write(
        DeckQuestionsCompanion(
          inWrongBook: const Value(false),
          consecutiveCorrect: const Value(0),
          updatedAt: Value(_now()),
        ),
      );

  @override
  Future<void> updateQuestion(
    String questionId,
    DeckQuestionsCompanion changes,
  ) {
    if (changes.id.present ||
        changes.deckId.present ||
        changes.createdAt.present ||
        changes.deletedAt.present) {
      throw ArgumentError('题目编号、所属题库和创建或删除时间不能通过此操作修改。');
    }
    if (changes.figureImagePath.present) {
      validateMediaPath(changes.figureImagePath.value);
    }
    return db.transaction(() async {
      final previous = await _requireQuestion(questionId);
      var updated = changes.copyWith(updatedAt: Value(_now()));
      if (changes.stem.present ||
          changes.optionsJson.present ||
          changes.answer.present ||
          changes.analysis.present ||
          changes.questionType.present ||
          changes.sectionTitle.present) {
        final question = _parser.normalizeQuestion(
          ParsedExamQuestion(
            stem: changes.stem.present ? changes.stem.value : previous.stem,
            options: (jsonDecode(
              changes.optionsJson.present
                  ? changes.optionsJson.value
                  : previous.optionsJson,
            ) as List).cast<String>(),
            answer: changes.answer.present
                ? changes.answer.value
                : previous.answer,
            analysis: changes.analysis.present
                ? changes.analysis.value
                : previous.analysis,
            questionType: changes.questionType.present
                ? changes.questionType.value
                : previous.questionType,
            sectionTitle: changes.sectionTitle.present
                ? changes.sectionTitle.value
                : previous.sectionTitle,
          ),
        );
        updated = updated.copyWith(
          stem: Value(_stem(question.stem)),
          optionsJson: Value(jsonEncode(question.options)),
          answer: Value(question.answer),
          analysis: Value(question.analysis),
          questionType: Value(question.questionType),
          sectionTitle: Value(question.sectionTitle),
        );
      }
      await _updateQuestion(questionId).write(updated);
    });
  }

  @override
  Future<void> deleteQuestion(String questionId) {
    final now = _now();
    return _updateQuestion(questionId).write(
      DeckQuestionsCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  }

  @override
  Future<DeckExamRecord> saveExamRecord({
    required String deckId,
    required int totalCount,
    required int correctCount,
    required int wrongCount,
    required int durationSec,
    required List<String> wrongQuestionIds,
  }) {
    return db.transaction(() async {
      await _requireDeck(deckId);
      return db
          .into(db.deckExamRecords)
          .insertReturning(
            DeckExamRecordsCompanion.insert(
              deckId: deckId,
              totalCount: totalCount,
              correctCount: correctCount,
              wrongCount: wrongCount,
              durationSec: Value(durationSec),
              wrongQuestionIdsJson: Value(jsonEncode(wrongQuestionIds)),
              createdAt: Value(_now()),
              updatedAt: Value(_now()),
            ),
          );
    });
  }

  @override
  Stream<List<DeckExamRecord>> watchExamRecords({String? deckId}) =>
      (db.select(db.deckExamRecords)
            ..where(
              (r) =>
                  r.deletedAt.isNull() &
                  (deckId == null
                      ? const Constant(true)
                      : r.deckId.equals(deckId)),
            )
            ..orderBy([
              (r) => OrderingTerm.desc(r.createdAt),
              (r) => OrderingTerm.desc(r.id),
            ]))
          .watch();

  @override
  Stream<OverallBrushStats> watchOverallStats() {
    final table = db.deckQuestions;
    final rows =
        (db.selectOnly(table)
              ..addColumns([
                table.attemptCount,
                table.correctCount,
                table.inWrongBook,
                table.isFavorite,
                table.dailyAttemptsJson,
              ])
              ..where(table.deletedAt.isNull()))
            .watch();

    return Stream.multi((controller) {
      _BrushTotals? totals;
      Timer? midnight;

      void emit() {
        final now = _now().toLocal();
        if (totals case final value?) {
          controller.add(value.onDate(_calendarDate(now)));
        }
        midnight?.cancel();
        midnight = Timer(
          DateTime(now.year, now.month, now.day + 1).difference(now),
          emit,
        );
      }

      final subscription = rows.listen(
        (results) {
          final next = _BrushTotals();
          for (final row in results) {
            next.answered += row.read(table.attemptCount)!;
            next.correct += row.read(table.correctCount)!;
            if (row.read(table.inWrongBook)!) next.wrongBook++;
            if (row.read(table.isFavorite)!) next.favorites++;
            for (final entry in _dailyAttempts(
              row.read(table.dailyAttemptsJson),
            ).entries) {
              next.days.update(
                entry.key,
                (count) => count + entry.value,
                ifAbsent: () => entry.value,
              );
            }
          }
          totals = next;
          emit();
        },
        onError: controller.addError,
        onDone: () {
          midnight?.cancel();
          controller.close();
        },
      );
      controller.onCancel = () {
        midnight?.cancel();
        return subscription.cancel();
      };
    });
  }
}

class _BrushTotals {
  var answered = 0;
  var correct = 0;
  var wrongBook = 0;
  var favorites = 0;
  final days = <String, int>{};

  OverallBrushStats onDate(DateTime today) {
    int count(DateTime day) => days[_dateKey(day)] ?? 0;
    final todayCount = count(today);
    var day = todayCount > 0 ? today : today.subtract(const Duration(days: 1));
    var streak = 0;
    while (count(day) > 0) {
      streak++;
      day = day.subtract(const Duration(days: 1));
    }
    return OverallBrushStats(
      totalAnswered: answered,
      totalCorrect: correct,
      accuracy: answered == 0 ? 0 : correct / answered,
      wrongBookCount: wrongBook,
      favoriteCount: favorites,
      streakDays: streak,
      todayAnswered: todayCount,
      last7DaysCounts: List.unmodifiable([
        for (var offset = 6; offset >= 0; offset--)
          count(today.subtract(Duration(days: offset))),
      ]),
    );
  }
}

Map<String, int> _dailyAttempts(String? data) =>
    data == null ? {} : Map<String, int>.from(jsonDecode(data) as Map);

DateTime _calendarDate(DateTime timestamp) {
  final local = timestamp.toLocal();
  return DateTime.utc(local.year, local.month, local.day);
}

String _dateKey(DateTime date) => date.toIso8601String().split('T').first;
String _category(String value) => value.trim().isEmpty ? '默认题库' : value.trim();
String _title(String value) {
  if (value.trim().isEmpty) throw ArgumentError('题库名称不能为空。');
  return value.trim();
}

String _stem(String value) {
  if (value.isEmpty) throw ArgumentError('题干不能为空。');
  return value;
}
