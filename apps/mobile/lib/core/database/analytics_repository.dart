import 'package:drift/drift.dart';

import 'app_database.dart';

class SubjectMastery {
  const SubjectMastery(this.subject, this.total, this.mastered);
  final String subject;
  final int total;
  final int mastered;
}

class WeakTagStat {
  const WeakTagStat({
    required this.tag,
    required this.mistakeCount,
    required this.avgMastery,
  });

  final KnowledgeTag tag;
  final int mistakeCount;
  final int avgMastery;
}

class ErrorReasonStat {
  const ErrorReasonStat(this.reasonType, this.count);
  final String reasonType;
  final int count;
}

class StudyOverviewStats {
  const StudyOverviewStats({
    required this.totalMistakes,
    required this.masteredMistakes,
    required this.totalTags,
    required this.masteredTags,
    required this.totalAttempts,
    required this.totalQuestions,
  });

  final int totalMistakes;
  final int masteredMistakes;
  final int totalTags;
  final int masteredTags;
  final int totalAttempts;
  final int totalQuestions;
}

abstract interface class AnalyticsRepository {
  Stream<List<SubjectMastery>> watchMastery();
  Stream<List<Achievement>> watchAchievements();
  Stream<List<WeakTagStat>> watchWeakTags({int limit = 8});
  Stream<List<ErrorReasonStat>> watchErrorReasons();
  Stream<StudyOverviewStats> watchOverview();
}

class DriftAnalyticsRepository implements AnalyticsRepository {
  DriftAnalyticsRepository(this.db);
  final AppDatabase db;

  @override
  Stream<List<SubjectMastery>> watchMastery() => db
      .customSelect(
        '''
    SELECT subject, COUNT(*) AS total,
      SUM(CASE WHEN mastery_score >= 80 THEN 1 ELSE 0 END) AS mastered
    FROM mistakes WHERE deleted_at IS NULL GROUP BY subject ORDER BY subject
  ''',
        readsFrom: {db.mistakes},
      )
      .map(
        (row) => SubjectMastery(
          row.read('subject'),
          row.read('total'),
          row.read('mastered'),
        ),
      )
      .watch();

  @override
  Stream<List<Achievement>> watchAchievements() =>
      (db.select(db.achievements)
            ..where((a) => a.deletedAt.isNull())
            ..orderBy([
              (a) => OrderingTerm.asc(a.createdAt),
              (a) => OrderingTerm.asc(a.code),
            ]))
          .watch();

  @override
  Stream<List<WeakTagStat>> watchWeakTags({int limit = 8}) => db
      .customSelect(
        '''
    SELECT kt.*,
      COUNT(DISTINCT m.id) AS mistake_count,
      COALESCE(CAST(ROUND(AVG(m.mastery_score)) AS INTEGER), kt.mastery_score) AS avg_mastery
    FROM knowledge_tags kt
    LEFT JOIN mistake_tags mt ON mt.tag_id = kt.id AND mt.deleted_at IS NULL
    LEFT JOIN mistakes m ON m.id = mt.mistake_id AND m.deleted_at IS NULL
    WHERE kt.deleted_at IS NULL
    GROUP BY kt.id
    HAVING mistake_count > 0 OR kt.mastery_score < 80
    ORDER BY avg_mastery ASC, mistake_count DESC, kt.exam_weight DESC, kt.name ASC
    LIMIT ?
  ''',
        variables: [Variable(limit)],
        readsFrom: {db.knowledgeTags, db.mistakeTags, db.mistakes},
      )
      .asyncMap(
        (row) async => WeakTagStat(
          tag: db.knowledgeTags.map(row.data),
          mistakeCount: row.read<int>('mistake_count'),
          avgMastery: row.read<int>('avg_mastery'),
        ),
      )
      .watch();

  @override
  Stream<List<ErrorReasonStat>> watchErrorReasons() => db
      .customSelect(
        '''
    SELECT COALESCE(NULLIF(error_reason_type, ''), 'other') AS reason, COUNT(*) AS cnt
    FROM mistakes
    WHERE deleted_at IS NULL
    GROUP BY reason
    ORDER BY cnt DESC, reason ASC
  ''',
        readsFrom: {db.mistakes},
      )
      .map((row) => ErrorReasonStat(row.read<String>('reason'), row.read<int>('cnt')))
      .watch();

  @override
  Stream<StudyOverviewStats> watchOverview() => db
      .customSelect(
        '''
    SELECT
      (SELECT COUNT(*) FROM mistakes WHERE deleted_at IS NULL) AS total_mistakes,
      (SELECT COUNT(*) FROM mistakes WHERE deleted_at IS NULL AND mastery_score >= 80) AS mastered_mistakes,
      (SELECT COUNT(*) FROM knowledge_tags WHERE deleted_at IS NULL) AS total_tags,
      (SELECT COUNT(*) FROM knowledge_tags WHERE deleted_at IS NULL AND mastery_score >= 80) AS mastered_tags,
      (SELECT COUNT(*) FROM practice_attempts WHERE deleted_at IS NULL) AS total_attempts,
      (SELECT COUNT(*) FROM questions WHERE deleted_at IS NULL) AS total_questions
  ''',
        readsFrom: {
          db.mistakes,
          db.knowledgeTags,
          db.practiceAttempts,
          db.questions,
        },
      )
      .map(
        (row) => StudyOverviewStats(
          totalMistakes: row.read<int>('total_mistakes'),
          masteredMistakes: row.read<int>('mastered_mistakes'),
          totalTags: row.read<int>('total_tags'),
          masteredTags: row.read<int>('mastered_tags'),
          totalAttempts: row.read<int>('total_attempts'),
          totalQuestions: row.read<int>('total_questions'),
        ),
      )
      .watchSingle();
}
