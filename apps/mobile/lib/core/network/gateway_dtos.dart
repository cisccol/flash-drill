/// Typed payloads for the Phase 1 JSON contracts in contracts/.
library;

part 'gateway_json.dart';

typedef JsonObject = Map<String, Object?>;

enum StudyStage {
  primary('primary'),
  juniorHigh('junior_high'),
  seniorHigh('senior_high'),
  university('university'),
  other('other');

  const StudyStage(this.wire);
  final String wire;

  static StudyStage parse(Object? value) =>
      _wireEnum(values, value, (entry) => entry.wire);
}

enum QuestionType {
  singleChoice('single_choice'),
  multiChoice('multi_choice'),
  judge('judge'),
  fillBlank('fill_blank'),
  shortAnswer('short_answer'),
  essay('essay');

  const QuestionType(this.wire);
  final String wire;

  static QuestionType parse(Object? value) =>
      _wireEnum(values, value, (entry) => entry.wire);
}

enum OutlineSourceType {
  pasteText('paste_text'),
  markdown('markdown'),
  txt('txt'),
  excel('excel'),
  imageOutline('image_outline');

  const OutlineSourceType(this.wire);
  final String wire;

  static OutlineSourceType parse(Object? value) =>
      _wireEnum(values, value, (entry) => entry.wire);
}

final class HealthResponse {
  const HealthResponse({this.provider});
  final String? provider;
  String get status => 'ok';
  factory HealthResponse.fromJson(Object? value) {
    final json = _object(value, const {'status'});
    if (json['status'] != 'ok') {
      throw const FormatException('Invalid health status');
    }
    return const HealthResponse();
  }
  JsonObject toJson() => {'status': status};
}

final class SourceMistake {
  const SourceMistake({
    required this.stage,
    required this.subject,
    required this.questionType,
    required this.difficulty,
    required this.stem,
    this.options = const [],
    this.answer = '',
    this.analysis = '',
    this.knowledgeTags = const [],
    this.hasFigure = false,
  });

  final StudyStage stage;
  final String subject;
  final QuestionType questionType;
  final int difficulty;
  final String stem;
  final List<String> options;
  final String answer;
  final String analysis;
  final List<String> knowledgeTags;
  final bool hasFigure;

  factory SourceMistake.fromJson(Object? value) {
    final json = _object(value, const {
      'stage',
      'subject',
      'question_type',
      'difficulty',
      'stem',
      'options',
      'answer',
      'analysis',
      'knowledge_tags',
      'has_figure',
    });
    return SourceMistake(
      stage: StudyStage.parse(json['stage']),
      subject: _nonBlank(json['subject']),
      questionType: QuestionType.parse(json['question_type']),
      difficulty: _integer(json['difficulty'], min: 1, max: 5),
      stem: _nonBlank(json['stem']),
      options: json.containsKey('options')
          ? _list(json['options'], (item) => _nonBlank(item))
          : const [],
      answer: json.containsKey('answer') ? _typed<String>(json['answer']) : '',
      analysis: json.containsKey('analysis')
          ? _typed<String>(json['analysis'])
          : '',
      knowledgeTags: json.containsKey('knowledge_tags')
          ? _list(json['knowledge_tags'], (item) => _nonBlank(item))
          : const [],
      hasFigure: json.containsKey('has_figure')
          ? _typed<bool>(json['has_figure'])
          : false,
    );
  }

  JsonObject toJson() => {
    'stage': stage.wire,
    'subject': subject,
    'question_type': questionType.wire,
    'difficulty': difficulty,
    'stem': stem,
    'options': options,
    'answer': answer,
    'analysis': analysis,
    'knowledge_tags': knowledgeTags,
    'has_figure': hasFigure,
  };
}

final class Variant {
  const Variant({
    required this.questionType,
    required this.difficulty,
    required this.stem,
    required this.options,
    required this.answer,
    required this.analysis,
    required this.verificationSteps,
    required this.knowledgeTags,
    required this.reuseOriginalFigure,
    required this.aiModelUsed,
  });

  final QuestionType questionType;
  final int difficulty;
  final String stem;
  final List<String> options;
  final String answer;
  final String analysis;
  final List<String> verificationSteps;
  final List<String> knowledgeTags;
  final bool reuseOriginalFigure;
  final String aiModelUsed;

