import 'package:drift/drift.dart';

import 'app_database.dart';
import 'tables.dart';

const uncategorizedName = '未分类';

const legacySubjectNames = {
  'math': '数学',
  'physics': '物理',
  'chemistry': '化学',
  'english': '英语',
  'chinese': '语文',
  'biology': '生物',
  'history': '历史',
  'geography': '地理',
  'politics': '政治',
  'cs': '计算机',
  'economics': '经管',
  'other': uncategorizedName,
};

String legacySubjectName(String subject) =>
    legacySubjectNames[subject] ?? subject;

class CategoryWithCount {
  const CategoryWithCount(
    this.category, {
    required this.mistakeCount,
    required this.materialCount,
    required this.questionCount,
    required this.tagCount,
  });

  final UserCategory category;
  final int mistakeCount;
  final int materialCount;
  final int questionCount;
  final int tagCount;

  bool get hasItems =>
      mistakeCount + materialCount + questionCount + tagCount > 0;
}

abstract interface class CategoryRepository {
  Stream<List<UserCategory>> watchCategories();
  Future<List<UserCategory>> listCategories();
  Stream<List<CategoryWithCount>> watchCategoryCounts();
  Future<UserCategory> createCategory(String name);
  Future<void> renameCategory(String id, String newName);
  Future<void> reorderCategories(List<String> orderedIds);
  Future<void> deleteCategory(
    String id, {
    String fallbackName = uncategorizedName,
  });
  Future<void> moveMistakeToCategory(
    String mistakeId,
    String targetCategoryName,
  );
  Future<UserCategory> ensureCategory(String name);
}

class DriftCategoryRepository implements CategoryRepository {
  DriftCategoryRepository(this.db);
  final AppDatabase db;

  List<TableInfo> get _subjectTables => [
    db.mistakes,
    db.studyMaterials,
    db.questions,
    db.knowledgeTags,
  ];

  SimpleSelectStatement<$UserCategoriesTable, UserCategory> _categories() =>
      db.select(db.userCategories)
        ..where((c) => c.deletedAt.isNull())
        ..orderBy([
          (c) => OrderingTerm.asc(c.sortOrder),
          (c) => OrderingTerm.asc(c.createdAt),
          (c) => OrderingTerm.asc(c.id),
        ]);

  @override
  Stream<List<UserCategory>> watchCategories() => _categories().watch();

  @override
  Future<List<UserCategory>> listCategories() => _categories().get();

  @override
  Stream<List<CategoryWithCount>> watchCategoryCounts() => db
      .customSelect(
        '''
        SELECT c.*,
          (SELECT COUNT(*) FROM mistakes
            WHERE subject = c.name AND deleted_at IS NULL) AS mistake_count,
          (SELECT COUNT(*) FROM study_materials
            WHERE subject = c.name AND deleted_at IS NULL) AS material_count,
          (SELECT COUNT(*) FROM questions
            WHERE subject = c.name AND deleted_at IS NULL) AS question_count,
          (SELECT COUNT(*) FROM knowledge_tags
            WHERE subject = c.name AND deleted_at IS NULL) AS tag_count
        FROM user_categories c
        WHERE c.deleted_at IS NULL
        ORDER BY c.sort_order, c.created_at, c.id
        ''',
        readsFrom: {db.userCategories, ..._subjectTables},
      )
      .watch()
      .asyncMap((rows) async {
        return [
          for (final row in rows)
            CategoryWithCount(
              await db.userCategories.mapFromRow(row),
              mistakeCount: row.read<int>('mistake_count'),
              materialCount: row.read<int>('material_count'),
              questionCount: row.read<int>('question_count'),
              tagCount: row.read<int>('tag_count'),
            ),
        ];
      });

