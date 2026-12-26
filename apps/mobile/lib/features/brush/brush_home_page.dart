import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../core/database/deck_repository.dart';
import '../decks/deck_actions.dart';
import 'brush_models.dart';
import 'brush_ui.dart';

class BrushHomePage extends ConsumerStatefulWidget {
  const BrushHomePage({super.key});

  @override
  ConsumerState<BrushHomePage> createState() => _BrushHomePageState();
}

class _BrushHomePageState extends ConsumerState<BrushHomePage> {
  bool _seeding = false;

  Future<void> _loadStarter() async {
    setState(() => _seeding = true);
    try {
      final deck = await ref.read(sampleDeckSeederProvider).seedStarterDeck();
      if (!mounted) return;
      await ref
          .read(studyPrefsProvider.notifier)
          .updatePrefs((prefs) => prefs.copyWith(activeDeckId: deck.id));
    } catch (_) {
      if (mounted) brushMessage(context, '暂时无法加载体验题库，请重试。');
    } finally {
      if (mounted) setState(() => _seeding = false);
    }
  }

  Future<void> _chooseDeck(List<DeckWithStats> decks, String current) async {
    final selection = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: ListView.builder(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          itemCount: decks.length + 2,
          itemBuilder: (_, index) {
            if (index == 0) {
              return ListTile(
                title: Text(
                  '切换题库',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              );
            }
            if (index == decks.length + 1) {
              return ListTile(
                leading: const Icon(Icons.add_rounded),
                title: const Text('导入新题库'),
                onTap: () => sheetContext.pop(''),
              );
            }
            final item = decks[index - 1];
            return ListTile(
              leading: const Icon(Icons.collections_bookmark_outlined),
              title: Text(item.deck.title),
              subtitle: Text('${item.totalCount} 题'),
              trailing: item.deck.id == current
                  ? Icon(
                      Icons.check_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    )
                  : null,
              onTap: () => sheetContext.pop(item.deck.id),
            );
          },
        ),
      ),
    );
    if (!mounted || selection == null) return;
    if (selection.isEmpty) {
      context.push('/import');
      return;
    }
    try {
      await ref
          .read(studyPrefsProvider.notifier)
          .updatePrefs((prefs) => prefs.copyWith(activeDeckId: selection));
    } catch (_) {
      if (mounted) brushMessage(context, '切换题库失败，请重试。');
    }
  }

  Future<void> _openExam(DeckWithStats item) async {
    final selection = await showModalBottomSheet<(int, int, String?)>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _ExamOptions(deck: item),
    );
    if (!mounted || selection == null) return;
    final (count, minutes, questionType) = selection;
    context.push(
      BrushMode.exam.location(
        deckId: item.deck.id,
        count: count,
        questionType: questionType,
        minutes: minutes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final decks = ref.watch(decksWithStatsProvider);
    final prefs = ref.watch(studyPrefsProvider).value;
    final selectedId = prefs?.activeDeckId;
    final today =
        ref.watch(overallBrushStatsProvider).value?.todayAnswered ?? 0;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: decks.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => BrushEmpty(
            icon: Icons.error_outline,
            title: '暂时无法读取题库',
            actions: [
              TextButton(
                onPressed: () => ref.invalidate(decksWithStatsProvider),
                child: const Text('重试'),
              ),
            ],
          ),
          data: (items) {
            final item = activeDeck(items, selectedId);
            if (item == null) {
              return BrushEmpty(
                icon: Icons.collections_bookmark_outlined,
                title: '从一套题库开始',
                message: '导入你的练习题，随时回来继续刷。',
                actions: [
                  FilledButton.icon(
                    onPressed: () => context.push('/import'),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('导入第一套题库'),
                  ),
                  TextButton(
                    onPressed: _seeding ? null : _loadStarter,
                    child: const Text('加载体验题库'),
                  ),
                ],
              );
            }

            final id = item.deck.id;
            final enabled = item.activeTotalCount > 0;
            final examDate = item.deck.examDate;
            final theme = Theme.of(context);
            final brush = BrushColors.of(context);
            return BrushWidth(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: OutlinedButton(
                          onPressed: () => _chooseDeck(items, id),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            backgroundColor: Theme.of(context)
                                .colorScheme
                                .surface,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.collections_bookmark_outlined,
                                size: 17,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  item.deck.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () => editDeckExamDate(
                          context,
                          ref.read(deckRepositoryProvider),
                          item.deck,
                        ),
                        icon: const Icon(Icons.event_outlined, size: 16),
                        label: Text(
                          examDate == null
                              ? '设考试日'
                              : deckExamCountdown(examDate),
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 11),
                          shape: const StadiumBorder(),
                          backgroundColor: examDate == null
                              ? null
                              : brush.countdownBg,
                          foregroundColor: examDate == null
                              ? theme.colorScheme.onSurfaceVariant
                              : brush.countdownInk,
                          side: BorderSide(
                            color: examDate == null
                                ? theme.colorScheme.outlineVariant
                                : Colors.transparent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _ProgressCard(
                    stats: item,
                    today: today,
                    onStart: !enabled
                        ? null
                        : () => context.push(
                            BrushMode.sequential.location(
                              deckId: id,
                              startIndex: item.deck.lastPosition,
                            ),
                          ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _ModeTile(
                          icon: Icons.format_list_numbered_rounded,
                          label: '顺序刷题',
                          onTap: !enabled
                              ? null
                              : () => context.push(
                                  BrushMode.sequential.location(
                                    deckId: id,
                                    startIndex: 0,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ModeTile(
                          icon: Icons.shuffle_rounded,
                          label: '随机刷题',
                          onTap: !enabled
                              ? null
                              : () => context.push(
                                  BrushMode.random.location(deckId: id),
                                ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ModeTile(
                          icon: Icons.timer_outlined,
                          label: '模拟考试',
                          onTap: item.totalCount == 0
                              ? null
                              : () => _openExam(item),
                        ),
                      ),
                    ],
                  ),
                  if (item.hasMultipleActiveTypes) ...[
                    const SizedBox(height: 16),
                    BrushCard(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '按题型刷',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final filter in deckTypeFilters(
                                item.activeTypeCounts,
                              ))
                                ActionChip(
                                  label: Text(
                                    '${filter.label} ${filter.count}',
                                  ),
                                  onPressed: () => context.push(
                                    BrushMode.sequential.location(
                                      deckId: id,
                                      questionType: filter.code,
                                      startIndex:
                                          prefs?.typePositionFor(
                                            id,
                                            filter.code,
                                          ) ??
                                          0,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: _ReviewTile(
                          icon: Icons.history_edu_rounded,
                          label: '错题本',
                          count: item.wrongBookCount,
                          color: BrushColors.of(context).wrong,
                          onTap: () =>
                              context.push(deckLocation('/wrong-book', id)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _ReviewTile(
                          icon: Icons.star_border_rounded,
                          label: '我的收藏',
                          count: item.favoriteCount,
                          color: BrushColors.of(context).favorite,
                          onTap: () =>
                              context.push(deckLocation('/favorites', id)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.stats,
    required this.today,
    required this.onStart,
  });
  final DeckWithStats stats;
  final int today;
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brush = BrushColors.of(context);
    final answered = stats.activeAnsweredCount;
    final total = stats.activeTotalCount;
    final allMastered = total == 0 && stats.totalCount > 0;
    final ratio = allMastered
        ? 1.0
        : total == 0
        ? 0.0
        : answered / total;
    final accuracy = stats.answeredCount == 0
        ? '--'
        : '${(100 * stats.correctCount / stats.answeredCount).round()}%';
    final continuing = stats.deck.lastPosition > 0 || answered > 0;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: brush.heroGradient,
        border: Border.all(color: brush.heroBorder),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox.square(
                  dimension: 78,
                  child: Stack(
                    alignment: Alignment.center,
                    fit: StackFit.expand,
                    children: [
                      CircularProgressIndicator(
                        value: ratio,
                        color: brush.heroAction,
                        backgroundColor: brush.heroAction.withValues(
                          alpha: 0.2,
                        ),
                        strokeCap: StrokeCap.round,
                        strokeWidth: 6,
                      ),
                      Center(
                        child: Text(
                          '${(ratio * 100).round()}%',
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: brush.heroInk,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: DefaultTextStyle.merge(
                    style: TextStyle(color: brush.heroMuted),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          allMastered
                              ? '全部 ${stats.totalCount} 题已标熟！'
                              : stats.deck.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: brush.heroInk,
                          ),
                        ),
                        const SizedBox(height: 5),
                        if (!allMastered) ...[
                          Text(
                            '待刷 $total 题',
                            style: TextStyle(
                              color: brush.heroInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text('已刷 $answered / $total 题'),
                          if (stats.masteredCount > 0)
                            Text('已标熟 ${stats.masteredCount} 题'),
                        ],
                        Text('正确率 $accuracy · 今日已刷 $today 题'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (!allMastered) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: onStart,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 50),
                  backgroundColor: brush.heroAction,
                  foregroundColor: brush.onHeroAction,
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 21),
                label: Text(continuing ? '继续刷题' : '开始刷题'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({required this.icon, required this.label, this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
          child: Column(
            children: [
              Icon(icon, color: theme.colorScheme.primary, size: 23),
              const SizedBox(height: 6),
              Text(
                label,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelLarge,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile({
    required this.icon,
    required this.label,
    required this.count,
    required this.color,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final int count;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(icon, color: color, size: 21),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: theme.textTheme.labelLarge),
                    Text(
                      '$count 题',
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 19,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExamOptions extends StatefulWidget {
  const _ExamOptions({required this.deck});
  final DeckWithStats deck;

  @override
  State<_ExamOptions> createState() => _ExamOptionsState();
}

class _ExamOptionsState extends State<_ExamOptions> {
  String? _questionType;
  late int _total = widget.deck.totalCount;
  late int _count = math.min(_total, 20);
  int _minutes = 0;

  void _selectType(String? type, int total) {
    if (type == _questionType) return;
    setState(() {
      _questionType = type;
      _total = total;
      _count = math.min(total, 20);
    });
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('模拟考试', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          if (widget.deck.hasMultipleQuestionTypes) ...[
            const Text('题型'),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('全部题型'),
                  selected: _questionType == null,
                  onSelected: (_) => _selectType(null, widget.deck.totalCount),
                ),
                for (final filter in deckTypeFilters(widget.deck.typeCounts))
                  ChoiceChip(
                    label: Text(filter.label),
                    selected: _questionType == filter.code,
                    onSelected: (_) => _selectType(filter.code, filter.count),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          const Text('题量'),
          Wrap(
            spacing: 8,
            children: [
              for (final size in [
                20,
                50,
                _total,
              ].where((size) => size <= _total).toSet())
                ChoiceChip(
                  label: Text(size == _total ? '全部 $size 题' : '$size 题'),
                  selected: _count == size,
                  onSelected: (_) => setState(() => _count = size),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Text('计时'),
          Wrap(
            spacing: 8,
            children: [
              for (final minutes in [0, 30, 60])
                ChoiceChip(
                  label: Text(minutes == 0 ? '不限时' : '$minutes 分钟'),
                  selected: _minutes == minutes,
                  onSelected: (_) => setState(() => _minutes = minutes),
                ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => context.pop((_count, _minutes, _questionType)),
            child: const Text('开始考试'),
          ),
        ],
      ),
    ),
  );
}
