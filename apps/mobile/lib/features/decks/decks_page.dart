import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../core/database/deck_repository.dart';
import '../../core/widgets/safe_math_markdown.dart';
import '../brush/brush_models.dart';
import '../brush/brush_ui.dart';
import 'deck_actions.dart';

enum _DeckAction {
  setCurrent('设为当前题库'),
  rename('重命名'),
  examDate('设置考试日期'),
  reset('重置进度'),
  export('导出可打印试卷'),
  delete('删除题库');

  const _DeckAction(this.label);
  final String label;
}

class DecksPage extends ConsumerStatefulWidget {
  const DecksPage({super.key});

  @override
  ConsumerState<DecksPage> createState() => _DecksPageState();
}

class _DecksPageState extends ConsumerState<DecksPage> {
  String? _category;
  final _searchController = TextEditingController();
  String _query = '';
  Timer? _searchDebounce;
  AsyncValue<List<DeckQuestionSearchHit>> _matches = const AsyncLoading();

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _changeQuery(String value) {
    final query = value.trim();
    _searchDebounce?.cancel();
    _searchDebounce = null;
    setState(() {
      _query = query;
      _matches = const AsyncLoading();
    });
    if (query.isEmpty) return;

    late final Timer timer;
    timer = Timer(const Duration(milliseconds: 180), () async {
      final repository = ref.read(deckRepositoryProvider);
      final matches = await AsyncValue.guard(
        () => repository.searchAllQuestions(query),
      );
      if (mounted && _searchDebounce == timer) {
        setState(() => _matches = matches);
      }
    });
    _searchDebounce = timer;
  }