  String _cleanName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('请输入分类名称。');
    return trimmed;
  }

  @override
  Future<UserCategory> createCategory(String name) => db.transaction(
    () => _saveCategory(_cleanName(name), rejectDuplicate: true),
  );

  @override
  Future<UserCategory> ensureCategory(String name) =>
      db.transaction(() => _saveCategory(_cleanName(name)));

  Future<UserCategory> _saveCategory(
    String name, {
    bool rejectDuplicate = false,
  }) async {
    final active = await listCategories();
    for (final category in active) {
      if (category.name != name) continue;
      if (rejectDuplicate) throw ArgumentError('分类「$name」已存在。');
      return category;
    }

    final sortOrder = active.isEmpty ? 0 : active.last.sortOrder + 1;
    final archived =
        await (db.select(db.userCategories)
              ..where((c) => c.name.equals(name) & c.deletedAt.isNotNull())
              ..orderBy([
                (c) => OrderingTerm.desc(c.deletedAt),
                (c) => OrderingTerm.asc(c.id),
              ])
              ..limit(1))
            .getSingleOrNull();
    if (archived == null) {
      return db
          .into(db.userCategories)
          .insertReturning(
            UserCategoriesCompanion.insert(
              name: name,
              sortOrder: Value(sortOrder),
            ),
          );
    }
    return (await (db.update(
          db.userCategories,
        )..where((c) => c.id.equals(archived.id))).writeReturning(
          UserCategoriesCompanion(
            sortOrder: Value(sortOrder),
            updatedAt: Value(databaseNow()),
            deletedAt: const Value(null),
          ),
        ))
        .single;
  }

  Future<UserCategory?> _getActive(String id) =>
      (_categories()..where((c) => c.id.equals(id))).getSingleOrNull();

  @override
  Future<void> renameCategory(String id, String newName) => db.transaction(
    () async {
      final name = _cleanName(newName);
      final category = await _getActive(id);
      if (category == null) throw StateError('找不到该分类。');
      if (category.name == name) return;
      if ((await listCategories()).any((c) => c.name == name)) {
        throw ArgumentError('分类「$name」已存在。');
      }

      await _changeSubject(category.name, name);
      await (db.update(db.userCategories)..where((c) => c.id.equals(id))).write(
        UserCategoriesCompanion(
          name: Value(name),
          updatedAt: Value(databaseNow()),
        ),
      );
    },
  );

  @override
  Future<void> reorderCategories(List<String> orderedIds) =>
      db.transaction(() async {
        final active = await listCategories();
        final ids = orderedIds.toSet();
        if (ids.length != orderedIds.length ||
            ids.length != active.length ||
            active.any((c) => !ids.contains(c.id))) {
          throw ArgumentError('分类列表已变动，请重试。');
        }
        final now = databaseNow();
        await db.batch((batch) {
          for (final (index, id) in orderedIds.indexed) {
            batch.update(
              db.userCategories,
              UserCategoriesCompanion(
                sortOrder: Value(index),
                updatedAt: Value(now),
              ),
              where: (c) => c.id.equals(id),
            );
          }
        });
      });

  @override
  Future<void> deleteCategory(
    String id, {
    String fallbackName = uncategorizedName,
  }) => db.transaction(() async {
    final category = await _getActive(id);
    if (category == null) return;
    final fallback = _cleanName(fallbackName);
    final hasItems = await db
        .customSelect(
          '''
          SELECT EXISTS (
            ${_subjectTables.map((t) => 'SELECT 1 FROM ${t.actualTableName} WHERE subject = ? AND deleted_at IS NULL').join(' UNION ALL ')}
          ) AS has_items
          ''',
          variables: [for (final _ in _subjectTables) Variable(category.name)],
          readsFrom: _subjectTables.toSet(),
        )
        .getSingle()
        .then((row) => row.read<bool>('has_items'));
    if (hasItems) {
      if (fallback == category.name) throw ArgumentError('请选择其他分类接收内容。');
      await _saveCategory(fallback);
      await _changeSubject(category.name, fallback, activeOnly: true);
    }

    final now = databaseNow();
    await (db.update(db.userCategories)..where((c) => c.id.equals(id))).write(
      UserCategoriesCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  });

  @override
  Future<void> moveMistakeToCategory(
    String mistakeId,
    String targetCategoryName,
  ) => db.transaction(() async {
    final changed =
        await (db.update(
          db.mistakes,
        )..where((m) => m.id.equals(mistakeId) & m.deletedAt.isNull())).write(
          MistakesCompanion(
            subject: Value(_cleanName(targetCategoryName)),
            updatedAt: Value(databaseNow()),
          ),
        );
    if (changed == 0) throw StateError('找不到该错题。');
    await _saveCategory(targetCategoryName.trim());
  });

  Future<void> _changeSubject(
    String from,
    String to, {
    bool activeOnly = false,
  }) async {
    final now = databaseNow();
    for (final table in _subjectTables) {
      await db.customUpdate(
        'UPDATE ${table.actualTableName} SET subject = ?, updated_at = ? '
        'WHERE subject = ? ${activeOnly ? 'AND deleted_at IS NULL' : ''}',
        variables: [Variable(to), Variable(now), Variable(from)],
        updates: {table},
        updateKind: UpdateKind.update,
      );
    }
  }

  /// Used by both the v1 database migration and v1 backup restore.
  Future<void> importLegacySubjects() async {
    for (final entry in legacySubjectNames.entries) {
      await _changeSubject(entry.key, entry.value);
    }
    final rows = await db.customSelect('''
      SELECT subject FROM (
        SELECT subject, created_at FROM mistakes WHERE deleted_at IS NULL
        UNION ALL
        SELECT subject, created_at FROM study_materials WHERE deleted_at IS NULL
      )
      WHERE trim(subject) <> ''
      GROUP BY subject ORDER BY MIN(created_at), subject
      ''').get();
    for (final row in rows) {
      final name = row.read<String>('subject');
      final trimmed = name.trim();
      if (name != trimmed) await _changeSubject(name, trimmed);
      if (trimmed.isNotEmpty) await _saveCategory(trimmed);
    }
  }
}
