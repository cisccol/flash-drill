import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../database/category_repository.dart';
import '../database/repository_support.dart';
import 'media_store.dart';

class BackupSummary {
  const BackupSummary({
    required this.exportedAt,
    required this.schemaVersion,
    required this.mistakeCount,
    required this.materialCount,
    required this.tagCount,
    required this.questionCount,
    required this.mediaCount,
  });

  final DateTime exportedAt;
  final int schemaVersion;
  final int mistakeCount;
  final int materialCount;
  final int tagCount;
  final int questionCount;
  final int mediaCount;
}

class BackupService {
  BackupService(this.db, this.mediaStore);
  final AppDatabase db;
  final MediaStore mediaStore;

  static const formatVersion = 1;

  Future<(Uint8List zipBytes, BackupSummary summary)> exportZip() async {
    final (
      categories,
      materials,
      tags,
      mistakes,
      mistakeTags,
      batches,
      questions,
      questionTags,
      sessions,
      attempts,
      achievements,
      decks,
      deckQuestions,
      deckExamRecords,
    ) = await db.transaction(
      () async => (
        await db.select(db.userCategories).get(),
        await db.select(db.studyMaterials).get(),
        await db.select(db.knowledgeTags).get(),
        await db.select(db.mistakes).get(),
        await db.select(db.mistakeTags).get(),
        await db.select(db.importBatches).get(),
        await db.select(db.questions).get(),
        await db.select(db.questionTags).get(),
        await db.select(db.practiceSessions).get(),
        await db.select(db.practiceAttempts).get(),
        await db.select(db.achievements).get(),
        await db.select(db.questionDecks).get(),
        await db.select(db.deckQuestions).get(),
        await db.select(db.deckExamRecords).get(),
      ),
    );

    final mediaPaths = <String>{};
    for (final m in mistakes) {
      if (m.originalImagePath != null && m.originalImagePath!.isNotEmpty) {
        mediaPaths.add(m.originalImagePath!);
      }
      if (m.figureImagePath != null && m.figureImagePath!.isNotEmpty) {
        mediaPaths.add(m.figureImagePath!);
      }
    }
    for (final q in questions) {
      if (q.figureImagePath != null && q.figureImagePath!.isNotEmpty) {
        mediaPaths.add(q.figureImagePath!);
      }
    }
    for (final q in deckQuestions) {
      if (q.figureImagePath case final path? when path.isNotEmpty) {
        mediaPaths.add(path);
      }
    }
    for (final mat in materials) {
      try {
        final decoded = jsonDecode(mat.imagePathsJson);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is String && item.isNotEmpty) mediaPaths.add(item);
          }
        }
      } on FormatException {
        // Skip malformed path list.
      }
    }

    final mediaBlobs = await mediaStore.readAllReferenced(mediaPaths);
    final exportedAt = DateTime.now().toUtc();

    final dataPayload = <String, Object?>{
      'user_categories': categories.map((e) => e.toJson()).toList(),
      'study_materials': materials.map((e) => e.toJson()).toList(),
      'knowledge_tags': tags.map((e) => e.toJson()).toList(),
      'mistakes': mistakes.map((e) => e.toJson()).toList(),
      'mistake_tags': mistakeTags.map((e) => e.toJson()).toList(),
      'import_batches': batches.map((e) => e.toJson()).toList(),
      'questions': questions.map((e) => e.toJson()).toList(),
      'question_tags': questionTags.map((e) => e.toJson()).toList(),
      'practice_sessions': sessions.map((e) => e.toJson()).toList(),
      'practice_attempts': attempts.map((e) => e.toJson()).toList(),
      'achievements': achievements.map((e) => e.toJson()).toList(),
      'question_decks': decks.map((e) => e.toJson()).toList(),
      'deck_questions': deckQuestions.map((e) => e.toJson()).toList(),
      'deck_exam_records': deckExamRecords.map((e) => e.toJson()).toList(),
    };

    final summary = BackupSummary(
      exportedAt: exportedAt,
      schemaVersion: db.schemaVersion,
      mistakeCount: mistakes.where((e) => e.deletedAt == null).length,
      materialCount: materials.where((e) => e.deletedAt == null).length,
      tagCount: tags.where((e) => e.deletedAt == null).length,
      questionCount: questions.where((e) => e.deletedAt == null).length,
      mediaCount: mediaBlobs.length,
    );

    final manifest = <String, Object?>{
      'format_version': formatVersion,
      'app': 'smart_mistake_book',
      'schema_version': db.schemaVersion,
      'exported_at': exportedAt.toIso8601String(),
      'counts': {
        'mistakes': summary.mistakeCount,
        'study_materials': summary.materialCount,
        'knowledge_tags': summary.tagCount,
        'questions': summary.questionCount,
        'question_decks': decks.where((row) => row.deletedAt == null).length,
        'deck_questions': deckQuestions
            .where((row) => row.deletedAt == null)
            .length,
        'deck_exam_records': deckExamRecords
            .where((row) => row.deletedAt == null)
            .length,
        'media': summary.mediaCount,
      },
    };

    final archive = Archive();
    final manifestBytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(manifest),
    );
    archive.addFile(
      ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
    );

    final dataBytes = utf8.encode(jsonEncode(dataPayload));
    archive.addFile(ArchiveFile('data.json', dataBytes.length, dataBytes));

    for (final entry in mediaBlobs.entries) {
      archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
    }

    final encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw StateError('无法生成 ZIP 备份文件。');
    }
    return (Uint8List.fromList(encoded), summary);
  }

  Future<BackupSummary> restoreZip(Uint8List zipBytes) async {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    final manifestFile = archive.findFile('manifest.json');
    final dataFile = archive.findFile('data.json');
    if (manifestFile == null || dataFile == null) {
      throw const FormatException('备份包格式无效：缺少 manifest.json 或 data.json。');
    }

    final manifest = jsonDecode(
      utf8.decode(manifestFile.content as List<int>),
    ) as Map<String, dynamic>;
    final schemaVersion = (manifest['schema_version'] as num?)?.toInt() ?? 1;
    if (schemaVersion > db.schemaVersion) {
      throw FormatException(
        '备份包数据库版本（v$schemaVersion）高于当前应用版本（v${db.schemaVersion}）。',
      );
    }

    final data = jsonDecode(
      utf8.decode(dataFile.content as List<int>),
    ) as Map<String, dynamic>;

    List<T> parseList<T>(
      String key,
      T Function(Map<String, dynamic>) fromJson,
    ) {
      final raw = data[key];
      if (raw is! List) return const [];
      return raw
          .map((item) => fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();
    }

    final categories = parseList('user_categories', UserCategory.fromJson);
    final materials = parseList('study_materials', StudyMaterial.fromJson);
    final tags = parseList('knowledge_tags', KnowledgeTag.fromJson);
    final mistakes = parseList('mistakes', Mistake.fromJson);
    final mistakeTags = parseList('mistake_tags', MistakeTag.fromJson);
    final batches = parseList('import_batches', ImportBatch.fromJson);
    final questions = parseList('questions', Question.fromJson);
    final questionTags = parseList('question_tags', QuestionTag.fromJson);
    final sessions = parseList('practice_sessions', PracticeSession.fromJson);
    final attempts = parseList('practice_attempts', PracticeAttempt.fromJson);
    final achievements = parseList('achievements', Achievement.fromJson);

    final decks = parseList('question_decks', (json) {
      json.putIfAbsent('exam_date', () => null);
      return QuestionDeck.fromJson(json);
    });
    final deckQuestions = parseList('deck_questions', (json) {
      json.putIfAbsent('is_mastered', () => false);
      return DeckQuestion.fromJson(json);
    });
    final deckExamRecords = parseList(
      'deck_exam_records',
      DeckExamRecord.fromJson,
    );

    // Restore media files safely before swapping database rows.
    var mediaCount = 0;
    for (final file in archive.files) {
      if (!file.isFile) continue;
      if (file.name == 'manifest.json' || file.name == 'data.json') continue;
      if (!file.name.startsWith('media/')) continue;
      validateMediaPath(file.name);
      await mediaStore.writeRelative(
        file.name,
        Uint8List.fromList(file.content as List<int>),
      );
      mediaCount++;
    }

    await db.transaction(() async {
      // Tag parent references may point to rows later in the backup.
      await db.customStatement('PRAGMA defer_foreign_keys = ON');
      await db.delete(db.deckExamRecords).go();
      await db.delete(db.deckQuestions).go();
      await db.delete(db.questionDecks).go();
      await db.delete(db.practiceAttempts).go();
      await db.delete(db.practiceSessions).go();
      await db.delete(db.questionTags).go();
      await db.delete(db.questions).go();
      await db.delete(db.importBatches).go();
      await db.delete(db.mistakeTags).go();
      await db.delete(db.mistakes).go();
      await db.delete(db.knowledgeTags).go();
      await db.delete(db.studyMaterials).go();
      await db.delete(db.achievements).go();
      await db.delete(db.userCategories).go();

      await db.batch((batch) {
        batch.insertAll(db.userCategories, categories);
        batch.insertAll(db.studyMaterials, materials);
        batch.insertAll(db.knowledgeTags, tags);
        batch.insertAll(db.mistakes, mistakes);
        batch.insertAll(db.mistakeTags, mistakeTags);
        batch.insertAll(db.importBatches, batches);
        batch.insertAll(db.questions, questions);
        batch.insertAll(db.questionTags, questionTags);
        batch.insertAll(db.practiceSessions, sessions);
        batch.insertAll(db.practiceAttempts, attempts);
        batch.insertAll(db.achievements, achievements);
        batch.insertAll(db.questionDecks, decks);
        batch.insertAll(db.deckQuestions, deckQuestions);
        batch.insertAll(db.deckExamRecords, deckExamRecords);
      });
      if (schemaVersion < 2 && !data.containsKey('user_categories')) {
        await DriftCategoryRepository(db).importLegacySubjects();
      }
      await db.seedDefaultAchievements();
    });

    final exportedAt =
        DateTime.tryParse((manifest['exported_at'] as String?) ?? '') ??
        DateTime.now().toUtc();
    return BackupSummary(
      exportedAt: exportedAt,
      schemaVersion: schemaVersion,
      mistakeCount: mistakes.where((e) => e.deletedAt == null).length,
      materialCount: materials.where((e) => e.deletedAt == null).length,
      tagCount: tags.where((e) => e.deletedAt == null).length,
      questionCount: questions.where((e) => e.deletedAt == null).length,
      mediaCount: mediaCount,
    );
  }
}
