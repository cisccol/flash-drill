import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../database/deck_repository.dart';
import '../import/exam_paper_parser.dart';

class SampleDeckSeeder {
  SampleDeckSeeder({
    required this.db,
    required this.decks,
    SharedPreferencesAsync? preferences,
  }) : _preferences = preferences ?? SharedPreferencesAsync();

  final AppDatabase db;
  final DeckRepository decks;
  final SharedPreferencesAsync _preferences;

  static const seededFlag = 'starter_deck_seeded_v2';
  static const _title = '体验题库 · 数学与通识精选';

  Future<QuestionDeck?> ensureStarterDeckSeeded() async {
    if (await _preferences.getBool(seededFlag) == true) return null;
    final deck = await db.transaction(() async {
      // Include soft-deleted decks so retrying a failed preference write
      // cannot resurrect a starter deck the user removed.
      final existing = await (db.select(db.questionDecks)..limit(1)).get();
      return existing.isEmpty ? _createDeck() : null;
    });
    await _preferences.setBool(seededFlag, true);
    return deck;
  }

  Future<QuestionDeck> seedStarterDeck() async {
    final deck = await _createDeck();
    await _preferences.setBool(seededFlag, true);
    return deck;
  }

  Future<QuestionDeck> _createDeck() => decks.createDeckWithQuestions(
    title: _title,
    category: '体验题库',
    questions: _starterQuestions,
  );
}

const _starterQuestions = [
  ParsedExamQuestion(
    stem: '方程 3x − 7 = 11 的解是多少？',
    options: ['4', '5', '6', '8'],
    answer: 'C',
    analysis: '等式两边加 7，得到 3x = 18。两边再除以 3，得到 x = 6。',
    sectionTitle: '一、单选题',
  ),
  ParsedExamQuestion(
    stem: '直角三角形的两条直角边分别长 6 和 8，斜边长是多少？',
    options: ['7', '10', '12', '14'],
    answer: 'B',
    analysis: '根据勾股定理，斜边的平方为 6² + 8² = 100，取正平方根得 10。',
    sectionTitle: '一、单选题',
  ),
  ParsedExamQuestion(
    stem: '数据 3、5、5、8、14 的中位数是多少？',
    options: ['5', '6', '7', '8'],
    answer: 'A',
    analysis: '数据已按从小到大排列。共有五个数，中位数是第 3 个数，即 5。',
    sectionTitle: '一、单选题',
  ),
  ParsedExamQuestion(
    stem: '函数 y = (x − 2)² + 3 的最小值是多少？',
    options: ['0', '2', '5', '3'],
    answer: 'D',
    analysis: '平方项始终非负，在 x = 2 时等于 0，所以最小值是 3。',
    sectionTitle: '一、单选题',
  ),
  ParsedExamQuestion(
    stem: '等差数列的首项为 4，公差为 3，第 8 项是多少？',
    options: ['22', '25', '28', '31'],
    answer: 'B',
    analysis: '从首项到第 8 项共有 7 次递增，所以第 8 项为 4 + 7 × 3 = 25。',
    sectionTitle: '一、单选题',
  ),
  ParsedExamQuestion(
    stem: '将一枚公平的六面骰子掷一次，点数大于 4 的概率是多少？',
    options: ['1/6', '1/2', '1/3', '2/3'],
    answer: 'C',
    analysis: '6 种点数等可能，其中 5 和 6 符合条件，所以概率为 2/6 = 1/3。',
    sectionTitle: '一、单选题',
  ),
  ParsedExamQuestion(
    stem: '十进制整数 13 的二进制表示是什么？',
    options: ['1001', '1011', '1110', '1101'],
    answer: 'D',
    analysis: '13 = 8 + 4 + 1。按 8、4、2、1 的位权排列，对应的二进制位依次是 1、1、0、1。',
    sectionTitle: '一、单选题',
  ),
  ParsedExamQuestion(
    stem: '国际单位制中，力的单位是什么？',
    options: ['牛顿', '焦耳', '瓦特', '帕斯卡'],
    answer: 'A',
    analysis: '由 F = ma 可知，1 牛顿等于 1 千克米每二次方秒。焦耳、瓦特和帕斯卡分别是能量、功率和压强的单位。',
    sectionTitle: '一、单选题',
  ),
  ParsedExamQuestion(
    stem: '把一晚用于考前复习，放弃的最佳备选活动的价值叫什么？',
    options: ['固定成本', '沉没成本', '机会成本', '交易成本'],
    answer: 'C',
    analysis: '机会成本是选择某一方案时，放弃的最佳备选方案的价值。',
    sectionTitle: '一、单选题',
  ),
  ParsedExamQuestion(
    stem: '要比较两组同学的平均分，哪种图最适合直接比较大小？',
    options: ['两组平均分的条形图', '学号的箱线图', '把两组平均分连成一条时间折线', '各组人数的饼图'],
    answer: 'A',
    analysis: '两组是两个类别，条形图可用同一刻度的条形长度直接比较各组平均分。',
    sectionTitle: '一、单选题',
  ),
  ParsedExamQuestion(
    questionType: 'judge',
    stem: '所有正方形都是矩形。',
    answer: 'true',
    analysis: '矩形的四个角都是直角。正方形满足这个条件，还额外要求四边等长。',
    sectionTitle: '二、判断题',
  ),
  ParsedExamQuestion(
    questionType: 'judge',
    stem: '若两个数的乘积为 0，则这两个数都等于 0。',
    answer: 'false',
    analysis: '乘积为 0 只要求至少一个因数为 0。例如 0 × 3 = 0，但 3 不等于 0。',
    sectionTitle: '二、判断题',
  ),
  ParsedExamQuestion(
    questionType: 'judge',
    stem: '两项变量呈统计相关，就足以说明其中一项导致另一项变化。',
    answer: 'false',
    analysis: '相关性可能由第三个因素造成，也可能来自反向因果或偶然波动。确定因果还需要额外证据。',
    sectionTitle: '二、判断题',
  ),
  ParsedExamQuestion(
    questionType: 'judge',
    stem: '十进制整数可以用二进制记数法表示。',
    answer: 'true',
    analysis: '两者使用不同的位权来表示同一个整数。例如十进制的 6 可写成二进制的 110。',
    sectionTitle: '二、判断题',
  ),
  ParsedExamQuestion(
    questionType: 'multi_choice',
    stem: '哪些整数同时是 2 和 3 的倍数？',
    options: ['12', '15', '18', '20'],
    answer: 'A,C',
    analysis: '2 和 3 的最小公倍数是 6。12 和 18 是 6 的倍数，15 和 20 则不是。',
    sectionTitle: '三、多选题',
  ),
  ParsedExamQuestion(
    questionType: 'multi_choice',
    stem: '下列哪些量在国际单位制中属于基本量？',
    options: ['速度', '长度', '加速度', '时间'],
    answer: 'B,D',
    analysis: '长度和时间是基本量。速度由长度与时间之比导出，加速度由速度的变化量与时间之比导出。',
    sectionTitle: '三、多选题',
  ),
];
