import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/core/network/gateway_client.dart';
import 'package:smart_mistake_book/core/network/gateway_dtos.dart';

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.respond);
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

ResponseBody reply(
  JsonObject body, [
  int status = 200,
  Map<String, List<String>> headers = const {},
]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
    ...headers,
  },
);

GatewayClient client(ResponseBody Function(RequestOptions) respond) =>
    GatewayClient(
      baseUri: Uri.parse('https://gateway.example/prefix'),
      appToken: 'trial',
      deviceId: 'device-123',
      dio: Dio()..httpClientAdapter = _MockAdapter(respond),
    );

const _question = {
  'stem': 'Evaluate the integral.',
  'question_type': 'short_answer',
  'difficulty': 3,
  'options': <String>[],
  'answer': '2',
  'analysis': 'Substitute.',
  'knowledge_tags': ['积分'],
};
const _generated = {
  ..._question,
  'verification_steps': ['Differentiate the result.'],
  'ai_model_used': 'mock',
};
const _headers = {
  'x-ratelimit-limit': ['10'],
  'x-ratelimit-remaining': ['0'],
  'retry-after': ['45'],
};

void main() {
  test(
    'all six endpoints serialize contract fields and decode typed responses',
    () async {
      final paths = <String>[];
      final gateway = client((request) {
        final path = request.uri.path;
        expect(request.uri.host, 'gateway.example');
        expect(path, startsWith('/prefix/'));
        paths.add(path);
        if (request.method == 'GET') {
          expect(path, '/prefix/health');
          expect(request.headers.containsKey('X-App-Token'), isFalse);
          expect(request.headers.containsKey('X-Device-Id'), isFalse);
          return reply({'status': 'ok'});
        }
        expect(request.method, 'POST');
        expect(request.headers['X-App-Token'], 'trial');
        expect(request.headers['X-Device-Id'], 'device-123');
        expect(request.contentType, Headers.jsonContentType);
        final payload = request.data as Map<String, Object?>;
        switch (path) {
          case '/prefix/v1/ocr/analyze':
            expect(payload, {
              'image_base64': '/9j/2Q==',
              'stage_hint': 'university',
              'existing_tags': ['积分'],
            });
            return reply({
              ..._question,
              'stage': 'university',
              'subject': '高等数学上',
              'knowledge_tags': [
                {'name': '积分', 'is_existing': true},
              ],
              'has_figure': false,
              'confidence_note': '',
            });
          case '/prefix/v1/variants/generate':
            expect(payload['count'], 1);
            expect(payload['difficulty_target'], 3);
            final source = payload['source_mistake'] as Map;
            expect(source['question_type'], 'short_answer');
            expect(source['has_figure'], isTrue);
            return reply({
              'variants': [
                {..._generated, 'reuse_original_figure': true},
              ],
            });
          case '/prefix/v1/knowledge/extract':
            expect(payload['material_title'], '期末');
            expect(payload['source_type'], 'image_outline');
            expect(payload['images_base64'], ['/9j/2Q==']);
            return reply({
              'extracted_tags': [
                {
                  'name': '积分',
                  'parent_name': null,
                  'summary': '定积分换元',
                  'exam_weight': 3,
                  'suggested_question_types': ['short_answer'],
                },
              ],
              'chunk_count': 1,
              'ai_model_used': 'mock',
            });
          case '/prefix/v1/knowledge/quiz':
            expect(payload['knowledge_items'], [
              {'name': '积分', 'summary': '定积分换元', 'exam_weight': 3},
            ]);
            expect(payload['question_types'], ['short_answer']);
            return reply({
              'questions': [
                {..._generated, 'source_tag_name': '积分'},
              ],
            });
          case '/prefix/v1/bank/classify':
            expect((payload['questions'] as List).single, {
              'stem': 'Evaluate the integral.',
              'external_id': 'local-row',
              'options': [],
              'answer': '',
              'analysis': '',
              'knowledge_tags': [],
            });
            return reply({
              'classifications': [
                {
                  'index': 0,
                  'stage': 'university',
                  'subject': '高等数学上',
                  'question_type': 'short_answer',
                  'difficulty': 3,
                  'knowledge_tags': ['积分'],
                },
              ],
              'ai_model_used': 'mock',
            });
          default:
            throw StateError('Unexpected path: $path');
        }
      });

      expect((await gateway.health()).status, 'ok');
      final ocr = await gateway.analyze(
        const OcrRequest(
          imageBase64: '/9j/2Q==',
          stageHint: StudyStage.university,
          existingTags: ['积分'],
        ),
      );
      expect(ocr.knowledgeTags.single.isExisting, isTrue);
      expect(ocr.subject, '高等数学上');
      final variants = await gateway.generateVariants(
        const VariantRequest(
          sourceMistake: SourceMistake(
            stage: StudyStage.university,
            subject: '高等数学上',
            questionType: QuestionType.shortAnswer,
            difficulty: 3,
            stem: 'Evaluate the integral.',
            hasFigure: true,
          ),
          count: 1,
          difficultyTarget: 3,
        ),
      );
      expect(variants.variants.single.reuseOriginalFigure, isTrue);
      expect(variants.variants.single.verificationSteps, [
        'Differentiate the result.',
      ]);
      final extracted = await gateway.extractKnowledge(
        const KnowledgeExtractRequest(
          stage: StudyStage.university,
          subject: '高等数学上',
          materialTitle: '期末',
          sourceType: OutlineSourceType.imageOutline,
          imagesBase64: ['/9j/2Q=='],
        ),
      );
      expect(extracted.extractedTags.single.parentName, isNull);
      expect(
        extracted.extractedTags.single.toJson(),
        containsPair('parent_name', null),
      );
      final quiz = await gateway.generateQuiz(
        const KnowledgeQuizRequest(
          stage: StudyStage.university,
          subject: '高等数学上',
          knowledgeItems: [
            KnowledgeItem(name: '积分', summary: '定积分换元', examWeight: 3),
          ],
          questionTypes: [QuestionType.shortAnswer],
          difficulty: 3,
          count: 1,
        ),
      );
      expect(quiz.questions.single.sourceTagName, '积分');
      expect(quiz.questions.single.aiModelUsed, 'mock');
      final classified = await gateway.classifyBank(
        const ClassifyRequest(
          questions: [
            BankClassificationItem(
              stem: 'Evaluate the integral.',
              externalId: 'local-row',
            ),
          ],
        ),
      );
      expect(classified.classifications.single.index, 0);
      expect(classified.classifications.single.stage, StudyStage.university);
      expect(paths.length, 6);
    },
  );

  for (final (status, code) in [
    (401, 'unauthorized'),
    (429, 'rate_limit_exceeded'),
    (502, 'invalid_provider_response'),
  ]) {
    test(
      'parses $status gateway error envelope and request metadata',
      () async {
        final gateway = client(
          (_) => reply(
            {
              'error': {
                'code': code,
                'message': 'Gateway error',
                'request_id': 'request-$status',
              },
            },
            status,
            status == 429 ? _headers : {},
          ),
        );
        await expectLater(
          gateway.analyze(const OcrRequest(imageBase64: '/9j/2Q==')),
          throwsA(
            isA<GatewayException>()
                .having((e) => e.code, 'code', code)
                .having((e) => e.statusCode, 'statusCode', status)
                .having((e) => e.requestId, 'requestId', 'request-$status')
                .having(
                  (e) => e.rateLimitRemaining,
                  'limit',
                  status == 429 ? 0 : null,
                )
                .having(
                  (e) => e.retryAfter,
                  'retryAfter',
                  status == 429 ? const Duration(seconds: 45) : null,
                ),
          ),
        );
      },
    );
  }

  test(
    'invalid local JSON and malformed model responses fail with typed errors',
    () async {
      final gateway = client((_) => reply({'status': false}));
      await expectLater(
        gateway.health(),
        throwsA(
          isA<GatewayException>().having(
            (e) => e.code,
            'code',
            'invalid_gateway_response',
          ),
        ),
      );
      await expectLater(
        gateway.analyze(const OcrRequest(imageBase64: 'bad')),
        throwsFormatException,
      );
      expect(
        () => KnowledgeExtractRequest.fromJson({
          'stage': 'university',
          'subject': 'cs',
          'material_title': 'Review',
          'source_type': 'markdown',
        }),
        throwsFormatException,
      );
      expect(
        () => BankClassificationItem.fromJson({
          'stem': 'Question',
          'extra': true,
        }),
        throwsFormatException,
      );
      expect(
        () => ExtractedTag.fromJson({
          'name': 'Tag',
          'exam_weight': 3,
          'summary': 'Review',
          'suggested_question_types': [],
        }),
        throwsFormatException,
      );
      expect(
        () => VariantRequest.fromJson({
          'source_mistake': {
            'stage': 'university',
            'subject': 'math',
            'question_type': 'essay',
            'difficulty': 2,
            'stem': 'Question',
          },
          'count': 6,
        }),
        throwsFormatException,
      );
    },
  );
}
