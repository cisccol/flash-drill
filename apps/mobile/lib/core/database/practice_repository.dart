import 'package:drift/drift.dart';

import '../review/sm2_scheduler.dart';
import 'app_database.dart';

enum PracticeMode {
  mistakeReview('mistake_review'),
  similarDrill('similar_drill'),
  knowledgeQuiz('knowledge_quiz'),
  knowledgeFlashcard('knowledge_flashcard');

  const PracticeMode(this.wire);
  final String wire;
}

enum PracticeTarget {
  mistake('mistake'),
  question('question'),
  knowledgeTag('knowledge_tag');

  const PracticeTarget(this.wire);
  final String wire;
}

class AttemptInput {
  const AttemptInput({
    required this.sessionId,
    required this.target,
    required this.targetId,
    required this.outcome,
    this.userAnswer,
    this.durationSec = 0,
    this.saveWrongQuizAsMistake = true,
  });

  final String sessionId;
  final PracticeTarget target;
  final String targetId;
  final ReviewOutcome outcome;
  final String? userAnswer;
  final int durationSec;
  final bool saveWrongQuizAsMistake;
}

abstract interface class PracticeRepository {
  Future<PracticeSession> start(PracticeMode mode, {required int totalCount});
  Future<void> finish(String sessionId);
  Future<List<PracticeAttempt>> attempts(String sessionId);
  Future<PracticeAttempt> record(
    AttemptInput input, {
    required DateTime now,
    DateTime? examDate,
  });
}

class DriftPracticeRepository implements PracticeRepository {
  DriftPracticeRepository(this.db, {this.scheduler = const Sm2Scheduler()});
  final AppDatabase db;
  final Sm2Scheduler scheduler;

  @override
  Future<PracticeSession> start(PracticeMode mode, {required int totalCount}) {
    if (totalCount < 1) throw ArgumentError.value(totalCount, 'totalCount');
    return db
        .into(db.practiceSessions)
        .insertReturning(
          PracticeSessionsCompanion.insert(
            mode: mode.wire,
            totalCount: Value(totalCount),
          ),
        );
  }

  @override
  Future<void> finish(String sessionId) => db.transaction(() async {
    final now = DateTime.now().toUtc();
    final session = await _session(sessionId);
    if (session.finishedAt != null) return;
    await (db.update(
      db.practiceSessions,
    )..where((s) => s.id.equals(sessionId))).write(
      PracticeSessionsCompanion(finishedAt: Value(now), updatedAt: Value(now)),
    );
    if (session.mode == PracticeMode.knowledgeQuiz.wire &&
        session.completedCount == session.totalCount) {
      await _advanceAchievement('finish_first_quiz', now);
    }
  });

  Future<PracticeSession> _session(String id) async {
    return await (db.select(db.practiceSessions)
              ..where((s) => s.id.equals(id) & s.deletedAt.isNull()))
            .getSingleOrNull() ??
        (throw StateError('Practice session is missing.'));
  }

  @override
  Future<List<PracticeAttempt>> attempts(String sessionId) =>
      (db.select(db.practiceAttempts)
            ..where((a) => a.sessionId.equals(sessionId) & a.deletedAt.isNull())
            ..orderBy([
              (a) => OrderingTerm.asc(a.createdAt),
              (a) => OrderingTerm.asc(a.id),
            ]))
          .get();

