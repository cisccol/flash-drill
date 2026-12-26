import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../core/database/deck_repository.dart';
import '../brush/brush_models.dart';
import '../brush/brush_ui.dart';
import 'deck_actions.dart';

enum _DeckAction {
  setCurrent('设为当前题库'),
  rename('重命名'),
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
      body: decks.when(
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
          if (items.isEmpty) {
            return const BrushEmpty(
              icon: Icons.collections_bookmark_outlined,
              title: '还没有题库',
              message: '可以导入文件、粘贴文本或拍照识题。',
            );
          }
          final activeId = activeDeck(items, preferredId)?.deck.id;
          final categories =
              items.map((item) => item.deck.category).toSet().toList()..sort();
          final selected =
              categories.length > 1 && categories.contains(_category)
              ? _category
              : null;
          final filtered = selected == null
              ? items
              : items.where((item) => item.deck.category == selected).toList();
          return BrushWidth(
            child: Column(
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
                              onSelected: (_) =>
                                  setState(() => _category = category),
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
            ),
          );
        },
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
                onPressed: item.totalCount == 0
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