  factory Variant.fromJson(Object? value) {
    final json = _object(value, const {
      'question_type',
      'difficulty',
      'stem',
      'options',
      'answer',
      'analysis',
      'verification_steps',
      'knowledge_tags',
      'reuse_original_figure',
      'ai_model_used',
    });
    return Variant(
      questionType: QuestionType.parse(json['question_type']),
      difficulty: _integer(json['difficulty'], min: 1, max: 5),
      stem: _nonBlank(json['stem']),
      options: _list(json['options'], (item) => _nonBlank(item)),
      answer: _nonBlank(json['answer']),
      analysis: _nonBlank(json['analysis']),
      verificationSteps: _list(
        json['verification_steps'],
        (item) => _nonBlank(item),
        min: 1,
      ),
      knowledgeTags: _list(json['knowledge_tags'], (item) => _nonBlank(item)),
      reuseOriginalFigure: _typed<bool>(json['reuse_original_figure']),
      aiModelUsed: _nonBlank(json['ai_model_used']),
    );
  }

  JsonObject toJson() => {
    'question_type': questionType.wire,
    'difficulty': difficulty,
    'stem': stem,
    'options': options,
    'answer': answer,
    'analysis': analysis,
    'verification_steps': verificationSteps,
    'knowledge_tags': knowledgeTags,
    'reuse_original_figure': reuseOriginalFigure,
    'ai_model_used': aiModelUsed,
  };
}

final class VariantRequest {
  const VariantRequest({
    required this.sourceMistake,
    required this.count,
    this.difficultyTarget,
    this.existingTags = const [],
  });

  final SourceMistake sourceMistake;
  final int count;
  final int? difficultyTarget;
  final List<String> existingTags;

  factory VariantRequest.fromJson(Object? value) {
    final json = _object(value, const {
      'source_mistake',
      'count',
      'difficulty_target',
      'existing_tags',
    });
    return VariantRequest(
      sourceMistake: SourceMistake.fromJson(json['source_mistake']),
      count: _integer(json['count'], min: 1, max: 5),
      difficultyTarget: json['difficulty_target'] == null
          ? null
          : _integer(json['difficulty_target'], min: 1, max: 5),
      existingTags: json.containsKey('existing_tags')
          ? _list(json['existing_tags'], (item) => _nonBlank(item), max: 60)
          : const [],
    );
  }

  JsonObject toJson() => {
    'source_mistake': sourceMistake.toJson(),
    'count': count,
    'difficulty_target': ?difficultyTarget,
    'existing_tags': existingTags,
  };
}

final class VariantResponse {
  const VariantResponse({required this.variants});

  final List<Variant> variants;

  factory VariantResponse.fromJson(Object? value) {
    final json = _object(value, const {'variants'});
    return VariantResponse(
      variants: _list(
        json['variants'],
        (item) => Variant.fromJson(item),
        min: 1,
        max: 5,
      ),
    );
  }

  JsonObject toJson() => {
    'variants': variants.map((item) => item.toJson()).toList(),
  };
}

final class ExtractedTag {
  const ExtractedTag({
    required this.name,
    required this.parentName,
    required this.summary,
    required this.examWeight,
    required this.suggestedQuestionTypes,
  });

  final String name;
  final String? parentName;
  final String summary;
  final int examWeight;
  final List<QuestionType> suggestedQuestionTypes;

  factory ExtractedTag.fromJson(Object? value) {
    final json = _object(value, const {
      'name',
      'parent_name',
      'summary',
      'exam_weight',
      'suggested_question_types',
    });
    return ExtractedTag(
      name: _nonBlank(json['name']),
      parentName: json.containsKey('parent_name')
          ? (json['parent_name'] == null
                ? null
                : _nonBlank(json['parent_name']))
          : (throw const FormatException('Missing parent_name')),
      summary: _nonBlank(json['summary']),
      examWeight: _integer(json['exam_weight'], min: 1, max: 3),
      suggestedQuestionTypes: _list(
        json['suggested_question_types'],
        (item) => QuestionType.parse(item),
      ),
    );
  }

  JsonObject toJson() => {
    'name': name,
    'parent_name': parentName,
    'summary': summary,
    'exam_weight': examWeight,
    'suggested_question_types': suggestedQuestionTypes
        .map((item) => item.wire)
        .toList(),
  };
}

final class KnowledgeExtractRequest {
  const KnowledgeExtractRequest({
    required this.stage,
    required this.subject,
    required this.materialTitle,
    required this.sourceType,
    this.textContent,
    this.imagesBase64 = const [],
    this.existingTags = const [],
  });

