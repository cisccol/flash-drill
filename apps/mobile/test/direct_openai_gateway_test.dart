import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/core/network/ai_provider_presets.dart';
import 'package:smart_mistake_book/core/network/direct_openai_gateway.dart';
import 'package:smart_mistake_book/core/network/gateway_client.dart';
import 'package:smart_mistake_book/core/network/gateway_dtos.dart';
import 'package:uuid/uuid.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);
  final ResponseBody Function(RequestOptions) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => respond(options);

  @override
  void close({bool force = false}) {}
}

final _testKey = const Uuid().v4();

DirectOpenAiGatewayClient _client(
  ResponseBody Function(RequestOptions) respond, {
  String visionModel = 'vision-model',
  String textModel = 'text-model',
}) => DirectOpenAiGatewayClient(
  baseUri: Uri.parse('https://example.test/vendor/openai/v1'),
  apiKey: _testKey,
  providerName: '测试平台',
  textModel: textModel,
  visionModel: visionModel,
  dio: Dio()..httpClientAdapter = _Adapter(respond),
);

JsonObject _payload(RequestOptions request) => request.data as JsonObject;
JsonObject _message(RequestOptions request, int index) =>
    (_payload(request)['messages'] as List)[index] as JsonObject;

ResponseBody _completion(String? content, {String? reasoning}) =>
    ResponseBody.fromString(
      jsonEncode({
        'choices': [
          {
            'message': {'content': content, 'reasoning_content': reasoning},
          },
        ],
      }),
      200,
    );

ResponseBody _output(JsonObject body) => _completion(jsonEncode(body));

Matcher _gatewayError({String? code, String? message, int? status}) =>
    isA<GatewayException>()
        .having(
          (error) => error.toString(),
          'sanitized error',
          isNot(contains(_testKey)),
        )
        .having((error) => error.statusCode, 'status', status)
        .having((error) => error.code, 'code', code ?? isNotEmpty)
        .having((error) => error.message, 'message', message ?? isNotEmpty);

const _ocrImage = '/9j/2Q==';
const _question = <String, Object?>{
  'question_type': 'short_answer',
  'difficulty': 3,
  'stem': r'求 \(x^2\) 的导数',
  'options': <String>[],
  'answer': r'\(2x\)',
  'analysis': r'由幂函数求导公式得 \[2x\]。',
  'verification_steps': ['核对导数'],
  'knowledge_tags': ['DERIVATIVE'],
};