  Future<void> _act(_DeckAction action, DeckWithStats item) async {
    final deck = item.deck;
    final repo = ref.read(deckRepositoryProvider);
    try {
      switch (action) {
        case _DeckAction.setCurrent:
          await ref
              .read(studyPrefsProvider.notifier)
              .updatePrefs((prefs) => prefs.copyWith(activeDeckId: deck.id));
        case _DeckAction.rename:
          final title = await showDialog<String>(
            context: context,
            builder: (_) => _RenameDeckDialog(title: deck.title),
          );
          if (title != null) await repo.renameDeck(deck.id, title);
        case _DeckAction.examDate:
          await editDeckExamDate(context, repo, deck);
        case _DeckAction.reset:
          if (await confirmDeckAction(
            context,
            title: '重置进度？',
            message: '清空「${deck.title}」的作答统计和练习位置。',
            label: '重置',
          )) {
            await repo.resetDeckProgress(deck.id);
          }
        case _DeckAction.export:
          await exportDeckQuestions(
            context,
            ref,
            title: deck.title,
            loadQuestions: () => repo.listDeckQuestions(deck.id),
          );
        case _DeckAction.delete:
          if (await confirmDeckAction(
            context,
            title: '删除题库？',
            message: '将删除「${deck.title}」及其题目和刷题记录。',
            label: '删除',
          )) {
            await repo.deleteDeck(deck.id);
          }
      }
    } catch (_) {
      if (mounted) brushMessage(context, '${action.label}失败，请重试。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final decks = ref.watch(decksWithStatsProvider);
    final preferredId = ref.watch(studyPrefsProvider).value?.activeDeckId;
    return Scaffold(
      appBar: AppBar(
        title: const Text('题库'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: FilledButton.icon(
              onPressed: () => context.push('/import'),
              icon: const Icon(Icons.add_rounded, size: 19),
              label: const Text('导入题库'),
            ),
          ),
        ],
      ),
      body: BrushWidth(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
              child: TextField(
                controller: _searchController,
                onChanged: _changeQuery,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: '搜索全部题库（题干 / 答案 / 解析）',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清除搜索',
                          onPressed: () {
                            _searchController.clear();
                            _changeQuery('');
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
            ),
            Expanded(
              child: _query.isNotEmpty
                  ? _searchResults()
                  : decks.when(
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (_, _) => BrushEmpty(
                        icon: Icons.error_outline,
                        title: '暂时无法读取题库',
                        actions: [
                          TextButton(
                            onPressed: () =>
                                ref.invalidate(decksWithStatsProvider),
                            child: const Text('重试'),
                          ),
                        ],
                      ),
                      data: (items) => _deckList(items, preferredId),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _deckList(List<DeckWithStats> items, String? preferredId) {
    if (items.isEmpty) {
      return const BrushEmpty(
        icon: Icons.collections_bookmark_outlined,
        title: '还没有题库',
        message: '可以导入文件、粘贴文本或拍照识题。',
      );
    }
    final activeId = activeDeck(items, preferredId)?.deck.id;
    final categories = items.map((item) => item.deck.category).toSet().toList()
      ..sort();
    final selected = categories.length > 1 && categories.contains(_category)
        ? _category
        : null;
    final filtered = selected == null
        ? items
        : items.where((item) => item.deck.category == selected).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (categories.length > 1)
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final category in <String?>[null, ...categories])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(category ?? '全部分组'),
                      selected: category == selected,
                      onSelected: (_) => setState(() => _category = category),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 26),
            itemCount: filtered.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, index) {
              final item = filtered[index];
              return _DeckTile(
                key: ValueKey(item.deck.id),
                item: item,
                current: item.deck.id == activeId,
                onAction: (action) => _act(action, item),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _searchResults() => _matches.when(
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (_, _) => BrushEmpty(
      icon: Icons.error_outline,
      title: '暂时无法搜索题库',
      actions: [
        TextButton(
          onPressed: () => _changeQuery(_query),
          child: const Text('重试'),
        ),
      ],
    ),
    data: (hits) {
      if (hits.isEmpty) {
        return const BrushEmpty(icon: Icons.search_rounded, title: '未找到匹配的题目');
      }
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 26),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: hits.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, index) {
          final hit = hits[index];
          return _QuestionSearchTile(
            hit: hit,
            onOpen: () async {
              FocusManager.instance.primaryFocus?.unfocus();
              await context.push('/decks/${Uri.encodeComponent(hit.deckId)}');
              if (mounted && _query.isNotEmpty) _changeQuery(_query);
            },
          );
        },
      );
    },
  );
}

class _QuestionSearchTile extends StatelessWidget {
  const _QuestionSearchTile({required this.hit, required this.onOpen});

  final DeckQuestionSearchHit hit;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final brush = BrushColors.of(context);
    final question = hit.question;
    final analysis = question.analysis.trim();
    final preview = analysis.runes.take(121).toList();
    final snippet = preview.length > 120
        ? '${String.fromCharCodes(preview.take(120))}…'
        : analysis;
    return Card(
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Flexible(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        child: Text(
                          hit.deckTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    brushTypeLabel(question.questionType),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SafeMathMarkdown(question.stem),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: brush.correctBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
                  child: SafeMathMarkdown(
                    '**正确答案：** ${displayBrushAnswer(question.questionType, question.answer)}',
                  ),
                ),
              ),
              if (snippet.isNotEmpty) ...[
                const SizedBox(height: 7),
                DefaultTextStyle.merge(
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                  child: SafeMathMarkdown(snippet),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DeckTile extends StatelessWidget {
  const _DeckTile({
    required this.item,
    required this.current,
    required this.onAction,
    super.key,
  });

  final DeckWithStats item;
  final bool current;
  final ValueChanged<_DeckAction> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: InkWell(
        onTap: () =>
            context.push('/decks/${Uri.encodeComponent(item.deck.id)}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 13, 6, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.deck.title,
                      style: theme.textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (current)
                      Text(
                        '当前',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.primary,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      '共 ${item.totalCount} 题 · 已刷 ${item.answeredCount} 题 · 错题 ${item.wrongBookCount}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 9),
                    LinearProgressIndicator(
                      value: item.totalCount == 0
                          ? 0
                          : item.answeredCount / item.totalCount,
                      minHeight: 3,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                onPressed: item.activeTotalCount == 0
                    ? null
                    : () => context.push(
                        BrushMode.sequential.location(
                          deckId: item.deck.id,
                          startIndex: item.deck.lastPosition,
                        ),
                      ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                ),
                child: const Text('刷题'),
              ),
              PopupMenuButton<_DeckAction>(
                tooltip: '题库操作',
                icon: const Icon(Icons.more_horiz_rounded),
                onSelected: onAction,
                itemBuilder: (_) => [
                  for (final action in _DeckAction.values)
                    PopupMenuItem(value: action, child: Text(action.label)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RenameDeckDialog extends StatefulWidget {
  const _RenameDeckDialog({required this.title});
  final String title;

  @override
  State<_RenameDeckDialog> createState() => _RenameDeckDialogState();
}

class _RenameDeckDialogState extends State<_RenameDeckDialog> {
  late final _title = TextEditingController(text: widget.title);
  bool get _valid => _title.text.trim().isNotEmpty;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _save() {
    if (_valid) context.pop(_title.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('重命名'),
    content: TextField(
      controller: _title,
      autofocus: true,
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _save(),
      decoration: const InputDecoration(labelText: '题库名称'),
    ),
    actions: [
      TextButton(onPressed: () => context.pop(), child: const Text('取消')),
      FilledButton(onPressed: _valid ? _save : null, child: const Text('保存')),
    ],
  );
}