  @override
  Future<PracticeAttempt> record(
    AttemptInput input, {
    required DateTime now,
    DateTime? examDate,
  }) => db.transaction(() async {
    if (input.durationSec < 0) {
      throw ArgumentError.value(input.durationSec, 'durationSec');
    }
    final session = await _session(input.sessionId);
    if (session.finishedAt != null ||
        session.completedCount >= session.totalCount) {
      throw StateError('Practice session is complete.');
    }
    String? mistakeId;
    String? questionId;
    String? tagId;
    switch (input.target) {
      case PracticeTarget.mistake:
        final mistake = await _mistake(input.targetId);
        if (mistake == null) throw StateError('Mistake is missing.');
        mistakeId = mistake.id;
        await _reviewMistake(mistake, input.outcome, now, examDate);
        await _advanceAchievement('first_review', now);
      case PracticeTarget.knowledgeTag:
        tagId = input.targetId;
        await _reviewTag(tagId, input.outcome, now, examDate);
        await _advanceAchievement('recall_five', now);
      case PracticeTarget.question:
        questionId = input.targetId;
        final question =
            await (db.select(db.questions)..where(
                  (q) => q.id.equals(questionId!) & q.deletedAt.isNull(),
                ))
                .getSingleOrNull();
        if (question == null) throw StateError('Question is missing.');
        if (question.sourceTagId case final sourceTag?) {
          await _reviewTag(
            sourceTag,
            input.outcome,
            now,
            examDate,
            allowMissing: true,
          );
        }
        if (question.sourceMistakeId case final sourceMistake?) {
          if (await _mistake(sourceMistake) case final mistake?) {
            await _reviewMistake(mistake, input.outcome, now, examDate);
          }
        }
        if (session.mode == PracticeMode.knowledgeQuiz.wire &&
            input.outcome.isFailure &&
            input.saveWrongQuizAsMistake) {
          mistakeId = await _captureWrongQuestion(
            question,
            input.outcome,
            now,
            examDate,
          );
        }
    }

    final attempt = await db
        .into(db.practiceAttempts)
        .insertReturning(
          PracticeAttemptsCompanion.insert(
            sessionId: input.sessionId,
            targetType: input.target.wire,
            mistakeId: Value(mistakeId),
            questionId: Value(questionId),
            tagId: Value(tagId),
            userAnswer: Value(input.userAnswer),
            outcome: input.outcome.wire,
            durationSec: Value(input.durationSec),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    await (db.update(
      db.practiceSessions,
    )..where((s) => s.id.equals(session.id))).write(
      PracticeSessionsCompanion(
        completedCount: Value(session.completedCount + 1),
        durationSec: Value(session.durationSec + input.durationSec),
        updatedAt: Value(now),
      ),
    );
    return attempt;
  });

  Future<Mistake?> _mistake(String id) => (db.select(
    db.mistakes,
  )..where((m) => m.id.equals(id) & m.deletedAt.isNull())).getSingleOrNull();

  Future<void> _reviewMistake(
    Mistake mistake,
    ReviewOutcome outcome,
    DateTime now,
    DateTime? examDate,
  ) async {
    final next = scheduler.review(
      ReviewState(
        masteryScore: mistake.masteryScore,
        easeFactor: mistake.easeFactor,
        intervalDays: mistake.intervalDays,
        repetitions: mistake.repetitions,
      ),
      outcome,
      now: now,
      examDate: examDate,
    );
    await (db.update(db.mistakes)..where((m) => m.id.equals(mistake.id))).write(
      MistakesCompanion(
        masteryScore: Value(next.masteryScore),
        easeFactor: Value(next.easeFactor),
        intervalDays: Value(next.intervalDays),
        repetitions: Value(next.repetitions),
        nextReviewAt: Value(next.nextReviewAt),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> _reviewTag(
    String id,
    ReviewOutcome outcome,
    DateTime now,
    DateTime? examDate, {
    bool allowMissing = false,
  }) async {
    final tag = await (db.select(
      db.knowledgeTags,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
    if (tag == null) {
      if (allowMissing) return;
      throw StateError('Knowledge tag is missing.');
    }
    if (examDate == null && tag.materialId != null) {
      final material =
          await (db.select(db.studyMaterials)..where(
                (m) => m.id.equals(tag.materialId!) & m.deletedAt.isNull(),
              ))
              .getSingleOrNull();
      examDate = material?.examDate;
    }
    final next = scheduler.review(
      ReviewState(
        masteryScore: tag.masteryScore,
        easeFactor: tag.easeFactor,
        intervalDays: tag.intervalDays,
        repetitions: tag.repetitions,
      ),
      outcome,
      now: now,
      examDate: examDate,
    );
    await (db.update(db.knowledgeTags)..where((t) => t.id.equals(id))).write(
      KnowledgeTagsCompanion(
        masteryScore: Value(next.masteryScore),
        easeFactor: Value(next.easeFactor),
        intervalDays: Value(next.intervalDays),
        repetitions: Value(next.repetitions),
        nextReviewAt: Value(next.nextReviewAt),
        updatedAt: Value(now),
      ),
    );
  }

  Future<String> _captureWrongQuestion(
    Question question,
    ReviewOutcome outcome,
    DateTime now,
    DateTime? examDate,
  ) async {
    final existing = await db
        .customSelect(
          '''
      SELECT m.* FROM practice_attempts a JOIN mistakes m ON m.id = a.mistake_id
      WHERE a.question_id = ? AND a.deleted_at IS NULL AND m.deleted_at IS NULL
      ORDER BY a.created_at DESC LIMIT 1
    ''',
          variables: [Variable(question.id)],
        )
        .asyncMap((row) => db.mistakes.map(row.data))
        .getSingleOrNull();
    if (existing != null) {
      await _reviewMistake(existing, outcome, now, examDate);
      return existing.id;
    }
    String? figure = question.figureImagePath;
    if (figure == null &&
        question.reuseOriginalFigure &&
        question.sourceMistakeId != null) {
      figure = (await _mistake(question.sourceMistakeId!))?.figureImagePath;
    }
    final next = scheduler.review(
      const ReviewState(),
      outcome,
      now: now,
      examDate: examDate,
    );
    final mistake = await db
        .into(db.mistakes)
        .insertReturning(
          MistakesCompanion.insert(
            stage: question.stage,
            subject: question.subject,
            questionType: question.questionType,
            difficulty: question.difficulty,
            stem: question.stem,
            optionsJson: Value(question.optionsJson),
            answer: Value(question.answer),
            analysis: Value(question.analysis),
            figureImagePath: Value(figure),
            source: const Value('knowledge_quiz'),
            masteryScore: Value(next.masteryScore),
            easeFactor: Value(next.easeFactor),
            intervalDays: Value(next.intervalDays),
            repetitions: Value(next.repetitions),
            nextReviewAt: Value(next.nextReviewAt),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    final tags = await db
        .customSelect(
          '''
      SELECT k.id FROM knowledge_tags k WHERE k.deleted_at IS NULL AND
        (k.id = ? OR k.id IN (SELECT tag_id FROM question_tags WHERE question_id = ? AND deleted_at IS NULL))
    ''',
          variables: [
            Variable<String>(question.sourceTagId),
            Variable(question.id),
          ],
        )
        .get();
    await db.batch(
      (batch) => batch.insertAll(db.mistakeTags, [
        for (final tag in tags)
          MistakeTagsCompanion.insert(
            mistakeId: mistake.id,
            tagId: tag.read('id'),
          ),
      ]),
    );
    return mistake.id;
  }

  Future<void> _advanceAchievement(String code, DateTime now) async {
    await db.customUpdate(
      '''
      UPDATE achievements SET progress = MIN(progress + 1, target), updated_at = ?,
        unlocked_at = CASE WHEN progress + 1 >= target THEN ? ELSE NULL END
      WHERE code = ? AND deleted_at IS NULL AND unlocked_at IS NULL
    ''',
      variables: [Variable(now), Variable(now), Variable(code)],
      updates: {db.achievements},
    );
  }
}