void main() {
  test('all preset paths survive with and without a trailing slash', () {
    const presetUrls = {
      'aliyun_bailian': 'https://dashscope.aliyuncs.com/compatible-mode/v1',
      'deepseek': 'https://api.deepseek.com/v1',
      'volcengine_ark': 'https://ark.cn-beijing.volces.com/api/v3',
      'zhipu': 'https://open.bigmodel.cn/api/paas/v4',
      'moonshot': 'https://api.moonshot.cn/v1',
      'siliconflow': 'https://api.siliconflow.cn/v1',
      'openai': 'https://api.openai.com/v1',
      'gemini': 'https://generativelanguage.googleapis.com/v1beta/openai',
      'custom': '',
    };
    expect(kAiProviderPresets.map((preset) => preset.id), presetUrls.keys);
    for (final preset in kAiProviderPresets) {
      expect(preset.baseUrl, presetUrls[preset.id]);
      final url = preset.isCustom
          ? 'http://127.0.0.1:11434/v1'
          : preset.baseUrl;
      for (final suffix in ['', '/']) {
        expect(
          DirectOpenAiGatewayClient.chatCompletionsUri(Uri.parse('$url$suffix'))
              .toString(),
          '$url/chat/completions',
        );
      }
    }
    expect(
      DirectOpenAiGatewayClient.chatCompletionsUri(
        Uri.parse('https://example.test'),
      ).path,
      '/chat/completions',
    );
  });

  test(
    'health sends an authenticated POST and accepts reasoning-only choices',
    () async {
      final client = _client((request) {
        expect(request.method, 'POST');
        expect(request.uri.path, '/vendor/openai/v1/chat/completions');
        expect(request.headers['Authorization'], 'Bearer $_testKey');
        expect(request.headers.containsKey('X-App-Token'), isFalse);
        expect(request.contentType, Headers.jsonContentType);
        expect(request.followRedirects, isFalse);
        expect(request.data, {
          'model': 'text-model',
          'messages': [
            {'role': 'user', 'content': 'Reply with OK'},
          ],
          'max_tokens': 8,
          'temperature': 0,
        });
        return _completion(null, reasoning: 'thinking');
      });
      final result = await client.health();
      expect(result.status, 'ok');
      expect(result.provider, '测试平台 (text-model)');
      expect(client.toString(), isNot(contains(_testKey)));
    },
  );

  test(
    'health uses the vision fallback and retries unsupported tuning options',
    () async {
      var calls = 0;
      final client = _client((request) {
        expect(_payload(request)['model'], 'vision-model');
        if (++calls == 1) {
          return ResponseBody.fromString('unsupported tuning', 400);
        }
        expect(_payload(request), isNot(contains('max_tokens')));
        expect(_payload(request), isNot(contains('temperature')));
        return _completion('');
      }, textModel: '');
      expect((await client.health()).provider, '测试平台 (vision-model)');
      expect(calls, 2);
    },
  );

  test('health rejects empty choices', () async {
    final client = _client(
      (_) => ResponseBody.fromString('{"choices":[]}', 200),
    );
    await expectLater(
      client.health(),
      throwsA(_gatewayError(code: 'invalid_provider_response')),
    );
  });

  const errors = {
    401: 'API Key 无效或无权限，请检查是否粘贴完整、前后无多余空格。',
    403: 'API Key 无效或无权限，请检查是否粘贴完整、前后无多余空格。',
    402: '当前平台账户余额不足，请先充值或确认免费额度。',
    404: '接口地址或模型名称不存在，请核对 Base URL 与模型名是否正确。',
    429: '请求过于频繁或额度已用完，请稍后重试或检查平台限额。',
    503: '大模型平台服务暂时异常（HTTP 503），请稍后重试。',
  };
  for (final entry in errors.entries) {
    test('HTTP ${entry.key} maps to safe localized feedback', () async {
      final client = _client(
        (_) => ResponseBody.fromString(
          '<p>Provider echoed $_testKey</p>',
          entry.key,
        ),
      );
      await expectLater(
        client.health(),
        throwsA(_gatewayError(message: entry.value, status: entry.key)),
      );
    });
  }

  test('a redirect is treated as an HTTP error', () async {
    var calls = 0;
    final client = _client((request) {
      calls++;
      expect(request.followRedirects, isFalse);
      return ResponseBody.fromString(
        '',
        307,
        headers: {
          'location': ['https://different.test/'],
        },
      );
    });
    await expectLater(client.health(), throwsA(_gatewayError(status: 307)));
    expect(calls, 1);
  });

  for (final type in [
    DioExceptionType.connectionTimeout,
    DioExceptionType.receiveTimeout,
    DioExceptionType.connectionError,
  ]) {
    test('$type maps to a safe connection error', () async {
      final client = _client(
        (request) => throw DioException(
          requestOptions: request,
          type: type,
          message: 'Adapter diagnostic $_testKey',
        ),
      );
      await expectLater(
        client.health(),
        throwsA(
          _gatewayError(
            code: 'connection_error',
            message: '无法连接到大模型接口，请检查手机网络（OpenAI / Gemini 需对应网络环境）。',
          ),
        ),
      );
    });
  }

  final images = {
    'image/png': base64Encode([0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10]),
    'image/webp': base64Encode(latin1.encode('RIFF1234WEBP')),
    'image/jpeg': _ocrImage,
  };

  for (final entry in images.entries) {
    test(
      'OCR sends ${entry.key} and handles fenced reasoning, LaTeX and enums',
      () async {
        final client = _client((request) {
          expect(_payload(request)['model'], 'vision-model');
          final parts = _message(request, 1)['content'] as List;
          final metadata = jsonDecode((parts.first as Map)['text'] as String);
          expect(metadata, {
            'stage_hint': 'university',
            'existing_tags': ['Derivative'],
          });
          expect(parts.last, {
            'type': 'image_url',
            'image_url': {'url': 'data:${entry.key};base64,${entry.value}'},
          });
          final json = jsonEncode({
            'stage': 'unknown',
            'subject': '数学',
            'difficulty': '99',
            'question_type': 'unknown',
            'stem': r'\(x^2\)',
            'analysis': r'\[2x\]',
            'knowledge_tags': [
              'ｄｅｒｉｖａｔｉｖｅ',
              {'name': 'Derivative', 'is_existing': false},
              {'name': '幂函数', 'is_existing': true},
            ],
          });
          return _completion(
            '<think>draft {"stem":"bad"}</think>\n结果如下\n```json\n$json\n```',
          );
        });
        final result = await client.analyze(
          OcrRequest(
            stageHint: StudyStage.university,
            imageBase64: entry.value,
            existingTags: const ['Derivative'],
          ),
        );
        expect(result.difficulty, 5);
        expect(result.stage, StudyStage.other);
        expect(result.questionType, QuestionType.shortAnswer);
        expect(result.stem, r'$x^2$');
        expect(result.analysis, r'$$2x$$');
        expect(result.knowledgeTags.map((tag) => tag.toJson()), [
          {'name': 'Derivative', 'is_existing': true},
          {'name': '幂函数', 'is_existing': false},
        ]);
      },
    );
  }

  test(
    'OCR and image outlines fail before HTTP when no vision model exists',
    () async {
      final client = _client(
        (_) => fail('Unexpected HTTP request'),
        visionModel: '',
      );
      await expectLater(
        client.analyze(const OcrRequest(imageBase64: _ocrImage)),
        throwsA(_gatewayError(code: 'vision_model_missing')),
      );
      await expectLater(
        client.extractKnowledge(
          const KnowledgeExtractRequest(
            stage: StudyStage.university,
            subject: '数学',
            materialTitle: '期末',
            sourceType: OutlineSourceType.imageOutline,
            imagesBase64: [_ocrImage],
          ),
        ),
        throwsA(_gatewayError(code: 'vision_model_missing')),
      );
    },
  );

  test(
    'OCR retries invalid JSON and redacts a key echoed in content',
    () async {
      var calls = 0;
      final client = _client((request) {
        if (++calls == 1) return _completion('Invalid response $_testKey');
        expect(_message(request, 0)['content'], contains('上次返回的内容不完整'));
        expect(jsonEncode(request.data), isNot(contains(_testKey)));
        final result = jsonEncode({
          'subject': '数学',
          'stem': '求导',
          'confidence_note': _testKey,
        });
        return _completion('结果如下 $result 请核对');
      });
      final result = await client.analyze(
        const OcrRequest(imageBase64: _ocrImage),
      );
      expect(result.stem, '求导');
      expect(jsonEncode(result.toJson()), isNot(contains(_testKey)));
      expect(calls, 2);
    },
  );

  test('repeated malformed completions fail after one retry', () async {
    var calls = 0;
    final client = _client((_) {
      calls++;
      return _completion('invalid $_testKey');
    });
    await expectLater(
      client.analyze(const OcrRequest(imageBase64: _ocrImage)),
      throwsA(_gatewayError(code: 'invalid_provider_response')),
    );
    expect(calls, 2);
  });

  test('variants enforce count, disallow missing figure reuse, and record the fallback model', () async {
    var calls = 0;
    final client = _client((request) {
      expect(_payload(request)['model'], 'vision-model');
      if (++calls == 1) {
        return _output({
          'variants': [_question],
        });
      }
      return _output({
        'variants': [
          {
            ..._question,
            'reuse_original_figure': true,
            'ai_model_used': 'untrusted',
          },
          {..._question, 'stem': '另一题', 'reuse_original_figure': false},
        ],
      });
    }, textModel: '');
    final response = await client.generateVariants(
      const VariantRequest(
        sourceMistake: SourceMistake(
          stage: StudyStage.university,
          subject: '数学',
          questionType: QuestionType.shortAnswer,
          difficulty: 3,
          stem: '求导',
        ),
        count: 2,
        difficultyTarget: 3,
        existingTags: ['Derivative'],
      ),
    );
    expect(response.variants, hasLength(2));
    expect(response.variants.first.stem, r'求 $x^2$ 的导数');
    expect(response.variants.first.knowledgeTags, ['Derivative']);
    expect(response.variants.map((v) => v.reuseOriginalFigure), [false, false]);
    expect(response.variants.map((v) => v.aiModelUsed), [
      'vision-model',
      'vision-model',
    ]);
    expect(calls, 2);
  });

  test('knowledge extraction splits at paragraph boundaries and merges canonical tags', () async {
    final firstParagraph = '幂函数' * 1600;
    final secondParagraph = '导数' * 2200;
    final received = <String>[];
    final client = _client((request) {
      expect(_payload(request)['model'], 'text-model');
      final data = jsonDecode(_message(request, 1)['content'] as String);
      received.add(data['text_content'] as String);
      expect(data['chunk_number'], received.length);
      expect(data['chunk_count'], 2);
      return _output({
        'extracted_tags': [
          {
            'name': received.length == 1 ? 'DERIVATIVE' : 'derivative',
            'parent_name': 'CALCULUS',
            'summary': received.length == 1 ? '定义' : r'求导公式为 \(2x\)',
            'exam_weight': received.length,
            'suggested_question_types': [
              received.length == 1 ? 'judge' : 'short_answer',
            ],
          },
        ],
      });
    });
    final response = await client.extractKnowledge(
      KnowledgeExtractRequest(
        stage: StudyStage.university,
        subject: '数学',
        materialTitle: '期末',
        sourceType: OutlineSourceType.markdown,
        textContent: '$firstParagraph\n\n$secondParagraph',
        existingTags: const ['Derivative', 'Calculus'],
      ),
    );
    expect(received, [firstParagraph, secondParagraph]);
    expect(response.chunkCount, 2);
    expect(response.aiModelUsed, 'text-model');
    final topic = response.extractedTags.single;
    expect(topic.name, 'Derivative');
    expect(topic.parentName, 'Calculus');
    expect(topic.summary, r'求导公式为 $2x$');
    expect(topic.examWeight, 2);
    expect(topic.suggestedQuestionTypes, [
      QuestionType.judge,
      QuestionType.shortAnswer,
    ]);
  });

  test(
    'image outline extraction uses vision and sends images in order',
    () async {
      final client = _client((request) {
        expect(_payload(request)['model'], 'vision-model');
        final parts = _message(request, 1)['content'] as List;
        expect(parts, hasLength(3));
        expect(parts[1].toString(), contains('image/png'));
        expect(parts[2].toString(), contains('image/webp'));
        return _output({'extracted_tags': []});
      });
      final response = await client.extractKnowledge(
        KnowledgeExtractRequest(
          stage: StudyStage.university,
          subject: '数学',
          materialTitle: '期末',
          sourceType: OutlineSourceType.imageOutline,
          imagesBase64: [images['image/png']!, images['image/webp']!],
        ),
      );
      expect(response.aiModelUsed, 'vision-model');
      expect(response.chunkCount, 1);
      expect(response.extractedTags, isEmpty);
    },
  );

  test(
    'quiz retries an unselected topic and canonicalizes selected tags',
    () async {
      var calls = 0;
      final client = _client((request) {
        expect(_payload(request)['model'], 'text-model');
        return _output({
          'questions': [
            {
              ..._question,
              'source_tag_name': ++calls == 1 ? '未知主题' : 'DERIVATIVE',
            },
          ],
        });
      });
      final response = await client.generateQuiz(
        const KnowledgeQuizRequest(
          stage: StudyStage.university,
          subject: '数学',
          knowledgeItems: [
            KnowledgeItem(name: 'Derivative', summary: '求导规则', examWeight: 3),
          ],
          questionTypes: [QuestionType.shortAnswer],
          difficulty: 3,
          count: 1,
        ),
      );
      expect(response.questions.single.sourceTagName, 'Derivative');
      expect(response.questions.single.aiModelUsed, 'text-model');
      expect(response.questions.single.knowledgeTags, ['Derivative']);
      expect(calls, 2);
    },
  );

  test('bank retries duplicate indices, sorts results, preserves metadata and merges tags', () async {
    var calls = 0;
    JsonObject classification(int index) => {
      'index': index,
      'stage': 'junior_high',
      'subject': '数学',
      'question_type': 'judge',
      'difficulty': 2,
      'knowledge_tags': ['derivative', '新标签'],
    };
    final client = _client((request) {
      final data = jsonDecode(_message(request, 1)['content'] as String);
      expect(data['questions'][1]['index'], 1);
      return _output({
        'classifications': [
          classification(1),
          classification(++calls == 1 ? 1 : 0),
        ],
      });
    });
    final response = await client.classifyBank(
      const ClassifyRequest(
        questions: [
          BankClassificationItem(
            stem: '求导',
            stage: StudyStage.university,
            subject: '微积分',
            questionType: QuestionType.shortAnswer,
            difficulty: 5,
            knowledgeTags: ['Derivative', '极限'],
          ),
          BankClassificationItem(stem: '判断'),
        ],
        existingTags: ['Derivative'],
      ),
    );
    expect(response.aiModelUsed, 'text-model');
    expect(response.classifications.map((item) => item.index), [0, 1]);
    final first = response.classifications.first;
    expect(first.stage, StudyStage.university);
    expect(first.subject, '微积分');
    expect(first.questionType, QuestionType.shortAnswer);
    expect(first.difficulty, 5);
    expect(first.knowledgeTags, ['Derivative', '极限', '新标签']);
    expect(response.classifications.last.subject, '数学');
    expect(calls, 2);
  });
}
