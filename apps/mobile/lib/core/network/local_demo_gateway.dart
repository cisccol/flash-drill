import '../../features/bank/bank_import_parser.dart';
import 'gateway_client.dart';
import 'gateway_dtos.dart';

/// Built-in offline demo AI client used on mobile preview builds when no live
/// AI gateway URL has been configured yet. Clearly labels every response as
/// demo output and is bypassed the moment a real gateway URL is saved.
class LocalDemoGatewayClient extends GatewayClient {
  LocalDemoGatewayClient()
    : super(
        baseUri: Uri.parse('http://localhost:8000'),
        appToken: 'offline-demo',
        deviceId: 'offline-demo-device',
      );

  static const _demoModel = '离线演示模式';

  @override
  Future<HealthResponse> health() async => const HealthResponse();

  @override
  Future<OcrResponse> analyze(OcrRequest request) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final stage = request.stageHint ?? StudyStage.juniorHigh;
    final subject = request.subjectHint ?? 'math';
    final reuseTag = request.existingTags.isNotEmpty
        ? request.existingTags.first
        : '一元二次方程';
    return OcrResponse(
      stage: stage,
      subject: subject,
      questionType: QuestionType.singleChoice,
      difficulty: 3,
      stem: r'【演示识图样例】已知一元二次方程 $x^2 - 5x + 6 = 0$，它的两个实数根分别是多少？',
      options: const [
        r'$x_1 = 2,\ x_2 = 3$',
        r'$x_1 = -2,\ x_2 = -3$',
        r'$x_1 = 1,\ x_2 = 6$',
        r'$x_1 = -1,\ x_2 = 6$',
      ],
      answer: 'A',
      analysis:
          r'因式分解得 $(x - 2)(x - 3) = 0$，所以 $x_1 = 2,\ x_2 = 3$。选 **A**。',
      knowledgeTags: [
        OcrTag(
          name: reuseTag,
          isExisting: request.existingTags.contains(reuseTag),
        ),
      ],
      hasFigure: false,
      confidenceNote: '当前为安卓体验版离线演示模式（返回示例题目）。以后在「设置」填入真实 AI 网关后即可精准识别任意拍照题目。',
    );
  }

  @override
  Future<VariantResponse> generateVariants(VariantRequest request) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final source = request.sourceMistake;
    final diff = request.difficultyTarget ?? source.difficulty;
    final tags = source.knowledgeTags.isEmpty
        ? ['同类专项练习']
        : source.knowledgeTags;
    final variants = <Variant>[];
    for (var i = 0; i < request.count; i++) {
      final n = i + 2;
      final qType = source.questionType;
      if (qType == QuestionType.singleChoice) {
        variants.add(
          Variant(
            questionType: QuestionType.singleChoice,
            difficulty: diff,
            stem:
                '【演示变式 ${i + 1}】围绕「${tags.first}」巩固练习：若函数 \$y = (x - $n)^2 + ${n + 1}\$ 在实数范围内取最小值，其最小值为多少？',
            options: [
              '\$${n + 1}\$',
              '\$$n\$',
              '\$${n - 1}\$',
              '\$${n + 2}\$',
            ],
            answer: 'A',
            analysis:
                '因为 \$(x - $n)^2 \\ge 0\$，当 \$x = $n\$ 时取得最小值 \$${n + 1}\$。选 **A**。（注：当前为离线演示模式生成的示例变式）',
            verificationSteps: ['代入 \$x = $n\$ 验算得 \$y = ${n + 1}\$。'],
            knowledgeTags: tags,
            reuseOriginalFigure: false,
            aiModelUsed: _demoModel,
          ),
        );
      } else if (qType == QuestionType.judge) {
        variants.add(
          Variant(
            questionType: QuestionType.judge,
            difficulty: diff,
            stem: '【演示变式 ${i + 1}】判断正误：应用「${tags.first}」相关结论前，应先核对题干给定的适用条件与边界范围。',
            options: const [],
            answer: 'true',
            analysis: '正确！多数易错题都出在忽略定理/算法的前置条件。（当前为离线演示模式）',
            verificationSteps: ['核对适用条件即可验证结论成立。'],
            knowledgeTags: tags,
            reuseOriginalFigure: false,
            aiModelUsed: _demoModel,
          ),
        );
      } else {
        variants.add(
          Variant(
            questionType: QuestionType.shortAnswer,
            difficulty: diff,
            stem:
                '【演示变式 ${i + 1}】结合「${tags.first}」思路，求解方程 \$2x + ${n * 2} = ${n * 6}\$ 并写出验算过程。',
            options: const [],
            answer: '\$x = ${n * 2}\$',
            analysis:
                '移项得 \$2x = ${n * 4}\$，两边同除以 \$2\$ 得 \$x = ${n * 2}\$。（当前为离线演示模式）',
            verificationSteps: ['代回左边：\$2(${n * 2}) + ${n * 2} = ${n * 6}\$，等式成立。'],
            knowledgeTags: tags,
            reuseOriginalFigure: false,
            aiModelUsed: _demoModel,
          ),
        );
      }
    }
    return VariantResponse(variants: variants);
  }

  @override
  Future<KnowledgeExtractResponse> extractKnowledge(
    KnowledgeExtractRequest request,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    const parser = BankImportParser();
    final text = request.textContent?.trim() ?? '';
    final parsed = text.isEmpty
        ? const <ParsedKnowledgeCard>[]
        : parser.parseOutlineOffline(text);
    final extracted = parsed.isNotEmpty
        ? [
            for (final card in parsed)
              ExtractedTag(
                name: card.name,
                parentName: card.parentName,
                summary: card.summary,
                examWeight: card.examWeight,
                suggestedQuestionTypes: const [
                  QuestionType.singleChoice,
                  QuestionType.shortAnswer,
                ],
              ),
          ]
        : [
            ExtractedTag(
              name: '${request.materialTitle} · 核心考点 1',
              parentName: null,
              summary: '当前为离线演示模式根据图片清单生成的示例卡片。接入真实 AI 网关后可自动识别整页手写/PPT 重点。',
              examWeight: 3,
              suggestedQuestionTypes: const [
                QuestionType.singleChoice,
                QuestionType.shortAnswer,
              ],
            ),
          ];
    return KnowledgeExtractResponse(
      extractedTags: extracted,
      chunkCount: 1,
      aiModelUsed: _demoModel,
    );
  }

  @override
  Future<KnowledgeQuizResponse> generateQuiz(
    KnowledgeQuizRequest request,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    final questions = <QuizQuestion>[];
    for (var i = 0; i < request.count; i++) {
      final item = request.knowledgeItems[i % request.knowledgeItems.length];
      final qType = request.questionTypes[i % request.questionTypes.length];
      if (qType == QuestionType.singleChoice) {
        questions.add(
          QuizQuestion(
            sourceTagName: item.name,
            questionType: QuestionType.singleChoice,
            difficulty: request.difficulty,
            stem: '【期末自测演示】关于「${item.name}」，以下哪一项与复习要点一致？',
            options: [
              item.summary.length > 90
                  ? '${item.summary.substring(0, 90)}…'
                  : item.summary,
              '使用该结论时无需检查适用前提或边界条件',
              '该知识点与当前课程考核无关',
            ],
            answer: 'A',
            analysis: '核对核心要点：\n${item.summary}\n\n（当前为离线演示模式）',
            verificationSteps: ['对照导入的知识点摘要核对即可。'],
            knowledgeTags: [item.name],
            aiModelUsed: _demoModel,
          ),
        );
      } else if (qType == QuestionType.judge) {
        questions.add(
          QuizQuestion(
            sourceTagName: item.name,
            questionType: QuestionType.judge,
            difficulty: request.difficulty,
            stem: '【期末自测演示】判断正误：复习「${item.name}」时，必须同时掌握其核心公式/定义与易错适用条件。',
            options: const [],
            answer: 'true',
            analysis: '正确！以下是该重点摘要：\n${item.summary}',
            verificationSteps: ['对照重点卡片核对成立。'],
            knowledgeTags: [item.name],
            aiModelUsed: _demoModel,
          ),
        );
      } else {
        questions.add(
          QuizQuestion(
            sourceTagName: item.name,
            questionType: QuestionType.shortAnswer,
            difficulty: request.difficulty,
            stem: '【期末自测演示】请不看笔记，口述或默写「${item.name}」的核心要点与常见易错提醒。',
            options: const [],
            answer: '对照下方要点自评掌握程度',
            analysis: item.summary,
            verificationSteps: ['对照原要点逐条检查是否遗漏关键条件。'],
            knowledgeTags: [item.name],
            aiModelUsed: _demoModel,
          ),
        );
      }
    }
    return KnowledgeQuizResponse(questions: questions);
  }

  @override
  Future<ClassifyResponse> classifyBank(ClassifyRequest request) async {
    return ClassifyResponse(
      classifications: [
        for (var i = 0; i < request.questions.length; i++)
          ClassifiedQuestion(
            index: i,
            stage: request.questions[i].stage ?? StudyStage.other,
            subject: request.questions[i].subject ?? 'other',
            questionType:
                request.questions[i].questionType ?? QuestionType.shortAnswer,
            difficulty: request.questions[i].difficulty ?? 3,
            knowledgeTags: request.questions[i].knowledgeTags.isEmpty
                ? const ['综合练习']
                : request.questions[i].knowledgeTags,
          ),
      ],
      aiModelUsed: _demoModel,
    );
  }
}
