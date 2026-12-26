import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/core/import/docx_text_extractor.dart';
import 'package:smart_mistake_book/core/import/exam_paper_parser.dart';

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

Uint8List _docx(String xml, {String path = 'word/document.xml'}) {
  final payload = _bytes(xml);
  final file = ArchiveFile(path, payload.length, payload);
  return Uint8List.fromList(ZipEncoder().encode(Archive()..addFile(file))!);
}

void main() {
  const parser = ExamPaperParser();

  test(
    'recognizes Chinese headings and cleans choice and judge parentheses',
    () {
      final result = parser.parsePlainText('''
模拟试卷
一、单选题
1. 下列说法正确的是（ B ）
A. 甲
B、乙
C) 丙
（D）丁
二、多项选择题
2、下列属于的是（BAC）
A. 苹果 B. 香蕉 C. 橘子 D. 西瓜
三、判断题（每题2分，共20分）
3. 地球是圆的。（√）
判断题
4. 1+1=3 (×)
【判断题】
5、太阳从西边升起（错）
（一）选择题
6、函数定义域为(A)。
第一部分 填空题
7、两倍的3是____。参考答案：6
简答题
8、说明原因。标准答案：条件不足。
''');
      expect(result.warnings, isEmpty);
      final questions = result.questions;
      expect(questions.map((q) => q.answer), [
        'B',
        'A,B,C',
        'true',
        'false',
        'false',
        'A',
        '6',
        '条件不足。',
      ]);
      expect(questions.map((q) => q.questionType), [
        'single_choice',
        'multi_choice',
        'judge',
        'judge',
        'judge',
        'single_choice',
        'fill_blank',
        'short_answer',
      ]);
      expect(questions.map((q) => q.sectionTitle), [
        '一、单选题',
        '二、多项选择题',
        '三、判断题（每题2分，共20分）',
        '判断题',
        '【判断题】',
        '（一）选择题',
        '第一部分 填空题',
        '简答题',
      ]);
      expect(questions.take(6).map((q) => q.stem), [
        '下列说法正确的是(  )',
        '下列属于的是(  )',
        '地球是圆的。(  )',
        '1+1=3 (  )',
        '太阳从西边升起(  )',
        '函数定义域为(  )。',
      ]);
      expect(questions[0].options, ['甲', '乙', '丙', '丁']);
      expect(questions[1].options, ['苹果', '香蕉', '橘子', '西瓜']);
      expect(parser.parsePlainText('单选题\n判断题\n简答题').questions, isEmpty);
    },
  );

  test('recognizes an isolated judge mark and letter-coded judge options', () {
    final result = parser.parsePlainText('''
判断题
1. 地球是圆的。
（√）
2. 月球自行发光（B）
A. 正确
B. 错误
''');
    expect(result.questions.map((q) => q.stem), ['地球是圆的。\n(  )', '月球自行发光(  )']);
    expect(result.questions.map((q) => q.answer), ['true', 'false']);
    expect(result.questions.every((q) => q.options.isEmpty), isTrue);
  });

  test(
    'cleans unnumbered judge statements and supports canonical judge tokens',
    () {
      final result = parser.parsePlainText('''
判断题
水的化学式是H2O（对）
太阳从西边升起（错误）
空气含有氮气（正确）
直角等于九十度（T）
一周有八天（F）
正方形是矩形【√】
每年都有366天 【错】
地球围绕太阳公转 √
月球自行发光 ×
''');
      expect(result.questions.map((q) => q.answer), [
        'true',
        'false',
        'true',
        'true',
        'false',
        'true',
        'false',
        'true',
        'false',
      ]);
      expect(result.questions.map((q) => q.stem), [
        '水的化学式是H2O(  )',
        '太阳从西边升起(  )',
        '空气含有氮气(  )',
        '直角等于九十度(  )',
        '一周有八天(  )',
        '正方形是矩形',
        '每年都有366天',
        '地球围绕太阳公转',
        '月球自行发光',
      ]);
      for (final (token, canonical) in [
        ('√', 'true'),
        ('✓', 'true'),
        ('对', 'true'),
        ('正确', 'true'),
        ('T', 'true'),
        ('true', 'true'),
        ('是', 'true'),
        ('×', 'false'),
        ('✗', 'false'),
        ('✕', 'false'),
        ('错', 'false'),
        ('错误', 'false'),
        ('F', 'false'),
        ('false', 'false'),
        ('否', 'false'),
      ]) {
        final question = parser.normalizeQuestion(
          ParsedExamQuestion(
            questionType: 'judge',
            stem: '一条陈述',
            options: ['正确', '错误'],
            answer: token,
          ),
        );
        expect(question.answer, canonical, reason: token);
        expect(question.options, isEmpty);
      }
    },
  );

  test('splits same-line explicit fields and option formats without splitting words', () {
    final result = parser.parsePlainText('''
1、选择正确的品牌？A、Apple  B、Banana  C、C. Cherry  D、Django 答案：c  解析：其中一个选项含有 C 作为单词的一部分。
2. 下面哪个是编程语言？ A) Dart  (B) Excel  （C）ABC  [答案]a [解析]它可用于 Flutter。
3. 选择一个数字 # Dart
A. 1  B. 2  C. 3
【答案】b 【解析】第二个。
4. 什么是代数？ Answer: 用符号研究数学关系。 详解：符号可以表示未知量。
5. 选一个词 正确答案：A
A. 吉他
B. 香蕉
6. 再选一个词
A. 洋葱
B. 柠檬
答案：
B
答案解析：逐项核对。
''');
    final questions = result.questions;
    expect(questions.map((q) => q.stem), [
      '选择正确的品牌？',
      '下面哪个是编程语言？',
      '选择一个数字 # Dart',
      '什么是代数？',
      '选一个词',
      '再选一个词',
    ]);
    expect(questions[0].options, ['Apple', 'Banana', 'Cherry', 'Django']);
    expect(questions[1].options, ['Dart', 'Excel', 'ABC']);
    expect(questions[2].options, ['1', '2', '3']);
    expect(questions[4].options, ['吉他', '香蕉']);
    expect(questions[5].options, ['洋葱', '柠檬']);
    expect(questions.map((q) => q.answer), [
      'C',
      'A',
      'B',
      '用符号研究数学关系。',
      'A',
      'B',
    ]);
    expect(questions[1].analysis, '它可用于 Flutter。');
    expect(questions[3].analysis, '符号可以表示未知量。');
    expect(questions[5].analysis, '逐项核对。');
    for (final q in questions) {
      expect(
        [q.stem, ...q.options].join(' '),
        isNot(matches(r'答案[:：]|解析[:：]')),
      );
    }
  });

  test(
    'backfills detached numbered answer keys by original number and section',
    () {
      final result = parser.parsePlainText('''
一、单选题
1、这是第一题。
2、这是第二题。 答案：D
3、这是第三题。
4、这是第四题。
5、这是第五题。
二、判断题
1、第一条陈述。
2、第二条陈述。
3、第三条陈述。
4、第四条陈述。
三、多项选择题
1、练习甲
2、练习乙
参考答案
（一）选择题
1-5 ABCDA
二、判断题
1、√ 2、× 3、对 4、错
三、多项选择题
1.(A) 2.(BC)
''');
      expect(result.detectedAnswerKeyCount, 11);
      expect(result.questions.map((q) => q.answer), [
        'A',
        'D',
        'C',
        'D',
        'A',
        'true',
        'false',
        'true',
        'false',
        'A',
        'B,C',
      ]);
      expect(result.questions[9].questionType, 'single_choice');
      expect(result.questions[10].questionType, 'multi_choice');
      expect(result.questions[1].stem, '这是第二题。');
    },
  );

  test('supports inline detached answers and sequential fallback', () {
    final result = parser.parsePlainText('''
11. 练习一
12. 练习二
13. 练习三
14. 练习四
答案：1.A 2.B 3.C 4.D
''');
    expect(result.detectedAnswerKeyCount, 4);
    expect(result.questions.map((q) => q.answer), ['A', 'B', 'C', 'D']);
    expect(result.questions.map((q) => q.questionType).toSet(), {
      'single_choice',
    });
  });

  test(
    'reads xlsx headers, mixed separate option columns and combined options',
    () {
      final excel = Excel.createExcel();
      final sheet = excel['Sheet1'];
      void row(List<String> cells) =>
          sheet.appendRow(cells.map(TextCellValue.new).toList());
      row(['试卷标题']);
      row([
        '题目',
        '题型',
        '选项A',
        '选项Ｂ',
        'C',
        '选项D',
        'E',
        'F',
        '正确答案',
        '答案解析',
        '分类',
        '选项',
      ]);
      row([
        '选出答案（BA）',
        '多选题',
        'A. A1',
        'B、B1',
        'C) C1',
        '（D）D1',
        'E1',
        'F1',
        'b, a',
        '逐一核实。',
        '基础',
      ]);
      row([
        '哪一项合适？',
        '单选题',
        '',
        '',
        '',
        '',
        '',
        '',
        'c',
        '',
        '',
        'A. 甲||B. 乙||C. 丙||D. 丁',
      ]);
      row(['再做一次选择', '单选题', '', '', '', '', '', '', 'b', '', '', '甲;乙\n丙；丁']);
      final result = parser.parseFileBytes(
        fileName: '试卷.XLSX',
        bytes: Uint8List.fromList(excel.encode()!),
      );
      expect(result.warnings, isEmpty);
      expect(result.questions[0].options, ['A1', 'B1', 'C1', 'D1', 'E1', 'F1']);
      expect(result.questions[0].answer, 'A,B');
      expect(result.questions[0].analysis, '逐一核实。');
      expect(result.questions[0].sectionTitle, '基础');
      expect(result.questions[0].stem, '选出答案(  )');
      expect(result.questions[1].options, ['甲', '乙', '丙', '丁']);
      expect(result.questions[2].options, ['甲', '乙', '丙', '丁']);
    },
  );

  test('normalizes JSON list and wrapper imports', () {
    final data = [
      {
        'stem': '一道选择题 (BAC) 答案：BAC 解析：核对选项。',
        'options': ['A. 一', 'B. 二', 'C. 三', 'D. 四'],
      },
      {
        '题干': '陈述成立吗【√】',
        '章节': '判断题',
        '选项': ['正确', '错误'],
      },
      {
        'stem': r'计算 \(f(a)\) 的值。',
        'question_type': 'short_answer',
        'answer': 'A',
      },
    ];
    for (final envelope in [
      data,
      {'questions': data},
      {'title': '试卷', 'questions': data},
    ]) {
      final result = parser.parseJsonText(jsonEncode(envelope));
      expect(result.warnings, isEmpty);
      expect(result.questions[0].stem, '一道选择题 (  )');
      expect(result.questions[0].analysis, '核对选项。');
      expect(result.questions[0].answer, 'A,B,C');
      expect(result.questions[1].stem, '陈述成立吗');
      expect(result.questions[1].answer, 'true');
      expect(result.questions[1].options, isEmpty);
      expect(result.questions[2].answer, 'A');
      expect(result.questions[2].stem, r'计算 \(f(a)\) 的值。');
    }
    expect(
      () => parser.parseJsonText('{"title":"空试卷"}'),
      throwsFormatException,
    );
  });

  test('dispatches UTF-8 markdown, txt and quoted CSV imports', () {
    for (final extension in ['md', 'txt']) {
      final question = parser
          .parseFileBytes(
            fileName: '试卷.$extension',
            bytes: _bytes('## 判断题\n1. 陈述。（×）'),
          )
          .questions
          .single;
      expect(question.answer, 'false');
      expect(question.sectionTitle, '判断题');
    }
    final csv = parser.parseFileBytes(
      fileName: '试卷.csv',
      bytes: _bytes(
        '\uFEFF题干,选项,答案,题型\r\n"甲,乙都正确？（B,A）","甲\n乙", "B,A",多选题'.replaceAll(
          ', "',
          ',"',
        ),
      ),
    );
    expect(csv.questions.single.stem, '甲,乙都正确？(  )');
    expect(csv.questions.single.answer, 'A,B');
    expect(csv.questions.single.options, ['甲', '乙']);
  });

  test(
    'reads Word runs, paragraphs, entities, tabs and explicit line breaks',
    () {
      final bytes = _docx(
        '''
<?xml version="1.0" encoding="UTF-8"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p w:rsidR="1"><w:r><w:t>【判断题】</w:t></w:r></w:p>
    <w:p><w:r><w:t>1. A &lt; B &amp; B &gt; A</w:t></w:r><w:r><w:tab/><w:t xml:space="preserve">&quot;&apos;&#20013;&#x6587;&#x1F34E;</w:t><w:t>（√）</w:t><w:br w:type="textWrapping"/><w:t>解析：按题意判断。</w:t></w:r></w:p>
  </w:body>
</w:document>
'''
            .trim(),
      );
      expect(
        DocxTextExtractor.extractText(bytes),
        '【判断题】\n1. A < B & B > A "\'中文🍎（√）\n解析：按题意判断。',
      );
      final question = parser
          .parseFileBytes(fileName: '试卷.docx', bytes: bytes)
          .questions
          .single;
      expect(question.stem, 'A < B & B > A "\'中文🍎(  )');
      expect(question.answer, 'true');
      expect(question.analysis, '按题意判断。');
    },
  );

  test('reports a clear Chinese error for invalid or malformed DOCX', () {
    for (final bytes in [
      _bytes('not a zip'),
      _docx('<x/>', path: 'wrong.xml'),
      _docx('<w:document><w:p></w:document>'),
    ]) {
      expect(
        () => DocxTextExtractor.extractText(bytes),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('未加密'),
          ),
        ),
      );
    }
  });
}
