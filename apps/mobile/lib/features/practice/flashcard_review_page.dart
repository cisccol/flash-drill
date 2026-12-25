import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../app/layout.dart';
import '../../core/database/app_database.dart';
import '../../core/database/practice_repository.dart';
import '../../core/models/study_labels.dart';
import '../../core/review/sm2_scheduler.dart';
import '../../core/widgets/safe_math_markdown.dart';
import '../../core/widgets/study_badges.dart';

class FlashcardReviewPage extends ConsumerStatefulWidget {
  const FlashcardReviewPage({this.materialId, super.key});
  final String? materialId;

  @override
  ConsumerState<FlashcardReviewPage> createState() =>
      _FlashcardReviewPageState();
}

class _FlashcardReviewPageState extends ConsumerState<FlashcardReviewPage> {
  String? _selectedMaterialId;
  String? _sessionId;
  List<KnowledgeTag> _deck = [];
  int _index = 0;
  bool _flipped = false;
  bool _finished = false;
  bool _loading = true;
  int _mastered = 0;
  int _vague = 0;
  int _forgot = 0;
  DateTime _cardStartedAt = DateTime.now();

  @override
  void initState() {
    super.initState();
    _selectedMaterialId = widget.materialId;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDeck());
  }

  Future<void> _loadDeck() async {
    setState(() => _loading = true);
    try {
      final repo = ref.read(knowledgeRepositoryProvider);
      final now = DateTime.now().toUtc();
      var due = await repo.dueFlashcards(now, materialId: _selectedMaterialId);
      if (due.isEmpty) {
        final all = await repo.listTags(materialId: _selectedMaterialId);
        due = all.where((t) => t.summary.trim().isNotEmpty).toList();
      }
      if (!mounted) return;
      if (due.isEmpty) {
        setState(() {
          _deck = const [];
          _sessionId = null;
          _loading = false;
        });
        return;
      }
      final session = await ref
          .read(practiceRepositoryProvider)
          .start(PracticeMode.knowledgeFlashcard, totalCount: due.length);
      if (!mounted) return;
      setState(() {
        _sessionId = session.id;
        _deck = due;
        _index = 0;
        _flipped = false;
        _finished = false;
        _mastered = 0;
        _vague = 0;
        _forgot = 0;
        _cardStartedAt = DateTime.now();
        _loading = false;
      });
    } finally {
      if (mounted && _loading) setState(() => _loading = false);
    }
  }

  Future<void> _rate(ReviewOutcome outcome) async {
    if (_sessionId == null || _index >= _deck.length) return;
    final tag = _deck[_index];
    final elapsed = DateTime.now().difference(_cardStartedAt).inSeconds;
    await ref
        .read(practiceRepositoryProvider)
        .record(
          AttemptInput(
            sessionId: _sessionId!,
            target: PracticeTarget.knowledgeTag,
            targetId: tag.id,
            outcome: outcome,
            durationSec: elapsed < 0 ? 0 : elapsed,
          ),
          now: DateTime.now().toUtc(),
        );
    if (!mounted) return;
    if (outcome == ReviewOutcome.selfMastered) {
      _mastered++;
    } else if (outcome == ReviewOutcome.selfVague) {
      _vague++;
    } else {
      _forgot++;
    }

    if (_index + 1 >= _deck.length) {
      await ref.read(practiceRepositoryProvider).finish(_sessionId!);
      if (!mounted) return;
      setState(() => _finished = true);
    } else {
      setState(() {
        _index++;
        _flipped = false;
        _cardStartedAt = DateTime.now();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<MasteryColors>()!;
    final courses = ref.watch(courseCoverageProvider).asData?.value ?? const [];

    return Scaffold(
      appBar: AppBar(title: const Text('知识点背诵卡')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _finished
          ? StudyList(
              children: [
                Card(
                  color: theme.colorScheme.secondaryContainer.withValues(
                    alpha: 0.6,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          size: 48,
                          color: colors.mastered,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          '本轮背诵完成！',
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            StudyPill(
                              label: '完全掌握 $_mastered',
                              background: colors.mastered.withValues(
                                alpha: 0.14,
                              ),
                              foreground: colors.mastered,
                            ),
                            StudyPill(
                              label: '有点模糊 $_vague',
                              background: colors.vague.withValues(alpha: 0.14),
                              foreground: colors.vague,
                            ),
                            StudyPill(
                              label: '明天重背 $_forgot',
                              background: colors.weak.withValues(alpha: 0.14),
                              foreground: colors.weak,
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: () => context.pop(),
                          child: const Text('返回'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            )
          : _deck.isEmpty
          ? StudyList(
              children: [
                const EmptyStudyState(
                  icon: Icons.view_carousel_outlined,
                  label: '还没有带要点摘要的知识点卡片。先导入一份课程复习重点吧！',
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => context.push('/knowledge/import'),
                  icon: const Icon(Icons.upload_file_outlined),
                  label: const Text('去导入课程复习重点'),
                ),
              ],
            )
          : StudyList(
              children: [
                if (courses.isNotEmpty) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          label: const Text('全部课程重点'),
                          selected: _selectedMaterialId == null,
                          onSelected: (_) {
                            _selectedMaterialId = null;
                            _loadDeck();
                          },
                        ),
                        const SizedBox(width: 6),
                        for (final c in courses) ...[
                          ChoiceChip(
                            label: Text(c.material.title),
                            selected: _selectedMaterialId == c.material.id,
                            onSelected: (_) {
                              _selectedMaterialId = c.material.id;
                              _loadDeck();
                            },
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          minHeight: 8,
                          value: (_index + 1) / _deck.length,
                          color: colors.mastered,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '${_index + 1} / ${_deck.length}',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Builder(
                  builder: (context) {
                    final card = _deck[_index];
                    return Card(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(22),
                        onTap: () => setState(() => _flipped = !_flipped),
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  StudyPill(
                                    label: StudyLabels.subjectLabel(
                                      card.subject,
                                    ),
                                    background:
                                        theme.colorScheme.secondaryContainer,
                                    foreground:
                                        theme.colorScheme.onSecondaryContainer,
                                  ),
                                  ExamWeightBadge(weight: card.examWeight),
                                  MasteryBadge(score: card.masteryScore),
                                ],
                              ),
                              const SizedBox(height: 22),
                              Text(
                                card.name,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 16),
                              AnimatedCrossFade(
                                duration: const Duration(milliseconds: 220),
                                crossFadeState: _flipped
                                    ? CrossFadeState.showSecond
                                    : CrossFadeState.showFirst,
                                firstChild: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(20),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surface,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                      color: theme.colorScheme.outlineVariant,
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      Icon(
                                        Icons.touch_app_outlined,
                                        color: theme.colorScheme.primary,
                                        size: 28,
                                      ),
                                      const SizedBox(height: 8),
                                      const Text(
                                        '先在脑中回忆该知识点的核心定义、公式与易错提醒',
                                        textAlign: TextAlign.center,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '点击卡片翻面核对答案',
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                              color: theme.colorScheme.primary,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                secondChild: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(18),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.secondaryContainer
                                        .withValues(alpha: 0.35),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: SafeMathMarkdown(card.summary),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 18),
                if (!_flipped)
                  FilledButton.icon(
                    onPressed: () => setState(() => _flipped = true),
                    icon: const Icon(Icons.flip_rounded),
                    label: const Text('翻面查看核心要点'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _rate(ReviewOutcome.selfForgot),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colors.weak,
                            minimumSize: const Size.fromHeight(48),
                          ),
                          child: const Text('不会'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _rate(ReviewOutcome.selfVague),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colors.vague,
                            minimumSize: const Size.fromHeight(48),
                          ),
                          child: const Text('有点模糊'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => _rate(ReviewOutcome.selfMastered),
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.mastered,
                            minimumSize: const Size.fromHeight(48),
                          ),
                          child: const Text('完全掌握'),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
    );
  }
}