  final StudyStage stage;
  final String subject;
  final String materialTitle;
  final OutlineSourceType sourceType;
  final String? textContent;
  final List<String> imagesBase64;
  final List<String> existingTags;

  factory KnowledgeExtractRequest.fromJson(Object? value) {
    final json = _object(value, const {
      'stage',
      'subject',
      'material_title',
      'source_type',
      'text_content',
      'images_base64',
      'existing_tags',
    });
    final result = KnowledgeExtractRequest(
      stage: StudyStage.parse(json['stage']),
      subject: _nonBlank(json['subject']),
      materialTitle: _nonBlank(json['material_title']),
      sourceType: OutlineSourceType.parse(json['source_type']),
      textContent: json['text_content'] == null
          ? null
          : _nonBlank(json['text_content']),
      imagesBase64: json.containsKey('images_base64')
          ? _list(json['images_base64'], (item) => _base64Image(item), max: 5)
          : const [],
      existingTags: json.containsKey('existing_tags')
          ? _list(json['existing_tags'], (item) => _nonBlank(item), max: 60)
          : const [],
    );
    if (result.sourceType == OutlineSourceType.imageOutline
        ? result.imagesBase64.isEmpty
        : result.textContent == null || result.imagesBase64.isNotEmpty) {
      throw const FormatException('Outline content does not match source_type');
    }
    return result;
  }

  JsonObject toJson() => {
    'stage': stage.wire,
    'subject': subject,
    'material_title': materialTitle,
    'source_type': sourceType.wire,
    'text_content': ?textContent,
    'images_base64': imagesBase64,
    'existing_tags': existingTags,
  };
}

final class KnowledgeExtractResponse {
  const KnowledgeExtractResponse({
    required this.extractedTags,
    required this.chunkCount,
    required this.aiModelUsed,
  });

  final List<ExtractedTag> extractedTags;
  final int chunkCount;
  final String aiModelUsed;

  factory KnowledgeExtractResponse.fromJson(Object? value) {
    final json = _object(value, const {
      'extracted_tags',
      'chunk_count',
      'ai_model_used',
    });
    return KnowledgeExtractResponse(
      extractedTags: _list(
        json['extracted_tags'],
        (item) => ExtractedTag.fromJson(item),
      ),
      chunkCount: _integer(json['chunk_count'], min: 1),
      aiModelUsed: _nonBlank(json['ai_model_used']),
    );
  }

  JsonObject toJson() => {
    'extracted_tags': extractedTags.map((item) => item.toJson()).toList(),
    'chunk_count': chunkCount,
    'ai_model_used': aiModelUsed,
  };
}

final class KnowledgeItem {
  const KnowledgeItem({
    required this.name,
    required this.summary,
    required this.examWeight,
  });

  final String name;
  final String summary;
  final int examWeight;

  factory KnowledgeItem.fromJson(Object? value) {
    final json = _object(value, const {'name', 'summary', 'exam_weight'});
    return KnowledgeItem(
      name: _nonBlank(json['name']),
      summary: _nonBlank(json['summary']),
      examWeight: _integer(json['exam_weight'], min: 1, max: 3),
    );
  }

  JsonObject toJson() => {
    'name': name,
    'summary': summary,
    'exam_weight': examWeight,
  };
}

final class KnowledgeQuizRequest {
  const KnowledgeQuizRequest({
    required this.stage,
    required this.subject,
    required this.knowledgeItems,
    required this.questionTypes,
    required this.difficulty,
    required this.count,
  });

  final StudyStage stage;
  final String subject;
  final List<KnowledgeItem> knowledgeItems;
  final List<QuestionType> questionTypes;
  final int difficulty;
  final int count;

  factory KnowledgeQuizRequest.fromJson(Object? value) {
    final json = _object(value, const {
      'stage',
      'subject',
      'knowledge_items',
      'question_types',
      'difficulty',
      'count',
    });
    return KnowledgeQuizRequest(
      stage: StudyStage.parse(json['stage']),
      subject: _nonBlank(json['subject']),
      knowledgeItems: _list(
        json['knowledge_items'],
        (item) => KnowledgeItem.fromJson(item),
        min: 1,
        max: 5,
      ),
      questionTypes: _list(
        json['question_types'],
        (item) => QuestionType.parse(item),
        min: 1,
      ),
      difficulty: _integer(json['difficulty'], min: 1, max: 5),
      count: _integer(json['count'], min: 1, max: 10),
    );
  }

