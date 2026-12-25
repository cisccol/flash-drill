import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/core/review/sm2_scheduler.dart';

void main() {
  const scheduler = Sm2Scheduler();
  final now = DateTime.utc(2026, 12, 25, 9);
  const state = ReviewState(masteryScore: 50, intervalDays: 7, repetitions: 3);

  for (final outcome in ReviewOutcome.values) {
    test('updates mastery and schedule for ${outcome.wire}', () {
      final next = scheduler.review(state, outcome, now: now);
      final expected = switch (outcome) {
        ReviewOutcome.correct || ReviewOutcome.selfMastered => (70, 15, 4),
        ReviewOutcome.selfVague => (45, 2, 2),
        ReviewOutcome.wrong || ReviewOutcome.selfForgot => (25, 1, 0),
      };
      expect((
        next.masteryScore,
        next.intervalDays,
        next.repetitions,
      ), expected);
      expect(next.nextReviewAt, now.add(Duration(days: expected.$2)));
    });
  }

  test('successful reviews follow 1, 3, 7, 15 and 30 days', () {
    var previous = const ReviewState();
    for (final interval in [1, 3, 7, 15, 30]) {
      final next = scheduler.review(previous, ReviewOutcome.correct, now: now);
      expect(next.intervalDays, interval);
      previous = next;
    }
  });

  test('sprint compresses due dates and preserves baseline intervals', () {
    final next = scheduler.review(
      state,
      ReviewOutcome.correct,
      now: now,
      examDate: now.add(const Duration(days: 6)),
    );
    expect(next.nextReviewAt, now.add(const Duration(days: 3)));
    expect(next.intervalDays, 15);
    final tomorrowExam = now.add(const Duration(hours: 8));
    expect(
      scheduler
          .review(
            state,
            ReviewOutcome.selfForgot,
            now: now,
            examDate: tomorrowExam,
          )
          .nextReviewAt,
      tomorrowExam,
    );
    expect(
      scheduler
          .review(state, ReviewOutcome.wrong, now: now, examDate: now)
          .nextReviewAt,
      now.add(const Duration(days: 1)),
    );
  });
}
