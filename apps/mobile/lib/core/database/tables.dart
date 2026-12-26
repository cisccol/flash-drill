import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

String newEntityId() => const Uuid().v4();
DateTime databaseNow() => DateTime.now().toUtc();

mixin EntityColumns on Table {
  TextColumn get id => text().clientDefault(newEntityId)();
  DateTimeColumn get createdAt => dateTime().clientDefault(databaseNow)();
  DateTimeColumn get updatedAt => dateTime().clientDefault(databaseNow)();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

mixin ReviewColumns on Table {
  IntColumn get masteryScore => integer().withDefault(const Constant(0))();
  RealColumn get easeFactor => real().withDefault(const Constant(2.5))();
  IntColumn get intervalDays => integer().withDefault(const Constant(0))();
  IntColumn get repetitions => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextReviewAt => dateTime().nullable()();
}

mixin QuestionColumns on Table {
  TextColumn get stage => text()();
  TextColumn get subject => text()();
  TextColumn get questionType => text()();
  IntColumn get difficulty => integer()();
  TextColumn get stem => text()();
  TextColumn get optionsJson => text().withDefault(const Constant('[]'))();
  TextColumn get answer => text().withDefault(const Constant(''))();
  TextColumn get analysis => text().withDefault(const Constant(''))();
  TextColumn get figureImagePath => text().nullable()();
}

@TableIndex.sql(
  'CREATE UNIQUE INDEX user_categories_active_name '
  'ON user_categories (name) WHERE deleted_at IS NULL',
)
class UserCategories extends Table with EntityColumns {
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

class StudyMaterials extends Table with EntityColumns {
  TextColumn get stage => text()();
  TextColumn get subject => text()();
  TextColumn get title => text()();
  TextColumn get sourceType => text()();
  TextColumn get rawContent => text().nullable()();
  TextColumn get imagePathsJson => text().withDefault(const Constant('[]'))();
  DateTimeColumn get examDate => dateTime().nullable()();
}

@TableIndex(
  name: 'knowledge_tags_subject_name',
  columns: {#subject, #normalizedName},
)
@TableIndex(
  name: 'knowledge_tags_material_weight',
  columns: {#materialId, #examWeight},
)
@TableIndex(name: 'knowledge_tags_due', columns: {#nextReviewAt})
@TableIndex(name: 'knowledge_tags_mastery', columns: {#masteryScore})
class KnowledgeTags extends Table with EntityColumns, ReviewColumns {
  @override
  List<String> get customConstraints => ['CHECK (exam_weight BETWEEN 1 AND 3)'];

  TextColumn get materialId =>
      text().nullable().references(StudyMaterials, #id)();
  TextColumn get stage => text()();
  TextColumn get subject => text()();
  TextColumn get name => text()();
  TextColumn get normalizedName => text()();
  TextColumn get parentId => text().nullable().references(KnowledgeTags, #id)();
  TextColumn get summary => text().withDefault(const Constant(''))();
  IntColumn get examWeight => integer().withDefault(const Constant(1))();
}

@TableIndex(
  name: 'mistakes_subject_stage_deleted',
  columns: {#subject, #stage, #deletedAt},
)
@TableIndex(name: 'mistakes_due', columns: {#nextReviewAt})
@TableIndex(name: 'mistakes_mastery', columns: {#masteryScore})
class Mistakes extends Table
    with EntityColumns, ReviewColumns, QuestionColumns {
  @override
  List<String> get customConstraints => ['CHECK (difficulty BETWEEN 1 AND 5)'];

  TextColumn get chapterNote => text().withDefault(const Constant(''))();
  TextColumn get originalImagePath => text().nullable()();
  TextColumn get errorReasonType => text().nullable()();
  TextColumn get errorNote => text().withDefault(const Constant(''))();
  TextColumn get source => text().withDefault(const Constant('manual'))();
}

class MistakeTags extends Table with EntityColumns {
  TextColumn get mistakeId => text().references(Mistakes, #id)();
  TextColumn get tagId => text().references(KnowledgeTags, #id)();

  @override
  List<Set<Column>> get uniqueKeys => [
    {mistakeId, tagId},
  ];
}

@DataClassName('ImportBatch')
class ImportBatches extends Table with EntityColumns {
  TextColumn get fileName => text()();
  TextColumn get format => text()();
  IntColumn get importedCount => integer().withDefault(const Constant(0))();
  IntColumn get failedCount => integer().withDefault(const Constant(0))();
}

@TableIndex(name: 'questions_import_batch', columns: {#importBatchId})
class Questions extends Table with EntityColumns, QuestionColumns {
  @override
  List<String> get customConstraints => ['CHECK (difficulty BETWEEN 1 AND 5)'];

  TextColumn get sourceType => text()();
  TextColumn get sourceMistakeId =>
      text().nullable().references(Mistakes, #id)();
  TextColumn get sourceTagId =>
      text().nullable().references(KnowledgeTags, #id)();
  TextColumn get importBatchId =>
      text().nullable().references(ImportBatches, #id)();
  BoolColumn get reuseOriginalFigure =>
      boolean().withDefault(const Constant(false))();
  TextColumn get qualityStatus =>
      text().withDefault(const Constant('unreviewed'))();
  TextColumn get aiModelUsed => text().nullable()();
}

class QuestionTags extends Table with EntityColumns {
  TextColumn get questionId => text().references(Questions, #id)();
  TextColumn get tagId => text().references(KnowledgeTags, #id)();

  @override
  List<Set<Column>> get uniqueKeys => [
    {questionId, tagId},
  ];
}

class PracticeSessions extends Table with EntityColumns {
  TextColumn get mode => text()();
  TextColumn get filterSnapshotJson =>
      text().withDefault(const Constant('{}'))();
  IntColumn get totalCount => integer().withDefault(const Constant(0))();
  IntColumn get completedCount => integer().withDefault(const Constant(0))();
  IntColumn get durationSec => integer().withDefault(const Constant(0))();
  DateTimeColumn get startedAt => dateTime().clientDefault(databaseNow)();
  DateTimeColumn get finishedAt => dateTime().nullable()();
}

@TableIndex(name: 'practice_attempts_session', columns: {#sessionId})
@TableIndex(name: 'practice_attempts_question', columns: {#questionId})
class PracticeAttempts extends Table with EntityColumns {
  TextColumn get sessionId => text().references(PracticeSessions, #id)();
  TextColumn get targetType => text()();
  TextColumn get mistakeId => text().nullable().references(Mistakes, #id)();
  TextColumn get questionId => text().nullable().references(Questions, #id)();
  TextColumn get tagId => text().nullable().references(KnowledgeTags, #id)();
  TextColumn get userAnswer => text().nullable()();
  TextColumn get outcome => text()();
  IntColumn get durationSec => integer().withDefault(const Constant(0))();
}

class Achievements extends Table with EntityColumns {
  TextColumn get code => text().unique()();
  TextColumn get title => text()();
  TextColumn get description => text()();
  IntColumn get progress => integer().withDefault(const Constant(0))();
  IntColumn get target => integer()();
  DateTimeColumn get unlockedAt => dateTime().nullable()();
}

class QuestionDecks extends Table with EntityColumns {
  TextColumn get title => text()();
  TextColumn get category => text().withDefault(const Constant('默认题库'))();
  IntColumn get lastPosition => integer().withDefault(const Constant(0))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  // UTC midnight encodes the selected calendar date across time zones.
  @JsonKey('exam_date')
  DateTimeColumn get examDate => dateTime().nullable()();
}

@TableIndex(name: 'deck_questions_order', columns: {#deckId, #orderIndex})
@TableIndex(
  name: 'deck_questions_wrong_book',
  columns: {#inWrongBook, #deletedAt},
)
@TableIndex(
  name: 'deck_questions_deck_mastered',
  columns: {#deckId, #isMastered, #deletedAt},
)
class DeckQuestions extends Table with EntityColumns {
  TextColumn get deckId => text().references(QuestionDecks, #id)();
  IntColumn get orderIndex => integer().withDefault(const Constant(0))();
  TextColumn get questionType =>
      text().withDefault(const Constant('single_choice'))();
  TextColumn get stem => text()();
  TextColumn get optionsJson => text().withDefault(const Constant('[]'))();
  TextColumn get answer => text().withDefault(const Constant(''))();
  TextColumn get analysis => text().withDefault(const Constant(''))();
  TextColumn get sectionTitle => text().withDefault(const Constant(''))();
  TextColumn get figureImagePath => text().nullable()();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  @JsonKey('is_mastered')
  BoolColumn get isMastered => boolean().withDefault(const Constant(false))();
  IntColumn get attemptCount => integer().withDefault(const Constant(0))();
  IntColumn get correctCount => integer().withDefault(const Constant(0))();
  IntColumn get wrongCount => integer().withDefault(const Constant(0))();
  IntColumn get consecutiveCorrect =>
      integer().withDefault(const Constant(0))();
  BoolColumn get inWrongBook => boolean().withDefault(const Constant(false))();
  TextColumn get lastUserAnswer => text().nullable()();
  TextColumn get lastOutcome => text().nullable()();
  DateTimeColumn get lastAnsweredAt => dateTime().nullable()();

  // Stores attempt totals by local calendar date so another answer to the same
  // question does not erase its contribution to earlier days.
  TextColumn get dailyAttemptsJson =>
      text().nullable().withDefault(const Constant('{}'))();
}

class DeckExamRecords extends Table with EntityColumns {
  TextColumn get deckId => text().references(QuestionDecks, #id)();
  IntColumn get totalCount => integer()();
  IntColumn get correctCount => integer()();
  IntColumn get wrongCount => integer()();
  IntColumn get durationSec => integer().withDefault(const Constant(0))();
  TextColumn get wrongQuestionIdsJson =>
      text().withDefault(const Constant('[]'))();
}