  JsonObject toJson() => {
    'stage': stage.wire,
    'subject': subject,
    'knowledge_items': knowledgeItems.map((item) => item.toJson()).toList(),
    'question_types': questionTypes.map((item) => item.wire).toList(),
    'difficulty': difficulty,
    'count': count,
  };
}

final class KnowledgeQuizResponse {
  const KnowledgeQuizResponse({required this.questions});

  final List<QuizQuestion> questions;

  factory KnowledgeQuizResponse.fromJson(Object? value) {
    final json = _object(value, const {'questions'});
    return KnowledgeQuizResponse(
      questions: _list(
        json['questions'],
        (item) => QuizQuestion.fromJson(item),
        min: 1,
        max: 10,
      ),
    );
  }

  JsonObject toJson() => {
    'questions': questions.map((item) => item.toJson()).toList(),
  };
}

final class QuizQuestion {
  const QuizQuestion({
    required this.questionType,
    required this.difficulty,
    required this.stem,
    required this.options,
    required this.answer,
    required this.analysis,
    required this.verificationSteps,
    required this.knowledgeTags,
    required this.sourceTagName,
    required this.aiModelUsed,
  });

  final QuestionType questionType;
  final int difficulty;
  final String stem;
  final List<String> options;
  final String answer;
  final String analysis;
  final List<String> verificationSteps;
  final List<String> knowledgeTags;
  final String sourceTagName;
  final String aiModelUsed;

  factory QuizQuestion.fromJson(Object? value) {
    final json = _object(value, const {
      'question_type',
      'difficulty',
      'stem',
      'options',
      'answer',
      'analysis',
      'verification_steps',
      'knowledge_tags',
      'source_tag_name',
      'ai_model_used',
    });
    return QuizQuestion(
      questionType: QuestionType.parse(json['question_type']),
      difficulty: _integer(json['difficulty'], min: 1, max: 5),
      stem: _nonBlank(json['stem']),
      options: _list(json['options'], (item) => _nonBlank(item)),
      answer: _nonBlank(json['answer']),
      analysis: _nonBlank(json['analysis']),
      verificationSteps: _list(
        json['verification_steps'],
        (item) => _nonBlank(item),
        min: 1,
      ),
      knowledgeTags: _list(json['knowledge_tags'], (item) => _nonBlank(item)),
      sourceTagName: _nonBlank(json['source_tag_name']),
      aiModelUsed: _nonBlank(json['ai_model_used']),
    );
  }

  JsonObject toJson() => {
    'question_type': questionType.wire,
    'difficulty': difficulty,
    'stem': stem,
    'options': options,
    'answer': answer,
    'analysis': analysis,
    'verification_steps': verificationSteps,
    'knowledge_tags': knowledgeTags,
    'source_tag_name': sourceTagName,
    'ai_model_used': aiModelUsed,
  };
}

final class OcrRequest {
  const OcrRequest({
    required this.imageBase64,
    this.stageHint,
    this.subjectHint,
    this.existingTags = const [],
  });

  final String imageBase64;
  final StudyStage? stageHint;
  final String? subjectHint;
  final List<String> existingTags;

  factory OcrRequest.fromJson(Object? value) {
    final json = _object(value, const {
      'image_base64',
      'stage_hint',
      'subject_hint',
      'existing_tags',
    });
    return OcrRequest(
      imageBase64: _base64Image(json['image_base64']),
      stageHint: json['stage_hint'] == null
          ? null
          : StudyStage.parse(json['stage_hint']),
      subjectHint: json['subject_hint'] == null
          ? null
          : _nonBlank(json['subject_hint']),
      existingTags: json.containsKey('existing_tags')
          ? _list(json['existing_tags'], (item) => _nonBlank(item), max: 60)
          : const [],
    );
  }

  JsonObject toJson() => {
    'image_base64': imageBase64,
    if (stageHint case final value?) 'stage_hint': value.wire,
    'subject_hint': ?subjectHint,
    'existing_tags': existingTags,
  };
}

final class OcrResponse {
  const OcrResponse({
    required this.stage,
    required this.subject,
    required this.questionType,
    required this.difficulty,
    required this.stem,
    required this.options,
    required this.answer,
    required this.analysis,
    required this.knowledgeTags,
    required this.hasFigure,
    required this.confidenceNote,
  });

  final StudyStage stage;
  final String subject;
  final QuestionType questionType;
  final int difficulty;
  final String stem;
  final List<String> options;
  final String answer;
  final String analysis;
  final List<OcrTag> knowledgeTags;
  final bool hasFigure;
  final String confidenceNote;

