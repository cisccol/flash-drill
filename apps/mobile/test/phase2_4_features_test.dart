import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/core/database/app_database.dart';
import 'package:smart_mistake_book/core/database/knowledge_repository.dart';
import 'package:smart_mistake_book/core/database/mistake_repository.dart';
import 'package:smart_mistake_book/core/database/question_bank_repository.dart';
import 'package:smart_mistake_book/core/pdf/exam_paper_builder.dart';
import 'package:smart_mistake_book/core/storage/backup_service.dart';
import 'package:smart_mistake_book/core/storage/media_store.dart';
import 'package:smart_mistake_book/core/storage/sample_data_seeder.dart';
import 'package:smart_mistake_book/features/bank/bank_import_parser.dart';

class _InMemoryMediaStore implements MediaStore {
  final Map<String, Uint8List> files = {};

  @override
  Future<String> saveImage(
    Uint8List bytes, {
    required String bucket,
    String extension = 'jpg',
  }) async {
    final path = 'media/$bucket/item_${files.length}.$extension';
    files[path] = bytes;
    return path;
  }

  @override
  Future<void> writeRelative(String relativePath, Uint8List bytes) async {
    files[relativePath] = bytes;
  }

  @override
  Future<Uint8List?> readBytes(String relativePath) async =>
      files[relativePath];

  @override
  Future<Map<String, Uint8List>> readAllReferenced(
    Iterable<String> paths,
  ) async => {for (final p in paths) p: ?files[p]};

  @override
  Future<void> delete(String relativePath) async {
    files.remove(relativePath);
  }
}

void main() {
  test('ZIP backup and restore round-trips all tables and media bytes', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final media = _InMemoryMediaStore();
    final mistakes = DriftMistakeRepository(db);
    final knowledge = DriftKnowledgeRepository(db);
    final bank = DriftQuestionBankRepository(db);
    final seeder = SampleDataSeeder(
      db: db,
      mistakes: mistakes,
      knowledge: knowledge,
      bank: bank,
    );
    await seeder.seedDemoData();

    final imgBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);
    final imgPath = await media.saveImage(imgBytes, bucket: 'originals');
    await mistakes.create(
      MistakesCompanion.insert(
        stage: 'junior_high',
        subject: 'math',
        questionType: 'short_answer',
        difficulty: 2,
        stem: r'已知 $x + 1 = 3$，求 $x$。',
        answer: const Value('2'),
        originalImagePath: Value(imgPath),
      ),
    );

    final backup = BackupService(db, media);
    final (zipBytes, exported) = await backup.exportZip();
    expect(exported.mistakeCount, 6);
    expect(exported.materialCount, 2);
    expect(exported.mediaCount, 1);

    // Wipe everything and restore into a brand new media store.
    await seeder.clearAllData();
    expect(await mistakes.search(), isEmpty);
    final restoredMedia = _InMemoryMediaStore();
    final restoredSummary = await BackupService(db, restoredMedia).restoreZip(
      zipBytes,
    );
    expect(restoredSummary.mistakeCount, 6);
    expect(restoredSummary.materialCount, 2);
    expect(restoredSummary.mediaCount, 1);
    expect(await restoredMedia.readBytes(imgPath), imgBytes);
    expect((await mistakes.search()).length, 6);
    // Verify FTS5 search stays functional after ZIP restore and seeding is idempotent.
    final ftsHits = await mistakes.search(const MistakeFilter(keywords: '泰勒展开'));
    expect(ftsHits, isNotEmpty);
    expect(await seeder.seedDemoData(), 0);
    expect((await mistakes.search()).length, 6);
  });

  test('BankImportParser parses JSON, Excel (.xlsx), and Markdown outlines', () {
    const parser = BankImportParser();
    final jsonRes = parser.parseJsonText('''
[
  {
    "stage": "junior_high",
    "subject": "math",
    "question_type": "single_choice",
    "difficulty": 2,
    "stem": "求解 2x=6",
    "options": ["2", "3", "4"],
    "answer": "B",
    "analysis": "两边同除以2",
    "knowledge_tags": ["一元一次方程"]
  },
  {
    "stage": "junior_high",
    "subject": "math",
    "stem": "缺少答案的题目"
  }
]
''');
    expect(jsonRes.items.length, 1);
    expect(jsonRes.errors.length, 1);
    expect(jsonRes.items.single.knowledgeTags, ['一元一次方程']);

    // Build an in-memory .xlsx spreadsheet
    final excel = Excel.createExcel();
    final sheet = excel[excel.getDefaultSheet()!];
    sheet.appendRow([
      TextCellValue('stage'),
      TextCellValue('subject'),
      TextCellValue('question_type'),
      TextCellValue('difficulty'),
      TextCellValue('stem'),
      TextCellValue('options'),
      TextCellValue('answer'),
      TextCellValue('analysis'),
      TextCellValue('knowledge_tags'),
    ]);
    sheet.appendRow([
      TextCellValue('大学'),
      TextCellValue('数据结构'),
      TextCellValue('判断题'),
      IntCellValue(2),
      TextCellValue('堆排序是稳定排序。'),
      TextCellValue(''),
      TextCellValue('false'),
      TextCellValue('堆排序不稳定。'),
      TextCellValue('排序算法,堆排序'),
    ]);
    final xlsxBytes = Uint8List.fromList(excel.encode()!);
    final excelRes = parser.parseExcelBytes(xlsxBytes);
    expect(excelRes.errors, isEmpty);
    expect(excelRes.items.length, 1);
    expect(excelRes.items.single.stage, 'university');
    expect(excelRes.items.single.questionType, 'judge');
    expect(excelRes.items.single.knowledgeTags, ['排序算法', '堆排序']);

    final cards = parser.parseOutlineOffline('''
# 第一章 极限
- 洛必达法则（核心必考）：适用于 0/0 未定式
- 夹逼准则（了解）：构造上下界函数
''');
    expect(cards.length, 2);
    expect(cards.first.examWeight, 3);
    expect(cards.first.parentName, '第一章 极限');
    expect(cards.last.examWeight, 1);
  });

  test('ExamPaperBuilder produces print-ready HTML with KaTeX, figures, and answer sheet', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final mistakesRepo = DriftMistakeRepository(db);
    final knowledgeRepo = DriftKnowledgeRepository(db);
    final bankRepo = DriftQuestionBankRepository(db);
    await SampleDataSeeder(
      db: db,
      mistakes: mistakesRepo,
      knowledge: knowledgeRepo,
      bank: bankRepo,
    ).seedDemoData();

    final allMistakes = await mistakesRepo.search();
    final allTags = await knowledgeRepo.listTags();
    final html = const ExamPaperBuilder().buildHtml(
      mistakes: allMistakes.take(2).toList(),
      knowledgeCards: allTags.take(2).toList(),
      options: const ExamPaperOptions(
        title: '高数期末冲刺卷',
        subtitle: '测试副标题',
        includeAnswers: true,
        includeNotes: true,
      ),
    );
    expect(html, contains('高数期末冲刺卷'));
    expect(html, contains('katex.min.css'));
    expect(html, contains('考前核心重点速览'));
    expect(html, contains('参考答案与解析'));
    expect(html, contains('window.print()'));
  });
}
