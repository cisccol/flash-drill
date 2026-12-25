import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/core/review/recommendation_scorer.dart';

void main() {
  test('imports precede stronger AI matches; weighting, recency and top-up are deterministic', () {
    final now = DateTime.utc(2026, 12, 25);
    const scorer = RecommendationScorer();
    final candidates = [
      RecommendationCandidate(
        id: 'recent',
        origin: QuestionOrigin.aiFromKnowledge,
        difficulty: 3,
        tagIds: const {'p'},
        lastPracticedAt: now,
      ),
      const RecommendationCandidate(
        id: 'new',
        origin: QuestionOrigin.aiVariant,
        difficulty: 3,
        tagIds: {'p'},
      ),
      const RecommendationCandidate(
        id: 'secondary',
        origin: QuestionOrigin.aiVariant,
        difficulty: 3,
        tagIds: {'s'},
      ),
      const RecommendationCandidate(
        id: 'unrelated',
        origin: QuestionOrigin.imported,
        difficulty: 3,
      ),
      const RecommendationCandidate(
        id: 'import',
        origin: QuestionOrigin.imported,
        difficulty: 5,
        tagIds: {'s'},
      ),
    ];
    final ranked = scorer.rank(
      candidates,
      primaryTagIds: {'p'},
      secondaryTagIds: {'s'},
      difficulty: 3,
      count: 5,
      now: now,
    );
    expect(ranked.candidates.map((candidate) => candidate.id), [
      'import',
      'new',
      'recent',
      'secondary',
    ]);
    expect(ranked.needsAiTopUp, isTrue);
    expect(ranked.topUpCount, 1);
    final enough = scorer.rank(
      candidates.reversed,
      primaryTagIds: {'p'},
      secondaryTagIds: {'s'},
      difficulty: 3,
      count: 2,
      now: now,
    );
    expect(enough.candidates.map((candidate) => candidate.id), [
      'import',
      'new',
    ]);
    expect(enough.needsAiTopUp, isFalse);
  });
}
