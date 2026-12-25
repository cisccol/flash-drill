enum QuestionOrigin {
  imported('imported'),
  builtin('builtin'),
  aiVariant('ai_variant'),
  aiFromKnowledge('ai_from_knowledge');

  const QuestionOrigin(this.wire);
  final String wire;

  int get priority => switch (this) {
    imported => 0,
    builtin => 1,
    aiVariant || aiFromKnowledge => 2,
  };
}

class RecommendationCandidate {
  const RecommendationCandidate({
    required this.id,
    required this.origin,
    required this.difficulty,
    this.tagIds = const {},
    this.lastPracticedAt,
  });

  final String id;
  final QuestionOrigin origin;
  final int difficulty;
  final Set<String> tagIds;
  final DateTime? lastPracticedAt;
}

class RecommendationResult {
  const RecommendationResult(this.candidates, this.topUpCount);

  final List<RecommendationCandidate> candidates;
  final int topUpCount;
  bool get needsAiTopUp => topUpCount > 0;
}

class RecommendationScorer {
  const RecommendationScorer();

  RecommendationResult rank(
    Iterable<RecommendationCandidate> candidates, {
    required Set<String> primaryTagIds,
    Set<String> secondaryTagIds = const {},
    required int difficulty,
    required int count,
    required DateTime now,
  }) {
    if (count < 0) throw ArgumentError.value(count, 'count');
    final secondaryOnly = secondaryTagIds.difference(primaryTagIds);
    final hasTarget = primaryTagIds.isNotEmpty || secondaryOnly.isNotEmpty;
    final scores =
        [
          for (final candidate in candidates)
            if (!hasTarget ||
                candidate.tagIds.intersection(primaryTagIds).isNotEmpty ||
                candidate.tagIds.intersection(secondaryOnly).isNotEmpty)
              (
                candidate: candidate,
                score:
                    candidate.tagIds.intersection(primaryTagIds).length * 10 +
                    candidate.tagIds.intersection(secondaryOnly).length * 4 +
                    4 -
                    (difficulty - candidate.difficulty).abs() +
                    (candidate.lastPracticedAt == null
                        ? 4
                        : now
                                  .difference(candidate.lastPracticedAt!)
                                  .inDays
                                  .clamp(0, 30) /
                              10),
              ),
        ]..sort((a, b) {
          final source = a.candidate.origin.priority.compareTo(
            b.candidate.origin.priority,
          );
          if (source != 0) return source;
          final score = b.score.compareTo(a.score);
          return score != 0 ? score : a.candidate.id.compareTo(b.candidate.id);
        });
    final selected = scores.take(count).map((row) => row.candidate).toList();
    return RecommendationResult(
      List.unmodifiable(selected),
      count - selected.length,
    );
  }
}
