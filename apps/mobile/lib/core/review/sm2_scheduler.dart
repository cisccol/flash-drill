import 'dart:math' as math;

enum ReviewOutcome {
  correct('correct'),
  wrong('wrong'),
  selfMastered('self_mastered'),
  selfVague('self_vague'),
  selfForgot('self_forgot');

  const ReviewOutcome(this.wire);
  final String wire;

  bool get isFailure => this == wrong || this == selfForgot;
}

class ReviewState {
  const ReviewState({
    this.masteryScore = 0,
    this.easeFactor = 2.5,
    this.intervalDays = 0,
    this.repetitions = 0,
    this.nextReviewAt,
  });

  final int masteryScore;
  final double easeFactor;
  final int intervalDays;
  final int repetitions;
  final DateTime? nextReviewAt;
}

class Sm2Scheduler {
  const Sm2Scheduler();

  static const _earlyIntervals = [1, 3, 7, 15, 30];

  ReviewState review(
    ReviewState prior,
    ReviewOutcome outcome, {
    required DateTime now,
    DateTime? examDate,
  }) {
    int interval;
    int mastery;
    int repetitions;
    double ease;
    switch (outcome) {
      case ReviewOutcome.correct:
      case ReviewOutcome.selfMastered:
        repetitions = prior.repetitions + 1;
        interval = repetitions <= _earlyIntervals.length
            ? _earlyIntervals[repetitions - 1]
            : math.max(31, (prior.intervalDays * prior.easeFactor).round());
        mastery = math.min(100, prior.masteryScore + 20);
        ease = math.min(3, prior.easeFactor + 0.1);
      case ReviewOutcome.selfVague:
        repetitions = math.min(prior.repetitions, 2);
        interval = prior.intervalDays > 1 ? 2 : 1;
        mastery = math.max(0, prior.masteryScore - 5);
        ease = math.max(1.3, prior.easeFactor - 0.15);
      case ReviewOutcome.wrong:
      case ReviewOutcome.selfForgot:
        repetitions = 0;
        interval = 1;
        mastery = math.max(0, prior.masteryScore - 25);
        ease = math.max(1.3, prior.easeFactor - 0.2);
    }

    // Keep the baseline interval for subsequent reviews. Only the next due
    // date changes during a sprint, so removing an exam does not reset progress.
    var dueIn = interval;
    if (examDate case final exam? when exam.isAfter(now)) {
      final daysLeft = exam.difference(now).inDays;
      dueIn = math.min(interval, math.max(1, daysLeft ~/ 2));
    }
    var dueAt = now.add(Duration(days: dueIn));
    if (examDate case final exam?
        when exam.isAfter(now) && dueAt.isAfter(exam)) {
      dueAt = exam;
    }
    return ReviewState(
      masteryScore: mastery,
      easeFactor: ease,
      intervalDays: interval,
      repetitions: repetitions,
      nextReviewAt: dueAt,
    );
  }
}
