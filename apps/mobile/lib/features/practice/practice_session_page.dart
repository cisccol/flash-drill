import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../app/layout.dart';
import '../../core/database/app_database.dart';
import '../../core/database/practice_repository.dart';
import '../../core/database/question_bank_repository.dart';
import '../../core/models/study_labels.dart';
import '../../core/network/gateway_client.dart';
import '../../core/network/gateway_dtos.dart';
import '../../core/review/recommendation_scorer.dart';
import '../../core/review/sm2_scheduler.dart';
import '../../core/widgets/safe_math_markdown.dart';
import '../../core/widgets/study_badges.dart';
import 'practice_page.dart';

class _DrillItem {
  const _DrillItem({
    required this.target,
    required this.targetId,
    required this.sourceLabel,
    required this.subject,
    required this.questionType,
    required this.difficulty,
    required this.stem,
    required this.options,
    required this.answer,
    required this.analysis,
    this.figurePath,
    this.originalPath,
    this.examDate,
  });

  final PracticeTarget target;
  final String targetId;
  final String sourceLabel;
  final String subject;
  final String questionType;
  final int difficulty;
  final String stem;
  final List<String> options;
  final String answer;
  final String analysis;
  final String? figurePath;
  final String? originalPath;
  final DateTime? examDate;
}

class PracticeSessionPage extends ConsumerStatefulWidget {
  const PracticeSessionPage({
    required this.mode,
    this.initialMistakeId,
    this.initialMaterialId,
    this.initialTagIds = const {},
    super.key,
  });

  final PracticeView mode;
  final String? initialMistakeId;
  final String? initialMaterialId;
  final Set<String> initialTagIds;

  @override
  ConsumerState<PracticeSessionPage> createState() =>
      _PracticeSessionPageState();
}

class _PracticeSessionPageState extends ConsumerState<PracticeSessionPage> {
  // Setup state
  String? _selectedMistakeId;
  String? _selectedMaterialId;
  final Set<String> _selectedTagIds = {};
  int _targetCount = 3;
  int _targetDifficulty = 3;
  bool _autoCaptureWrong = true;
  bool _generating = false;
  bool _initializingToday = false;
  int _recommendedTopUp = 0;
  int? _localSimilarCount;
  String? _countedMistakeId;

