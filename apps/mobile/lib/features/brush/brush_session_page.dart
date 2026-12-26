import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../core/database/app_database.dart';
import '../../core/import/exam_paper_parser.dart';
import '../../core/models/study_labels.dart';
import '../../core/storage/study_prefs.dart';
import 'brush_answer_grid.dart';
import 'brush_diagnosis.dart';
import 'brush_models.dart';
import 'brush_preferences.dart';
import 'brush_question_view.dart';
import 'brush_ui.dart';
import 'scratchpad_overlay.dart';

class BrushSessionPage extends ConsumerStatefulWidget {
  const BrushSessionPage({
    required this.mode,
    this.deckId,
    this.questionType,
    this.startIndex = 0,
    this.count,
    this.minutes = 0,
    this.customQuestions = const [],
    super.key,
  });

  final BrushMode mode;
  final String? deckId;
  final String? questionType;
  final int startIndex;
  final int? count;
  final int minutes;
  final List<ParsedExamQuestion> customQuestions;

  @override
  ConsumerState<BrushSessionPage> createState() => _BrushSessionPageState();
}

enum _SessionView { questions, result, review }

class _QuestionAiState {
  bool loading = false;
  bool needsKey = false;
  String? explain;
  String? error;
}

class _BrushSessionPageState extends ConsumerState<BrushSessionPage> {
  List<DeckQuestion> _questions = const [];
  List<int> _order = const [];
  final _answers = <int, String>{};
  final _grades = <int, bool>{};
  final _revealed = <int>{};
  final _expandedExplanations = <int>{};
  List<DeckQuestion> _examWrongQuestions = const [];
  final _aiByQuestion = <int, _QuestionAiState>{};
  final _favorites = <int>{};
  final _starPending = <int>{};
  final _savedWrong = <int>{};
  PageController? _pages;
  int _index = 0;
  Timer? _autoAdvance;
  Timer? _examClock;
  DateTime? _startedAt;
  int _elapsedSeconds = 0;
  _SessionView _view = _SessionView.questions;
  bool _loading = true;
  bool _loadFailed = false;
  bool _writingOnPage = false;
  bool _submitting = false;
  bool _exitDialog = false;
  bool _mastering = false;

