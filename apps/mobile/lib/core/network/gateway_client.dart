import 'package:dio/dio.dart';

import 'gateway_dtos.dart';

class GatewayException implements Exception {
  const GatewayException({
    required this.code,
    required this.message,
    this.requestId,
    this.statusCode,
    this.rateLimit,
    this.rateLimitRemaining,
    this.retryAfter,
  });

  final String code;
  final String message;
  final String? requestId;
  final int? statusCode;
  final int? rateLimit;
  final int? rateLimitRemaining;
  final Duration? retryAfter;

  @override
  String toString() => 'GatewayException($code): $message';
}

class GatewayClient {
  GatewayClient({
    required this.baseUri,
    required this.appToken,
    required this.deviceId,
    Dio? dio,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(minutes: 4),
             ),
           ) {
    if (!isGatewayUri(baseUri)) throw ArgumentError('Invalid gateway base URL');
  }

  final Uri baseUri;
  final String appToken;
  final String deviceId;
  final Dio _dio;

  static bool isGatewayUri(Uri uri) =>
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty &&
      !uri.hasQuery &&
      !uri.hasFragment;

  Future<HealthResponse> health() =>
      _request('GET', 'health', HealthResponse.fromJson);

  Future<OcrResponse> analyze(OcrRequest request) => _post(
    'v1/ocr/analyze',
    request.toJson(),
    OcrRequest.fromJson,
    OcrResponse.fromJson,
  );

  Future<VariantResponse> generateVariants(VariantRequest request) => _post(
    'v1/variants/generate',
    request.toJson(),
    VariantRequest.fromJson,
    VariantResponse.fromJson,
  );

  Future<KnowledgeExtractResponse> extractKnowledge(
    KnowledgeExtractRequest request,
  ) => _post(
    'v1/knowledge/extract',
    request.toJson(),
    KnowledgeExtractRequest.fromJson,
    KnowledgeExtractResponse.fromJson,
  );

  Future<KnowledgeQuizResponse> generateQuiz(KnowledgeQuizRequest request) =>
      _post(
        'v1/knowledge/quiz',
        request.toJson(),
        KnowledgeQuizRequest.fromJson,
        KnowledgeQuizResponse.fromJson,
      );

  Future<ClassifyResponse> classifyBank(ClassifyRequest request) => _post(
    'v1/bank/classify',
    request.toJson(),
    ClassifyRequest.fromJson,
    ClassifyResponse.fromJson,
  );

  Future<T> _post<T>(
    String path,
    JsonObject body,
    Object Function(Object?) check,
    T Function(Object?) parse,
  ) async {
    check(body);
    return _request('POST', path, parse, body: body);
  }

  Future<T> _request<T>(
    String method,
    String path,
    T Function(Object?) parse, {
    JsonObject? body,
  }) async {
    final base = baseUri.path.endsWith('/')
        ? baseUri
        : baseUri.replace(path: '${baseUri.path}/');
    Response<Object?> response;
    try {
      response = await _dio.requestUri<Object?>(
        base.resolve(path),
        data: body,
        options: Options(
          method: method,
          responseType: ResponseType.json,
          contentType: body == null ? null : Headers.jsonContentType,
          followRedirects: false,
          validateStatus: (_) => true,
          headers: {
            if (body != null) 'X-App-Token': appToken,
            if (body != null) 'X-Device-Id': deviceId,
          },
        ),
      );
    } on DioException catch (error) {
      if (error.response case final failed?) throw _httpError(failed);
      throw const GatewayException(
        code: 'connection_error',
        message: 'Could not reach the gateway.',
      );
    }
    if (response.statusCode != 200) throw _httpError(response);
    try {
      return parse(response.data);
    } on FormatException {
      throw GatewayException(
        code: 'invalid_gateway_response',
        message: 'Gateway response did not match the contract.',
        statusCode: response.statusCode,
        requestId: response.headers.value('x-request-id'),
      );
    }
  }

  GatewayException _httpError(Response<Object?> response) {
    final data = response.data;
    final error = data is Map ? data['error'] : null;
    final fields = error is Map ? error : const <String, Object?>{};
    String? text(String field) =>
        fields[field] is String ? fields[field] as String : null;
    int? header(String name) =>
        int.tryParse(response.headers.value(name) ?? '');
    final seconds = header('retry-after');
    return GatewayException(
      code: text('code') ?? 'http_error',
      message: text('message') ?? 'The gateway could not process the request.',
      requestId: text('request_id') ?? response.headers.value('x-request-id'),
      statusCode: response.statusCode,
      rateLimit: header('x-ratelimit-limit'),
      rateLimitRemaining: header('x-ratelimit-remaining'),
      retryAfter: seconds == null ? null : Duration(seconds: seconds),
    );
  }
}