  // Running session state
  String? _sessionId;
  List<_DrillItem> _items = [];
  int _index = 0;
  final Set<String> _selectedChoices = {};
  bool _revealed = false;
  ReviewOutcome? _lastOutcome;
  bool _capturedWrongNotice = false;
  bool _finished = false;
  int _masteredCount = 0;
  int _vagueCount = 0;
  int _weakCount = 0;
  int _capturedMistakeTotal = 0;
  DateTime _itemStartedAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    _selectedMistakeId = widget.initialMistakeId;
    _selectedMaterialId = widget.initialMaterialId;
    _selectedTagIds.addAll(widget.initialTagIds);
    if (widget.mode == PracticeView.today) {
      _initializingToday = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _startTodayReview());
    }
  }

  Future<void> _refreshLocalSimilarCount(Mistake mistake) async {
    if (_countedMistakeId == mistake.id) return;
    _countedMistakeId = mistake.id;
    final tags = await ref
        .read(mistakeRepositoryProvider)
        .tagsForMistake(mistake.id);
    final candidates = await ref
        .read(questionBankRepositoryProvider)
        .candidates(
          subject: mistake.subject,
          stage: mistake.stage,
          sourceMistakeId: mistake.id,
        );
    final ranked = const RecommendationScorer().rank(
      candidates,
      primaryTagIds: tags.map((t) => t.id).toSet(),
      difficulty: _targetDifficulty,
      count: 10,
      now: DateTime.now().toUtc(),
    );
    if (!mounted || _countedMistakeId != mistake.id) return;
    setState(() {
      _localSimilarCount = ranked.candidates.length;
      _recommendedTopUp = (_targetCount - ranked.candidates.length).clamp(0, 5);
    });
  }

  Future<void> _startTodayReview() async {
    try {
      final now = DateTime.now().toUtc();
      final mistakes = await ref.read(mistakeRepositoryProvider).search();
      final due = mistakes
          .where((m) => m.nextReviewAt == null || !m.nextReviewAt!.isAfter(now))
          .toList();
      final list = due.isNotEmpty ? due : mistakes.take(5).toList();
      if (list.isEmpty || !mounted) return;
      await _beginSession(
        PracticeMode.mistakeReview,
        [
          for (final m in list)
            _DrillItem(
              target: PracticeTarget.mistake,
              targetId: m.id,
              sourceLabel: '错题重做',
              subject: m.subject,
              questionType: m.questionType,
              difficulty: m.difficulty,
              stem: m.stem,
              options: StudyLabels.decodeStringList(m.optionsJson),
              answer: m.answer,
              analysis: m.analysis,
              figurePath: m.figureImagePath,
              originalPath: m.originalImagePath,
            ),
        ],
      );
    } finally {
      if (mounted && _initializingToday) {
        setState(() => _initializingToday = false);
      }
    }
  }

  Future<void> _startSimilarDrill({bool generateAiIfShort = false}) async {
    final mistakeId = _selectedMistakeId;
    if (mistakeId == null) return;
    final mistake = await ref.read(mistakeRepositoryProvider).get(mistakeId);
    if (mistake == null || !mounted) return;

    final tags = await ref
        .read(mistakeRepositoryProvider)
        .tagsForMistake(mistake.id);
    final tagIds = tags.map((t) => t.id).toSet();

    final bankRepo = ref.read(questionBankRepositoryProvider);
    final candidates = await bankRepo.candidates(
      subject: mistake.subject,
      stage: mistake.stage,
      sourceMistakeId: mistake.id,
    );
    const scorer = RecommendationScorer();
    var ranked = scorer.rank(
      candidates,
      primaryTagIds: tagIds,
      difficulty: _targetDifficulty,
      count: _targetCount,
      now: DateTime.now().toUtc(),
    );

    if (generateAiIfShort && ranked.needsAiTopUp) {
      if (!mounted) return;
      setState(() => _generating = true);
      try {
        final client = await resolveGatewayClient(ref);
        if (!mounted) return;
        if (client == null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('请先在「设置」接入 AI 模型，或直接练习本地已有题目。')),
          );
          return;
        }
        final existingTags = await ref
            .read(knowledgeRepositoryProvider)
            .listTags();
        final response = await client.generateVariants(
          VariantRequest(
            sourceMistake: SourceMistake(
              stage: StudyStage.parse(mistake.stage),
              subject: mistake.subject,
              questionType: QuestionType.parse(mistake.questionType),
              difficulty: mistake.difficulty,
              stem: mistake.stem,
              options: StudyLabels.decodeStringList(mistake.optionsJson),
              answer: mistake.answer,
              analysis: mistake.analysis,
              knowledgeTags: tags.map((t) => t.name).toList(),
              hasFigure:
                  mistake.figureImagePath != null ||
                  mistake.originalImagePath != null,
            ),
            count: ranked.topUpCount.clamp(1, 5),
            difficultyTarget: _targetDifficulty,
            existingTags: existingTags.map((t) => t.name).take(60).toList(),
          ),
        );

        final knowledgeRepo = ref.read(knowledgeRepositoryProvider);
        for (final v in response.variants) {
          final variantTagIds = <String>{...tagIds};
          for (final tagName in v.knowledgeTags) {
            final t = await knowledgeRepo.upsertTag(
              KnowledgeTagsCompanion.insert(
                stage: mistake.stage,
                subject: mistake.subject,
                name: tagName,
                normalizedName: tagName,
              ),
            );
            variantTagIds.add(t.id);
          }
          await bankRepo.add(
            BankEntry(
              QuestionsCompanion.insert(
                sourceType: QuestionOrigin.aiVariant.wire,
                sourceMistakeId: Value(mistake.id),
                stage: mistake.stage,
                subject: mistake.subject,
                questionType: v.questionType.wire,
                difficulty: v.difficulty,
                stem: v.stem,
                optionsJson: Value(StudyLabels.encodeStringList(v.options)),
                answer: Value(v.answer),
                analysis: Value(v.analysis),
                reuseOriginalFigure: Value(v.reuseOriginalFigure),
                aiModelUsed: Value(v.aiModelUsed),
              ),
              tagIds: variantTagIds,
            ),
          );
        }

        final refreshed = await bankRepo.candidates(
          subject: mistake.subject,
          stage: mistake.stage,
          sourceMistakeId: mistake.id,
        );
        ranked = scorer.rank(
          refreshed,
          primaryTagIds: tagIds,
          difficulty: _targetDifficulty,
          count: _targetCount,
          now: DateTime.now().toUtc(),
        );
      } on GatewayException catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('AI 生成变式失败：${e.message}')));
        if (ranked.candidates.isEmpty) return;
      } finally {
        if (mounted) setState(() => _generating = false);
      }
    }

    if (!mounted) return;
    setState(() => _recommendedTopUp = ranked.topUpCount);
    final questions = await bankRepo.byIds(
      ranked.candidates.map((c) => c.id).toList(),
    );
    if (questions.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('本地暂无匹配的同类题，请点击「AI 生成同类变式题」补充。')),
      );
      return;
    }

    await _beginSession(
      PracticeMode.similarDrill,
      [
        for (final q in questions)
          _DrillItem(
            target: PracticeTarget.question,
            targetId: q.id,
            sourceLabel: StudyLabels.sourceTypeLabel(q.sourceType),
            subject: q.subject,
            questionType: q.questionType,
            difficulty: q.difficulty,
            stem: q.stem,
            options: StudyLabels.decodeStringList(q.optionsJson),
            answer: q.answer,
            analysis: q.analysis,
            figurePath:
                q.figureImagePath ??
                (q.reuseOriginalFigure ? mistake.figureImagePath : null),
          ),
      ],
    );
  }

  Future<void> _startKnowledgeQuiz({required bool generateNewWithAi}) async {
    final materialId = _selectedMaterialId;
    if (materialId == null) return;
    final material = await ref
        .read(knowledgeRepositoryProvider)
        .getMaterial(materialId);
    if (material == null || !mounted) return;

    final allCourseTags = await ref
        .read(knowledgeRepositoryProvider)
        .listTags(materialId: materialId);
    final chosenTags = _selectedTagIds.isEmpty
        ? allCourseTags.take(3).toList()
        : allCourseTags.where((t) => _selectedTagIds.contains(t.id)).toList();
    if (chosenTags.isEmpty) return;

    final bankRepo = ref.read(questionBankRepositoryProvider);
    final chosenTagIds = chosenTags.map((t) => t.id).toSet();
    var localQuestions = await bankRepo.forTags(chosenTagIds);

    if (generateNewWithAi || localQuestions.isEmpty) {
      if (!mounted) return;
      setState(() => _generating = true);
      try {
        final client = await resolveGatewayClient(ref);
        if (!mounted) return;
        if (client == null) {
          if (localQuestions.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('本地暂无对应自测题，请先在「设置」接入 AI 模型。')),
            );
            return;
          }
        } else {
          final resp = await client.generateQuiz(
            KnowledgeQuizRequest(
              stage: StudyStage.parse(material.stage),
              subject: material.subject,
              knowledgeItems: [
                for (final t in chosenTags.take(5))
                  KnowledgeItem(
                    name: t.name,
                    summary: t.summary.isEmpty ? t.name : t.summary,
                    examWeight: t.examWeight,
                  ),
              ],
              questionTypes: const [
                QuestionType.singleChoice,
                QuestionType.judge,
                QuestionType.shortAnswer,
              ],
              difficulty: _targetDifficulty,
              count: _targetCount.clamp(1, 10),
            ),
          );
          final tagByName = {for (final t in chosenTags) t.name: t};
          final created = <Question>[];
          for (final q in resp.questions) {
            final matchedTag = tagByName[q.sourceTagName] ?? chosenTags.first;
            final inserted = await bankRepo.add(
              BankEntry(
                QuestionsCompanion.insert(
                  sourceType: QuestionOrigin.aiFromKnowledge.wire,
                  sourceTagId: Value(matchedTag.id),
                  stage: material.stage,
                  subject: material.subject,
                  questionType: q.questionType.wire,
                  difficulty: q.difficulty,
                  stem: q.stem,
                  optionsJson: Value(StudyLabels.encodeStringList(q.options)),
                  answer: Value(q.answer),
                  analysis: Value(q.analysis),
                  aiModelUsed: Value(q.aiModelUsed),
                ),
                tagIds: {matchedTag.id},
              ),
            );
            created.add(inserted);
          }
          localQuestions = created;
        }
      } on GatewayException catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('AI 生成自测题失败：${e.message}')));
        if (localQuestions.isEmpty) return;
      } finally {
        if (mounted) setState(() => _generating = false);
      }
    }

    if (!mounted || localQuestions.isEmpty) return;
    await _beginSession(
      PracticeMode.knowledgeQuiz,
      [
        for (final q in localQuestions.take(_targetCount))
          _DrillItem(
            target: PracticeTarget.question,
            targetId: q.id,
            sourceLabel: StudyLabels.sourceTypeLabel(q.sourceType),
            subject: q.subject,
            questionType: q.questionType,
            difficulty: q.difficulty,
            stem: q.stem,
            options: StudyLabels.decodeStringList(q.optionsJson),
            answer: q.answer,
            analysis: q.analysis,
            figurePath: q.figureImagePath,
            examDate: material.examDate,
          ),
      ],
    );
  }

  Future<void> _beginSession(PracticeMode mode, List<_DrillItem> items) async {
    final session = await ref
        .read(practiceRepositoryProvider)
        .start(mode, totalCount: items.length);
    if (!mounted) return;
    setState(() {
      _sessionId = session.id;
      _items = items;
      _index = 0;
      _selectedChoices.clear();
      _revealed = false;
      _lastOutcome = null;
      _capturedWrongNotice = false;
      _finished = false;
      _masteredCount = 0;
      _vagueCount = 0;
      _weakCount = 0;
      _capturedMistakeTotal = 0;
      _itemStartedAt = DateTime.now();
    });
  }

  String _normalizeObjectiveAnswer(String raw, String questionType) {
    final cleaned = raw.trim().toLowerCase().replaceAll(' ', '');
    if (questionType == 'judge') {
      if (const {'true', 't', '正确', '对', '√', 'yes', '1'}.contains(cleaned)) {
        return 'true';
      }
      if (const {'false', 'f', '错误', '错', '×', 'no', '0'}.contains(cleaned)) {
        return 'false';
      }
      return cleaned;
    }
    final letters = RegExp(r'[a-f]')
        .allMatches(cleaned)
        .map((m) => m.group(0)!)
        .toSet()
        .toList()
      ..sort();
    return letters.isEmpty ? cleaned : letters.join(',');
  }

  Set<String> _expectedOptionSet(_DrillItem item) {
    final normalized = _normalizeObjectiveAnswer(item.answer, item.questionType);
    if (item.questionType == 'judge') return {normalized};
    return normalized
        .split(',')
        .map((e) => e.trim().toUpperCase())
        .where((e) => e.isNotEmpty)
        .toSet();
  }

  Future<void> _submitObjective(_DrillItem item) async {
    if (_selectedChoices.isEmpty || _sessionId == null) return;
    final sortedSelected = _selectedChoices.toList()..sort();
    final userAns = sortedSelected.join(',');
    final normalizedExpected = _normalizeObjectiveAnswer(
      item.answer,
      item.questionType,
    );
    final normalizedUser = _normalizeObjectiveAnswer(userAns, item.questionType);
    final isCorrect = normalizedUser == normalizedExpected;
    final outcome = isCorrect ? ReviewOutcome.correct : ReviewOutcome.wrong;
    await _recordOutcome(item, outcome, userAnswer: userAns);
  }

  Future<void> _recordOutcome(
    _DrillItem item,
    ReviewOutcome outcome, {
    String? userAnswer,
  }) async {
    if (_sessionId == null) return;
    final elapsed = DateTime.now().difference(_itemStartedAt).inSeconds;
    final attempt = await ref
        .read(practiceRepositoryProvider)
        .record(
          AttemptInput(
            sessionId: _sessionId!,
            target: item.target,
            targetId: item.targetId,
            outcome: outcome,
            userAnswer: userAnswer,
            durationSec: elapsed < 0 ? 0 : elapsed,
            saveWrongQuizAsMistake: _autoCaptureWrong,
          ),
          now: DateTime.now().toUtc(),
          examDate: item.examDate,
        );
    final captured =
        widget.mode == PracticeView.quiz &&
        outcome.isFailure &&
        attempt.mistakeId != null;

    if (!mounted) return;
    setState(() {
      _revealed = true;
      _lastOutcome = outcome;
      _capturedWrongNotice = captured;
      if (captured) _capturedMistakeTotal++;
      if (outcome == ReviewOutcome.correct ||
          outcome == ReviewOutcome.selfMastered) {
        _masteredCount++;
      } else if (outcome == ReviewOutcome.selfVague) {
        _vagueCount++;
      } else {
        _weakCount++;
      }
    });
  }

  Future<void> _nextItem() async {
    if (_index + 1 >= _items.length) {
      if (_sessionId != null) {
        await ref.read(practiceRepositoryProvider).finish(_sessionId!);
      }
      if (!mounted) return;
      setState(() => _finished = true);
      return;
    }
    setState(() {
      _index++;
      _selectedChoices.clear();
      _revealed = false;
      _lastOutcome = null;
      _capturedWrongNotice = false;
      _itemStartedAt = DateTime.now();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.mode.label)),
      body: _finished
          ? _buildCompletion(context)
          : _sessionId != null && _items.isNotEmpty
          ? _buildRunner(context)
          : _buildSetup(context),
    );
  }

  Widget _buildSetup(BuildContext context) {
    final theme = Theme.of(context);
    if (widget.mode == PracticeView.today) {
      if (_initializingToday) {
        return const Center(child: CircularProgressIndicator());
      }
      return StudyList(
        children: [
          const EmptyStudyState(
            icon: Icons.check_circle_outline,
            label: '当前没有待复习错题，去录入新错题或到首页加载体验示例吧！',
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => context.push('/capture'),
            icon: const Icon(Icons.add_a_photo_outlined),
            label: const Text('去录一道错题'),
          ),
        ],
      );
    }

    if (widget.mode == PracticeView.similar) {
      final mistakesAsync = ref.watch(savedMistakesProvider);
      if (mistakesAsync.isLoading && !mistakesAsync.hasValue) {
        return const Center(child: CircularProgressIndicator());
      }
      final mistakes = mistakesAsync.asData?.value ?? const <Mistake>[];
      if (mistakes.isNotEmpty &&
          !mistakes.any((m) => m.id == _selectedMistakeId)) {
        _selectedMistakeId = mistakes.first.id;
      }
      final current = mistakes
          .where((m) => m.id == _selectedMistakeId)
          .firstOrNull;
      if (current != null && _countedMistakeId != current.id) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _refreshLocalSimilarCount(current),
        );
      }
      return StudyList(
        children: [
          if (mistakes.isEmpty)
            const EmptyStudyState(
              icon: Icons.layers_outlined,
              label: '先保存至少一道错题，即可围绕它匹配同类练习题。',
            )
          else ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '选择基准错题',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      key: ValueKey('similar_mistake:${current?.id}'),
                      initialValue: current?.id,
                      isExpanded: true,
                      items: [
                        for (final m in mistakes)
                          DropdownMenuItem(
                            value: m.id,
                            child: Text(
                              '[${m.subject}] ${StudyLabels.plainSnippet(m.stem)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        setState(() {
                          _selectedMistakeId = v;
                          _countedMistakeId = null;
                          _localSimilarCount = null;
                        });
                      },
                    ),
                    if (current != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: SafeMathMarkdown(current.stem),
                      ),
                      if (_localSimilarCount != null) ...[
                        const SizedBox(height: 10),
                        StudyPill(
                          label: _localSimilarCount! > 0
                              ? '本地已匹配 $_localSimilarCount 道同类题（优先自有题库）'
                              : '本地暂无同知识点练习题，可点下方「AI 生成同类变式」一键补充',
                          background: _localSimilarCount! > 0
                              ? theme.colorScheme.secondaryContainer
                              : const Color(0xfffff2dc),
                          foreground: _localSimilarCount! > 0
                              ? theme.colorScheme.onSecondaryContainer
                              : const Color(0xff996417),
                        ),
                      ],
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            key: ValueKey('similar_cnt:$_targetCount'),
                            initialValue: _targetCount,
                            decoration: const InputDecoration(labelText: '练习题数'),
                            items: const [
                              DropdownMenuItem(value: 2, child: Text('2 题')),
                              DropdownMenuItem(value: 3, child: Text('3 题')),
                              DropdownMenuItem(value: 5, child: Text('5 题')),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setState(() {
                                  _targetCount = v;
                                  if (_localSimilarCount != null) {
                                    _recommendedTopUp =
                                        (v - _localSimilarCount!).clamp(0, 5);
                                  }
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            key: ValueKey('similar_diff:$_targetDifficulty'),
                            initialValue: _targetDifficulty,
                            decoration: const InputDecoration(labelText: '目标难度'),
                            items: [
                              for (var d = 1; d <= 5; d++)
                                DropdownMenuItem(
                                  value: d,
                                  child: Text('难度 $d 级'),
                                ),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => _targetDifficulty = v);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        FilledButton.icon(
                          onPressed: _generating
                              ? null
                              : () => _startSimilarDrill(),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('优先从本地题库开练'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: _generating
                              ? null
                              : () =>
                                    _startSimilarDrill(generateAiIfShort: true),
                          icon: _generating
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.auto_awesome_rounded),
                          label: Text(
                            _generating
                                ? 'AI 出题中…'
                                : (_recommendedTopUp > 0
                                      ? 'AI 补充 $_recommendedTopUp 道变式并开练'
                                      : '缺题时 AI 生成同类变式'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      );
    }

    // Mode: PracticeView.quiz (期末知识点自测)
    final coursesAsync = ref.watch(courseCoverageProvider);
    if (coursesAsync.isLoading && !coursesAsync.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    final courses = coursesAsync.asData?.value ?? const [];
    if (courses.isNotEmpty &&
        !courses.any((c) => c.material.id == _selectedMaterialId)) {
      _selectedMaterialId = courses.first.material.id;
    }
    final courseTags = _selectedMaterialId == null
        ? const <KnowledgeTag>[]
        : (ref.watch(courseTagsProvider(_selectedMaterialId!)).asData?.value ??
              const <KnowledgeTag>[]);

    return StudyList(
      children: [
        if (courses.isEmpty) ...[
          const EmptyStudyState(
            icon: Icons.school_outlined,
            label: '还没有课程知识清单。先导入老师划的期末复习重点，就能直接勾选知识点自测！',
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => context.push('/knowledge/import'),
            icon: const Icon(Icons.upload_file_outlined),
            label: const Text('去导入期末复习大纲'),
          ),
        ] else ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '1. 选择备考课程与重点',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    key: ValueKey('quiz_mat:$_selectedMaterialId'),
                    initialValue: _selectedMaterialId,
                    decoration: const InputDecoration(labelText: '课程清单'),
                    items: [
                      for (final c in courses)
                        DropdownMenuItem(
                          value: c.material.id,
                          child: Text(c.material.title),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      _selectedMaterialId = v;
                      _selectedTagIds.clear();
                    }),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in courseTags)
                        FilterChip(
                          label: Text(t.name),
                          selected: _selectedTagIds.contains(t.id),
                          onSelected: (sel) => setState(() {
                            if (sel) {
                              if (_selectedTagIds.length < 5) {
                                _selectedTagIds.add(t.id);
                              }
                            } else {
                              _selectedTagIds.remove(t.id);
                            }
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          key: ValueKey('quiz_cnt:$_targetCount'),
                          initialValue: _targetCount,
                          decoration: const InputDecoration(labelText: '自测题数'),
                          items: const [
                            DropdownMenuItem(value: 3, child: Text('3 题')),
                            DropdownMenuItem(value: 5, child: Text('5 题')),
                            DropdownMenuItem(value: 8, child: Text('8 题')),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _targetCount = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          key: ValueKey('quiz_diff:$_targetDifficulty'),
                          initialValue: _targetDifficulty,
                          decoration: const InputDecoration(labelText: '难度'),
                          items: [
                            for (var d = 1; d <= 5; d++)
                              DropdownMenuItem(
                                value: d,
                                child: Text('难度 $d 级'),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _targetDifficulty = v);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('答错 / 不会时自动收入错题本'),
                    subtitle: const Text('形成“期末自测 → 漏洞自动进错题本”闭环'),
                    value: _autoCaptureWrong,
                    onChanged: (v) => setState(() => _autoCaptureWrong = v),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: _generating
                            ? null
                            : () => _startKnowledgeQuiz(
                                generateNewWithAi: false,
                              ),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('开始自测（优先本地缓存）'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _generating
                            ? null
                            : () =>
                                  _startKnowledgeQuiz(generateNewWithAi: true),
                        icon: _generating
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.auto_awesome_rounded),
                        label: Text(_generating ? 'AI 出题中…' : 'AI 生成全新期末题'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRunner(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<MasteryColors>()!;
    final media = ref.watch(mediaStoreProvider);
    final item = _items[_index];
    final isObjective = StudyLabels.isObjectiveType(item.questionType);

    return StudyList(
      children: [
        Row(
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  minHeight: 8,
                  value: (_index + 1) / _items.length,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '${_index + 1} / ${_items.length}',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    StudyPill(
                      label: item.sourceLabel,
                      background: theme.colorScheme.primaryContainer,
                      foreground: theme.colorScheme.onPrimaryContainer,
                    ),
                    StudyPill(
                      label: item.subject,
                      background: theme.colorScheme.secondaryContainer,
                      foreground: theme.colorScheme.onSecondaryContainer,
                    ),
                    StudyPill(
                      label: StudyLabels.questionTypeLabel(item.questionType),
                    ),
                    StudyPill(label: '难度 ${item.difficulty}'),
                  ],
                ),
                const SizedBox(height: 16),
                SafeMathMarkdown(item.stem),
                if (item.figurePath case final fig?) ...[
                  const SizedBox(height: 12),
                  StoredImagePreview(
                    mediaStore: media,
                    relativePath: fig,
                    label: '题目配图',
                  ),
                ] else if (item.originalPath case final orig?) ...[
                  const SizedBox(height: 12),
                  StoredImagePreview(
                    mediaStore: media,
                    relativePath: orig,
                    label: '原题图',
                  ),
                ],
                const SizedBox(height: 16),
                if (isObjective) ...[
                  if (item.questionType == 'judge')
                    Row(
                      children: [
                        for (final entry in [('true', '正确'), ('false', '错误')])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: Builder(
                                builder: (context) {
                                  final selected = _selectedChoices.contains(
                                    entry.$1,
                                  );
                                  final expected = _expectedOptionSet(
                                    item,
                                  ).contains(entry.$1);
                                  Color? bg;
                                  BorderSide? side;
                                  if (_revealed) {
                                    if (expected) {
                                      bg = colors.mastered.withValues(
                                        alpha: 0.16,
                                      );
                                      side = BorderSide(
                                        color: colors.mastered,
                                        width: 1.5,
                                      );
                                    } else if (selected) {
                                      bg = colors.weak.withValues(alpha: 0.16);
                                      side = BorderSide(
                                        color: colors.weak,
                                        width: 1.5,
                                      );
                                    }
                                  } else if (selected) {
                                    bg = theme.colorScheme.primaryContainer;
                                    side = BorderSide(
                                      color: theme.colorScheme.primary,
                                      width: 1.5,
                                    );
                                  }
                                  return OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor: bg,
                                      side: side,
                                      minimumSize: const Size.fromHeight(48),
                                    ),
                                    onPressed: _revealed
                                        ? null
                                        : () => setState(() {
                                            _selectedChoices
                                              ..clear()
                                              ..add(entry.$1);
                                          }),
                                    child: Text(entry.$2),
                                  );
                                },
                              ),
                            ),
                          ),
                      ],
                    )
                  else
                    for (var i = 0; i < item.options.length; i++)
                      _OptionTile(
                        letter: StudyLabels.optionLetter(i),
                        content: item.options[i],
                        selected: _selectedChoices.contains(
                          StudyLabels.optionLetter(i),
                        ),
                        revealed: _revealed,
                        isCorrectOption: _expectedOptionSet(
                          item,
                        ).contains(StudyLabels.optionLetter(i)),
                        enabled: !_revealed,
                        onTap: () => setState(() {
                          final letter = StudyLabels.optionLetter(i);
                          if (item.questionType == 'multi_choice') {
                            if (!_selectedChoices.remove(letter)) {
                              _selectedChoices.add(letter);
                            }
                          } else {
                            _selectedChoices
                              ..clear()
                              ..add(letter);
                          }
                        }),
                      ),
                  if (!_revealed) ...[
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _selectedChoices.isEmpty
                          ? null
                          : () => _submitObjective(item),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: const Text('提交答案'),
                    ),
                  ],
                ] else if (!_revealed) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      '建议先在草稿纸或心里完整写出思路与关键步骤，再点开核对解析并自评掌握情况。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => setState(() => _revealed = true),
                    icon: const Icon(Icons.visibility_outlined),
                    label: const Text('查看参考答案与解析'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (_revealed) ...[
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_lastOutcome != null) ...[
                    Row(
                      children: [
                        Icon(
                          _lastOutcome == ReviewOutcome.correct ||
                                  _lastOutcome == ReviewOutcome.selfMastered
                              ? Icons.check_circle_rounded
                              : (_lastOutcome == ReviewOutcome.selfVague
                                    ? Icons.help_outline_rounded
                                    : Icons.highlight_off_rounded),
                          color: _lastOutcome == ReviewOutcome.correct ||
                                  _lastOutcome == ReviewOutcome.selfMastered
                              ? colors.mastered
                              : (_lastOutcome == ReviewOutcome.selfVague
                                    ? colors.vague
                                    : colors.weak),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            switch (_lastOutcome!) {
                              ReviewOutcome.correct => '回答正确！复习间隔已拉长',
                              ReviewOutcome.wrong => '答错了，已安排近期优先复习',
                              ReviewOutcome.selfMastered => '已标记为「完全掌握」',
                              ReviewOutcome.selfVague => '已标记为「有点模糊」，1~2 天后再巩固',
                              ReviewOutcome.selfForgot => '已标记为「不会」，明天优先安排复习',
                            },
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_capturedWrongNotice) ...[
                      const SizedBox(height: 8),
                      StudyPill(
                        label: '已自动收入错题本',
                        icon: Icons.bookmark_added_outlined,
                        background: colors.weak.withValues(alpha: 0.12),
                        foreground: colors.weak,
                      ),
                    ],
                    const Divider(height: 22),
                  ],
                  Text(
                    '参考答案',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.secondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SafeMathMarkdown(
                    item.answer.isEmpty ? '（未填写）' : item.answer,
                  ),
                  if (item.analysis.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      '详细解析',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.secondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SafeMathMarkdown(item.analysis),
                  ],
                  const SizedBox(height: 16),
                  if (!isObjective && _lastOutcome == null) ...[
                    Text(
                      '对照解析后，这道题你掌握得怎么样？',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _recordOutcome(
                              item,
                              ReviewOutcome.selfForgot,
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colors.weak,
                              minimumSize: const Size.fromHeight(46),
                            ),
                            child: const Text('不会'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () =>
                                _recordOutcome(item, ReviewOutcome.selfVague),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colors.vague,
                              minimumSize: const Size.fromHeight(46),
                            ),
                            child: const Text('有点模糊'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => _recordOutcome(
                              item,
                              ReviewOutcome.selfMastered,
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.mastered,
                              minimumSize: const Size.fromHeight(46),
                            ),
                            child: const Text('完全掌握'),
                          ),
                        ),
                      ],
                    ),
                  ] else
                    FilledButton.icon(
                      onPressed: _nextItem,
                      icon: Icon(
                        _index + 1 >= _items.length
                            ? Icons.flag_rounded
                            : Icons.arrow_forward_rounded,
                      ),
                      label: Text(
                        _index + 1 >= _items.length ? '完成本组练习' : '下一题',
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildCompletion(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<MasteryColors>()!;
    return StudyList(
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.92, end: 1.0),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutBack,
          builder: (context, scale, child) =>
              Transform.scale(scale: scale, child: child),
          child: Card(
            color: theme.colorScheme.primaryContainer.withValues(alpha: 0.65),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Icon(
                    Icons.celebration_rounded,
                    size: 52,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '本组练习完成！',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '所有复习进度、掌握度与学情看板已经实时同步更新。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      StudyPill(
                        label: '掌握 / 正确 $_masteredCount',
                        background: colors.mastered.withValues(alpha: 0.14),
                        foreground: colors.mastered,
                      ),
                      StudyPill(
                        label: '有点模糊 $_vagueCount',
                        background: colors.vague.withValues(alpha: 0.14),
                        foreground: colors.vague,
                      ),
                      StudyPill(
                        label: '待巩固 $_weakCount',
                        background: colors.weak.withValues(alpha: 0.14),
                        foreground: colors.weak,
                      ),
                      if (_capturedMistakeTotal > 0)
                        StudyPill(
                          label: '自动入错题本 $_capturedMistakeTotal 题',
                          icon: Icons.bookmark_added_outlined,
                        ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => context.go('/analytics'),
                          child: const Text('查看学情变化'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => context.pop(),
                          child: const Text('返回'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    required this.letter,
    required this.content,
    required this.selected,
    required this.revealed,
    required this.isCorrectOption,
    required this.enabled,
    required this.onTap,
  });

  final String letter;
  final String content;
  final bool selected;
  final bool revealed;
  final bool isCorrectOption;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<MasteryColors>()!;
    Color bg = theme.colorScheme.surface;
    Color border = theme.colorScheme.outlineVariant;
    Color badgeBg = theme.colorScheme.surfaceContainerHighest;
    Color badgeFg = theme.colorScheme.onSurfaceVariant;
    var borderWidth = 1.0;

    if (revealed) {
      if (isCorrectOption) {
        bg = colors.mastered.withValues(alpha: 0.14);
        border = colors.mastered;
        badgeBg = colors.mastered;
        badgeFg = Colors.white;
        borderWidth = 1.6;
      } else if (selected) {
        bg = colors.weak.withValues(alpha: 0.14);
        border = colors.weak;
        badgeBg = colors.weak;
        badgeFg = Colors.white;
        borderWidth = 1.6;
      }
    } else if (selected) {
      bg = theme.colorScheme.primaryContainer;
      border = theme.colorScheme.primary;
      badgeBg = theme.colorScheme.primary;
      badgeFg = Colors.white;
      borderWidth = 1.5;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border, width: borderWidth),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: badgeBg,
                child: Text(
                  letter,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: badgeFg,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: SafeMathMarkdown(content)),
            ],
          ),
        ),
      ),
    );
  }
}