  bool get _examInProgress =>
      widget.mode == BrushMode.exam && _view == _SessionView.questions;
  bool get _transient => widget.mode == BrushMode.custom;
  bool get _lastPage => _index == _order.length - 1;
  int get _currentQuestion => _order[_index];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _autoAdvance?.cancel();
    _examClock?.cancel();
    _pages?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final repo = ref.read(deckRepositoryProvider);
      final deckId = widget.deckId;
      final questionType = widget.questionType;
      var questions = switch (widget.mode) {
        BrushMode.wrongBook => await repo.listWrongBook(
          deckId: deckId,
          questionType: questionType,
        ),
        BrushMode.favorites => await repo.listFavorites(
          deckId: deckId,
          questionType: questionType,
        ),
        BrushMode.custom => _customQuestions(),
        _ =>
          deckId == null
              ? <DeckQuestion>[]
              : await repo.listDeckQuestions(
                  deckId,
                  questionType: questionType,
                  excludeMastered: widget.mode != BrushMode.exam,
                ),
      };
      if (widget.mode == BrushMode.random || widget.mode == BrushMode.exam) {
        questions = questions.toList()..shuffle();
      }
      final count = widget.count;
      if (widget.mode == BrushMode.exam &&
          count != null &&
          count > 0 &&
          count < questions.length) {
        questions = questions.take(count).toList();
      }
      if (!mounted) return;
      final index = widget.mode == BrushMode.sequential && questions.isNotEmpty
          ? widget.startIndex.clamp(0, questions.length - 1)
          : 0;
      setState(() {
        _questions = questions;
        _order = List.generate(questions.length, (index) => index);
        _favorites.addAll([
          for (final (i, q) in questions.indexed)
            if (q.isFavorite) i,
        ]);
        _index = index;
        _pages = PageController(initialPage: index);
        _loading = false;
      });
      if (questions.isEmpty) return;
      if (_examInProgress) {
        _startedAt = DateTime.now();
        _examClock = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
      } else {
        unawaited(_savePosition(index));
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadFailed = true;
        });
      }
    }
  }

  List<DeckQuestion> _customQuestions() {
    final parser = ref.read(examPaperParserProvider);
    final now = DateTime.now();
    return [
      for (final (index, source) in widget.customQuestions.indexed)
        _transientQuestion(parser.normalizeQuestion(source), index, now),
    ];
  }

  DeckQuestion _transientQuestion(
    ParsedExamQuestion item,
    int index,
    DateTime now,
  ) => DeckQuestion(
    id: 'transient-$index',
    createdAt: now,
    updatedAt: now,
    deckId: '',
    orderIndex: index,
    questionType: item.questionType,
    stem: item.stem,
    optionsJson: StudyLabels.encodeStringList(item.options),
    answer: item.answer,
    analysis: item.analysis,
    sectionTitle: item.sectionTitle,
    isFavorite: false,
    isMastered: false,
    attemptCount: 0,
    correctCount: 0,
    wrongCount: 0,
    consecutiveCorrect: 0,
    inWrongBook: false,
  );

  int get _examLimitSeconds => math.max(0, widget.minutes) * 60;

  void _tick() {
    if (_submitting) return;
    final elapsed = _examTime();
    if (elapsed != _elapsedSeconds) setState(() => _elapsedSeconds = elapsed);
    if (_examLimitSeconds > 0 && elapsed >= _examLimitSeconds) {
      _examClock?.cancel();
      unawaited(_submitExam());
    }
  }

  int _examTime() => _startedAt == null
      ? 0
      : math.max(0, DateTime.now().difference(_startedAt!).inSeconds);

  String _formatTime(int seconds) {
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final remainder = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$remainder';
  }

  Future<void> _savePosition(int index) async {
    final deckId = widget.deckId;
    if (widget.mode != BrushMode.sequential || deckId == null) return;
    final type = widget.questionType;
    try {
      if (type == null) {
        await ref
            .read(deckRepositoryProvider)
            .updateLastPosition(deckId, index);
      } else {
        await ref
            .read(studyPrefsProvider.notifier)
            .updatePrefs(
              (prefs) => prefs.withTypePosition(deckId, type, index),
            );
      }
    } catch (_) {
      if (mounted) brushMessage(context, '保存刷题位置失败。');
    }
  }

  void _changePage(int index) {
    _autoAdvance?.cancel();
    if (index >= _order.length || _index == index) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _index = index;
      _writingOnPage = false;
    });
    unawaited(_savePosition(index));
  }

  void _goToPage(int index, {bool jump = false}) {
    _autoAdvance?.cancel();
    final pages = _pages;
    if (pages == null || !pages.hasClients || index == _index) return;
    if (jump) {
      pages.jumpToPage(index);
    } else {
      unawaited(
        pages.animateToPage(
          index,
          duration: const Duration(milliseconds: 245),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  void _setAnswer(int index, String value) {
    if (_submitting ||
        _mastering ||
        _view == _SessionView.review ||
        _grades.containsKey(index) ||
        _revealed.contains(index)) {
      return;
    }
    setState(() {
      if (value.trim().isEmpty) {
        _answers.remove(index);
      } else {
        _answers[index] = value;
      }
    });
  }

  void _answer(int index, String value) {
    final question = _questions[index];
    if (question.questionType == 'multi_choice' &&
        StudyLabels.decodeStringList(question.optionsJson).isNotEmpty) {
      final selected = choiceLetters(_answers[index] ?? '');
      if (!selected.remove(value)) selected.add(value);
      _setAnswer(index, (selected.toList()..sort()).join(','));
    } else {
      _setAnswer(index, value);
      if (!_examInProgress &&
          StudyLabels.isObjectiveType(question.questionType) &&
          (question.questionType == 'judge' ||
              StudyLabels.decodeStringList(question.optionsJson).isNotEmpty)) {
        _confirmChoice(index);
      }
    }
  }

  void _confirmChoice(int index) {
    if (_mastering) return;
    if (_examInProgress) {
      if (!_lastPage) _goToPage(_index + 1);
      return;
    }
    final question = _questions[index];
    if (question.answer.trim().isEmpty) {
      _reveal(index);
      return;
    }
    unawaited(
      _grade(index, matchesBrushAnswer(question, _answers[index] ?? '')),
    );
  }

  void _reveal(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _revealed.add(index);
      _expandedExplanations.add(index);
    });
  }

  Future<void> _grade(int index, bool correct) async {
    if (_view != _SessionView.questions ||
        _mastering ||
        _examInProgress ||
        _grades.containsKey(index)) {
      return;
    }
    final prefs = ref.read(studyPrefsProvider).value ?? const StudyPrefs();
    final type = _questions[index].questionType;
    final fastCorrect =
        correct &&
        prefs.autoAdvanceOnCorrect &&
        (type == 'single_choice' || type == 'judge');
    setState(() {
      _grades[index] = correct;
      if (!fastCorrect) _expandedExplanations.add(index);
    });
    unawaited(HapticFeedback.selectionClick());
    if (fastCorrect &&
        _currentQuestion == index &&
        !_lastPage &&
        !_writingOnPage) {
      _autoAdvance?.cancel();
      _autoAdvance = Timer(const Duration(milliseconds: 280), () {
        final pages = _pages;
        if (!mounted ||
            _order.isEmpty ||
            _currentQuestion != index ||
            _lastPage ||
            _writingOnPage ||
            ModalRoute.of(context)?.isCurrent != true ||
            ref.read(studyPrefsProvider).value?.autoAdvanceOnCorrect == false ||
            pages == null ||
            !pages.hasClients) {
          return;
        }
        unawaited(
          pages.nextPage(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
          ),
        );
      });
    }
    if (_transient) return;
    try {
      final result = await ref
          .read(deckRepositoryProvider)
          .recordAnswer(
            questionId: _questions[index].id,
            userAnswer: (_answers[index] ?? '').trim(),
            isCorrect: correct,
            slayThreshold: prefs.slayThreshold,
          );
      if (!mounted) return;
      if (!correct && result.question.inWrongBook) {
        setState(() => _savedWrong.add(index));
      }
      if (widget.mode == BrushMode.wrongBook && result.slayed) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              backgroundColor: BrushColors.of(context).correctBg,
              content: Text(
                '已斩除 ✓',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          );
      }
    } catch (_) {
      if (!mounted) return;
      if (_order.isNotEmpty && _currentQuestion == index) {
        _autoAdvance?.cancel();
      }
      setState(() {
        _grades.remove(index);
        if (!_revealed.contains(index)) _expandedExplanations.remove(index);
      });
      brushMessage(context, '作答记录保存失败，请重试。');
    }
  }

  Future<void> _masterQuestion(int questionIndex) async {
    if (_mastering) return;
    _autoAdvance?.cancel();
    setState(() => _mastering = true);
    try {
      await ref
          .read(deckRepositoryProvider)
          .setQuestionMastered(_questions[questionIndex].id, true);
      if (!mounted) return;
      final oldPages = _pages;
      setState(() {
        final removedAt = _order.indexOf(questionIndex);
        _order.removeAt(removedAt);
        if (removedAt < _index) _index--;
        _index = _index.clamp(0, math.max(0, _order.length - 1));
        _pages = _order.isEmpty
            ? null
            : PageController(initialPage: _index, keepPage: false);
        _writingOnPage = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => oldPages?.dispose());
      FocusManager.instance.primaryFocus?.unfocus();
      unawaited(_savePosition(_index));
      brushMessage(context, '已标熟，后续刷题不再出现（模拟考仍保留）');
    } catch (_) {
      if (mounted) brushMessage(context, '标熟失败，请重试。');
    } finally {
      if (mounted) setState(() => _mastering = false);
    }
  }

  Future<void> _toggleStar(int index) async {
    if (_transient || _starPending.contains(index)) return;
    setState(() => _starPending.add(index));
    try {
      await ref
          .read(deckRepositoryProvider)
          .toggleFavorite(_questions[index].id);
      if (mounted) {
        setState(() {
          if (!_favorites.remove(index)) _favorites.add(index);
        });
      }
    } catch (_) {
      if (mounted) brushMessage(context, '收藏更新失败，请重试。');
    } finally {
      if (mounted) setState(() => _starPending.remove(index));
    }
  }

  Future<void> _requestExit() async {
    if (_submitting || _exitDialog) return;
    if (_examInProgress && _questions.isNotEmpty) {
      _exitDialog = true;
      final leave = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('退出本次考试？'),
          content: const Text('交卷前退出，本次作答将丢失。'),
          actions: [
            TextButton(
              onPressed: () => dialog.pop(false),
              child: const Text('继续考试'),
            ),
            FilledButton(
              onPressed: () => dialog.pop(true),
              child: const Text('退出考试'),
            ),
          ],
        ),
      );
      _exitDialog = false;
      if (!mounted || leave != true || _submitting || !_examInProgress) return;
    }
    _leaveRoute();
  }

  void _leaveRoute() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  Future<void> _submitExam() async {
    final deckId = widget.deckId;
    if (!_examInProgress || _submitting || deckId == null) return;
    final elapsed = _examTime();
    final grades = {
      for (final (index, q) in _questions.indexed)
        index: matchesBrushAnswer(q, _answers[index] ?? ''),
    };
    final wrong = [
      for (final (index, q) in _questions.indexed)
        if (!grades[index]!) q.id,
    ];
    final prefs = ref.read(studyPrefsProvider).value ?? const StudyPrefs();
    final repo = ref.read(deckRepositoryProvider);
    setState(() => _submitting = true);
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      // A retry must never apply some answers twice or produce two records.
      final wrongQuestions = <DeckQuestion>[];
      final savedWrong = <int>{};
      await ref.read(databaseProvider).transaction(() async {
        for (final (index, q) in _questions.indexed) {
          final result = await repo.recordAnswer(
            questionId: q.id,
            userAnswer: (_answers[index] ?? '').trim(),
            isCorrect: grades[index]!,
            slayThreshold: prefs.slayThreshold,
          );
          if (!grades[index]!) {
            wrongQuestions.add(result.question);
            if (result.question.inWrongBook) savedWrong.add(index);
          }
        }
        await repo.saveExamRecord(
          deckId: deckId,
          totalCount: _questions.length,
          correctCount: _questions.length - wrong.length,
          wrongCount: wrong.length,
          durationSec: elapsed,
          wrongQuestionIds: wrong,
        );
      });
      if (!mounted) return;
      _examClock?.cancel();
      setState(() {
        _elapsedSeconds = elapsed;
        _grades.addAll(grades);
        _savedWrong.addAll(savedWrong);
        _examWrongQuestions = wrongQuestions;
        _view = _SessionView.result;
        _writingOnPage = false;
      });
    } catch (_) {
      if (mounted) brushMessage(context, '交卷失败，作答已保留，请重新交卷。');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _review({int initial = 0, bool wrongOnly = false}) {
    final oldPages = _pages;
    setState(() {
      _order = [
        for (final index in Iterable<int>.generate(_questions.length))
          if (!wrongOnly || _grades[index] == false) index,
      ];
      _expandedExplanations.addAll(_order);
      _index = initial;
      _pages = PageController(initialPage: initial, keepPage: false);
      _view = _SessionView.review;
    });
    oldPages?.dispose();
  }

  Future<void> _requestAi(int index, {required bool similar}) async {
    final state = _aiByQuestion.putIfAbsent(index, _QuestionAiState.new);
    if (state.loading) return;
    _autoAdvance?.cancel();
    setState(() {
      state.loading = true;
      state.needsKey = false;
      state.error = null;
    });
    final service = ref.read(deckAiServiceProvider);
    final question = _questions[index];
    try {
      if (similar) {
        final items = await service.generateSimilarQuestions(
          question: question,
          count: 3,
        );
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          unawaited(
            context.push<void>(BrushMode.custom.location(), extra: items),
          );
        }
      } else {
        final explanation = await service.explainQuestion(question: question);
        if (mounted) setState(() => state.explain = explanation);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        state.needsKey = needsBrushApiKey(error);
        if (!state.needsKey) state.error = brushError(error, 'AI 暂时无法处理，请重试。');
      });
    } finally {
      if (mounted) setState(() => state.loading = false);
    }
  }

  void _openPreferences() {
    _autoAdvance?.cancel();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => const SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(22, 0, 22, 20),
          child: BrushPreferences(session: true),
        ),
      ),
    );
  }

  AnswerMark _mark(int questionIndex) => switch (_grades[questionIndex]) {
    true => AnswerMark.correct,
    false => AnswerMark.wrong,
    null when _examInProgress && _answers.containsKey(questionIndex) =>
      AnswerMark.selected,
    _ => AnswerMark.unanswered,
  };

  Future<void> _openAnswerSheet() async {
    _autoAdvance?.cancel();
    final correct = _order.where((index) => _grades[index] == true).length;
    final wrong = _order.where((index) => _grades[index] == false).length;
    final selected = _examInProgress ? _answers.length : 0;
    final jumpTo = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: 0.62,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '答题卡',
                            style: Theme.of(sheet).textTheme.titleLarge,
                          ),
                        ),
                        if (_examInProgress)
                          FilledButton.tonal(
                            onPressed: _submitting
                                ? null
                                : () {
                                    sheet.pop();
                                    _submitExam();
                                  },
                            child: const Text('交卷'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _examInProgress
                          ? '已答 $selected · 未答 ${_order.length - selected}'
                          : '对 $correct · 错 $wrong · 未答 ${_order.length - correct - wrong}',
                    ),
                  ],
                ),
              ),
              Expanded(
                child: BrushAnswerGrid(
                  count: _order.length,
                  markAt: (index) => _mark(_order[index]),
                  favoriteAt: (index) => _favorites.contains(_order[index]),
                  current: _index,
                  onJump: (index) => sheet.pop(index),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted &&
        jumpTo != null &&
        _view != _SessionView.result &&
        !_submitting) {
      _goToPage(jumpTo, jump: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(studyPrefsProvider).value ?? const StudyPrefs();
    if (_view == _SessionView.result) return _examResult(context);
    if (_order.isEmpty) {
      final allMastered = _questions.isNotEmpty;
      return Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: _leaveRoute),
          title: const Text('刷题'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : BrushEmpty(
                icon: allMastered
                    ? Icons.celebration_outlined
                    : Icons.inbox_outlined,
                title: allMastered
                    ? '本组题目已全部标熟！'
                    : _loadFailed
                    ? '暂时无法读取题目'
                    : '这里还没有题目',
                actions: [
                  if (_loadFailed)
                    FilledButton(
                      onPressed: () {
                        setState(() {
                          _loading = true;
                          _loadFailed = false;
                        });
                        unawaited(_load());
                      },
                      child: const Text('重试'),
                    )
                  else
                    TextButton(onPressed: _leaveRoute, child: const Text('返回')),
                ],
              ),
      );
    }

    final theme = Theme.of(context);
    final current = _currentQuestion;
    final position = _view == _SessionView.review
        ? '${current + 1} / ${_questions.length}'
        : '${_index + 1} / ${_order.length}';
    final questionType = widget.questionType;
    final colors = theme.colorScheme;
    final time = _examLimitSeconds == 0
        ? _elapsedSeconds
        : math.max(0, _examLimitSeconds - _elapsedSeconds);
    return PopScope(
      canPop: !_examInProgress && _view != _SessionView.review,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_view == _SessionView.review) {
          setState(() => _view = _SessionView.result);
        } else {
          unawaited(_requestExit());
        }
      },
      child: Scaffold(
        resizeToAvoidBottomInset: true,
        appBar: AppBar(
          centerTitle: true,
          leading: BackButton(
            onPressed: _submitting
                ? null
                : () {
                    if (_view == _SessionView.review) {
                      setState(() => _view = _SessionView.result);
                    } else {
                      unawaited(_requestExit());
                    }
                  },
          ),
          title: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  questionType == null
                      ? position
                      : '${brushTypeFilterLabel(questionType)} · $position',
                ),
                if (_examInProgress) ...[
                  const SizedBox(width: 8),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      child: Text(
                        _formatTime(time),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            if (!_examInProgress && !_transient && _view != _SessionView.review)
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: _mastering ? null : () => _masterQuestion(current),
                child: const Text('标熟'),
              ),
            IconButton(
              tooltip: '草稿纸',
              icon: Icon(
                Icons.draw_outlined,
                color: _writingOnPage ? colors.primary : null,
              ),
              onPressed: _submitting
                  ? null
                  : () {
                      _autoAdvance?.cancel();
                      FocusManager.instance.primaryFocus?.unfocus();
                      setState(() => _writingOnPage = !_writingOnPage);
                    },
            ),
            IconButton(
              tooltip: _favorites.contains(current) ? '取消收藏' : '收藏此题',
              icon: Icon(
                _favorites.contains(current)
                    ? Icons.star_rounded
                    : Icons.star_border_rounded,
                color: _favorites.contains(current)
                    ? BrushColors.of(context).favorite
                    : null,
              ),
              onPressed:
                  _transient || _starPending.contains(current) || _submitting
                  ? null
                  : () => _toggleStar(current),
            ),
            IconButton(
              tooltip: '刷题设置',
              icon: const Icon(Icons.tune_rounded),
              onPressed: _submitting ? null : _openPreferences,
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(3),
            child: LinearProgressIndicator(
              value: (_index + 1) / _order.length,
              minHeight: 3,
              backgroundColor: colors.primaryContainer,
            ),
          ),
        ),
        body: AbsorbPointer(
          absorbing: _submitting,
          child: Stack(
            fit: StackFit.expand,
            children: [
              NotificationListener<ScrollStartNotification>(
                onNotification: (notification) {
                  if (notification.metrics.axis == Axis.horizontal &&
                      notification.dragDetails != null) {
                    _autoAdvance?.cancel();
                  }
                  return false;
                },
                child: PageView.builder(
                  key: ObjectKey(_pages),
                  controller: _pages,
                  itemCount: _order.length,
                  onPageChanged: _changePage,
                  itemBuilder: (_, page) => _questionPage(_order[page], prefs),
                ),
              ),
              Offstage(
                offstage: !_writingOnPage,
                child: BrushWidth(
                  child: ScratchpadOverlay(
                    key: ValueKey(_questions[current].id),
                    onClose: () => setState(() => _writingOnPage = false),
                  ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: BrushBottomBar(
          child: Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: _index == 0 || _submitting
                      ? null
                      : () => _goToPage(_index - 1),
                  child: const Text('上一题'),
                ),
              ),
              Expanded(
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                  onPressed: _submitting ? null : _openAnswerSheet,
                  child: Text(
                    '答题卡  ${_index + 1}/${_order.length}',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              Expanded(child: _nextButton()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _nextButton() {
    if (!_lastPage) {
      return FilledButton.tonal(
        onPressed: _submitting ? null : () => _goToPage(_index + 1),
        child: const Text('下一题'),
      );
    }
    if (_examInProgress) {
      return FilledButton(
        onPressed: _submitting ? null : _submitExam,
        child: Text(_submitting ? '交卷中…' : '交卷'),
      );
    }
    if (_view == _SessionView.review) {
      return FilledButton.tonal(
        onPressed: () => setState(() => _view = _SessionView.result),
        child: const Text('考试结果'),
      );
    }
    return FilledButton(onPressed: _leaveRoute, child: const Text('完成本轮'));
  }

  Widget _questionPage(int index, StudyPrefs prefs) {
    final question = _questions[index];
    final ai = _aiByQuestion[index];
    return BrushQuestionView(
      key: ValueKey(question.id),
      question: question,
      fontScale: prefs.fontScale.clamp(0.85, 1.5),
      answer: _answers[index] ?? '',
      grade: _grades[index],
      isExam: _examInProgress,
      revealed: _revealed.contains(index),
      onAnswer: (value) => _answer(index, value),
      onConfirm: () => _confirmChoice(index),
      onReveal: () => _reveal(index),
      explanationExpanded: _expandedExplanations.contains(index),
      onShowExplanation: () {
        _autoAdvance?.cancel();
        setState(() => _expandedExplanations.add(index));
      },
      onSelfGrade: (correct) => _grade(index, correct),
      explanation: BrushExplanation(
        question: question,
        fontScale: prefs.fontScale.clamp(0.85, 1.5),
        addedToWrongBook: _savedWrong.contains(index),
        loading: ai?.loading ?? false,
        needsKey: ai?.needsKey ?? false,
        isCurrent: _currentQuestion == index,
        aiText: ai?.explain,
        error: ai?.error,
        onExplain: () => _requestAi(index, similar: false),
        onSimilar: () => _requestAi(index, similar: true),
      ),
    );
  }

  Widget _examResult(BuildContext context) {
    final total = _questions.length;
    final correct = _grades.values.where((grade) => grade).length;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('考试结果')),
      body: BrushWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: BrushCard(
                child: Column(
                  children: [
                    Text(
                      '${(correct * 100 / total).round()} 分',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text('答对 $correct / $total 题'),
                    Text(
                      '用时 ${_formatTime(_elapsedSeconds)}',
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (_examWrongQuestions.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      BrushDiagnosisButton(
                        wrongQuestions: _examWrongQuestions,
                        contextTitle: '模拟考试',
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Expanded(
              child: BrushAnswerGrid(
                count: total,
                markAt: _mark,
                favoriteAt: _favorites.contains,
                onJump: (index) => _review(initial: index),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: BrushBottomBar(
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: correct == total
                    ? null
                    : () => _review(wrongOnly: true),
                child: const Text('只看错题'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: () => context.go('/'),
                child: const Text('返回首页'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
