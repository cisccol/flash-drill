import 'package:drift/drift.dart';

import 'app_database.dart';

class SubjectMastery {
  const SubjectMastery(this.subject, this.total, this.mastered);
  final String subject;
  final int total;
  final int mastered;
}

abstract interface class AnalyticsRepository {
  Stream<List<SubjectMastery>> watchMastery();
  Stream<List<Achievement>> watchAchievements();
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
}