  factory OcrResponse.fromJson(Object? value) {
    final json = _object(value, const {
      'stage',
      'subject',
      'question_type',
      'difficulty',
      'stem',
      'options',
      'answer',
      'analysis',
      'knowledge_tags',
      'has_figure',
      'confidence_note',
    });
    return OcrResponse(
      stage: StudyStage.parse(json['stage']),
      subject: _nonBlank(json['subject']),
      questionType: QuestionType.parse(json['question_type']),
      difficulty: _integer(json['difficulty'], min: 1, max: 5),
      stem: _nonBlank(json['stem']),
      options: _list(json['options'], (item) => _nonBlank(item)),
      answer: _typed<String>(json['answer']),
      analysis: _typed<String>(json['analysis']),
      knowledgeTags: _list(
        json['knowledge_tags'],
        (item) => OcrTag.fromJson(item),
      ),
      hasFigure: _typed<bool>(json['has_figure']),
      confidenceNote: _typed<String>(json['confidence_note']),
    );
  }

  JsonObject toJson() => {
    'stage': stage.wire,
    'subject': subject,
    'question_type': questionType.wire,
    'difficulty': difficulty,
    'stem': stem,
    'options': options,
    'answer': answer,
    'analysis': analysis,
    'knowledge_tags': knowledgeTags.map((item) => item.toJson()).toList(),
    'has_figure': hasFigure,
    'confidence_note': confidenceNote,
  };
}

final class OcrTag {
  const OcrTag({required this.name, required this.isExisting});

  final String name;
  final bool isExisting;

  factory OcrTag.fromJson(Object? value) {
    final json = _object(value, const {'name', 'is_existing'});
    return OcrTag(
      name: _nonBlank(json['name']),
      isExisting: _typed<bool>(json['is_existing']),
    );
  }

  JsonObject toJson() => {'name': name, 'is_existing': isExisting};
}

final class BankClassificationItem {
  const BankClassificationItem({
    required this.stem,
    this.externalId,
    this.stage,
    this.subject,
    this.questionType,
    this.difficulty,
    this.options = const [],
    this.answer = '',
    this.analysis = '',
    this.knowledgeTags = const [],
  });

  final String stem;
  final String? externalId;
  final StudyStage? stage;
  final String? subject;
  final QuestionType? questionType;
  final int? difficulty;
  final List<String> options;
  final String answer;
  final String analysis;
  final List<String> knowledgeTags;

  factory BankClassificationItem.fromJson(Object? value) {
    final json = _object(value, const {
      'stem',
      'external_id',
      'stage',
      'subject',
      'question_type',
      'difficulty',
      'options',
      'answer',
      'analysis',
      'knowledge_tags',
    });
    return BankClassificationItem(
      stem: _nonBlank(json['stem']),
      externalId: json['external_id'] == null
          ? null
          : _nonBlank(json['external_id']),
      stage: json['stage'] == null ? null : StudyStage.parse(json['stage']),
      subject: json['subject'] == null ? null : _nonBlank(json['subject']),
      questionType: json['question_type'] == null
          ? null
          : QuestionType.parse(json['question_type']),
      difficulty: json['difficulty'] == null
          ? null
          : _integer(json['difficulty'], min: 1, max: 5),
      options: json.containsKey('options')
          ? _list(json['options'], (item) => _nonBlank(item))
          : const [],
      answer: json.containsKey('answer') ? _typed<String>(json['answer']) : '',
      analysis: json.containsKey('analysis')
          ? _typed<String>(json['analysis'])
          : '',
      knowledgeTags: json.containsKey('knowledge_tags')
          ? _list(json['knowledge_tags'], (item) => _nonBlank(item))
          : const [],
    );
  }

  JsonObject toJson() => {
    'stem': stem,
    'external_id': ?externalId,
    if (stage case final value?) 'stage': value.wire,
    'subject': ?subject,
    if (questionType case final value?) 'question_type': value.wire,
    'difficulty': ?difficulty,
    'options': options,
    'answer': answer,
    'analysis': analysis,
    'knowledge_tags': knowledgeTags,
  };
}

final class ClassifiedQuestion {
  const ClassifiedQuestion({
    required this.index,
    required this.stage,
    required this.subject,
    required this.questionType,
    required this.difficulty,
    required this.knowledgeTags,
  });

  final int index;
  final StudyStage stage;
  final String subject;
  final QuestionType questionType;
  final int difficulty;
  final List<String> knowledgeTags;

  factory ClassifiedQuestion.fromJson(Object? value) {
    final json = _object(value, const {
      'index',
      'stage',
      'subject',
      'question_type',
      'difficulty',
      'knowledge_tags',
    });
    return ClassifiedQuestion(
      index: _integer(json['index'], min: 0, max: 9),
      stage: StudyStage.parse(json['stage']),
      subject: _nonBlank(json['subject']),
      questionType: QuestionType.parse(json['question_type']),
      difficulty: _integer(json['difficulty'], min: 1, max: 5),
      knowledgeTags: _list(json['knowledge_tags'], (item) => _nonBlank(item)),
    );
  }

  JsonObject toJson() => {
    'index': index,
    'stage': stage.wire,
    'subject': subject,
    'question_type': questionType.wire,
    'difficulty': difficulty,
    'knowledge_tags': knowledgeTags,
  };
}

final class ClassifyRequest {
  const ClassifyRequest({
    required this.questions,
    this.existingTags = const [],
  });

  final List<BankClassificationItem> questions;
  final List<String> existingTags;

  factory ClassifyRequest.fromJson(Object? value) {
    final json = _object(value, const {'questions', 'existing_tags'});
    return ClassifyRequest(
      questions: _list(
        json['questions'],
        (item) => BankClassificationItem.fromJson(item),
        min: 1,
        max: 10,
      ),
      existingTags: json.containsKey('existing_tags')
          ? _list(json['existing_tags'], (item) => _nonBlank(item), max: 60)
          : const [],
    );
  }

  JsonObject toJson() => {
    'questions': questions.map((item) => item.toJson()).toList(),
    'existing_tags': existingTags,
  };
}

final class ClassifyResponse {
  const ClassifyResponse({
    required this.classifications,
    required this.aiModelUsed,
  });

  final List<ClassifiedQuestion> classifications;
  final String aiModelUsed;

  factory ClassifyResponse.fromJson(Object? value) {
    final json = _object(value, const {'classifications', 'ai_model_used'});
    return ClassifyResponse(
      classifications: _list(
        json['classifications'],
        (item) => ClassifiedQuestion.fromJson(item),
        min: 1,
        max: 10,
      ),
      aiModelUsed: _nonBlank(json['ai_model_used']),
    );
  }

  JsonObject toJson() => {
    'classifications': classifications.map((item) => item.toJson()).toList(),
    'ai_model_used': aiModelUsed,
  };
}

final class QuestionImportItem {
  const QuestionImportItem({
    required this.stem,
    this.externalId,
    required this.stage,
    required this.subject,
    required this.questionType,
    required this.difficulty,
    this.options = const [],
    required this.answer,
    this.analysis = '',
    this.knowledgeTags = const [],
  });

  final String stem;
  final String? externalId;
  final StudyStage stage;
  final String subject;
  final QuestionType questionType;
  final int difficulty;
  final List<String> options;
  final String answer;
  final String analysis;
  final List<String> knowledgeTags;

  factory QuestionImportItem.fromJson(Object? value) {
    final json = _object(value, const {
      'stem',
      'external_id',
      'stage',
      'subject',
      'question_type',
      'difficulty',
      'options',
      'answer',
      'analysis',
      'knowledge_tags',
    });
    return QuestionImportItem(
      stem: _nonBlank(json['stem']),
      externalId: json['external_id'] == null
          ? null
          : _nonBlank(json['external_id']),
      stage: StudyStage.parse(json['stage']),
      subject: _nonBlank(json['subject']),
      questionType: QuestionType.parse(json['question_type']),
      difficulty: _integer(json['difficulty'], min: 1, max: 5),
      options: json.containsKey('options')
          ? _list(json['options'], (item) => _nonBlank(item))
          : const [],
      answer: _nonBlank(json['answer']),
      analysis: json.containsKey('analysis')
          ? _typed<String>(json['analysis'])
          : '',
      knowledgeTags: json.containsKey('knowledge_tags')
          ? _list(json['knowledge_tags'], (item) => _nonBlank(item))
          : const [],
    );
  }

  JsonObject toJson() => {
    'stem': stem,
    'external_id': ?externalId,
    'stage': stage.wire,
    'subject': subject,
    'question_type': questionType.wire,
    'difficulty': difficulty,
    'options': options,
    'answer': answer,
    'analysis': analysis,
    'knowledge_tags': knowledgeTags,
  };
}
