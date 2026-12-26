import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../core/database/app_database.dart';
import '../brush/brush_diagnosis.dart';
import '../brush/brush_models.dart';
import '../brush/brush_ui.dart';
import 'deck_actions.dart';

final _reviewQuestionsProvider = StreamProvider.autoDispose
    .family<List<DeckQuestion>, ({bool wrongBook, String? deckId})>((
      ref,
      query,
    ) {
      final repository = ref.watch(deckRepositoryProvider);
      return query.wrongBook
          ? repository.watchWrongBook()
          : repository.watchFavorites(deckId: query.deckId);
    });

class DeckReviewPage extends ConsumerStatefulWidget {
  const DeckReviewPage({
    required this.deckId,
    required this.wrongBook,
    super.key,
  });
  final String? deckId;
  final bool wrongBook;

  @override
  ConsumerState<DeckReviewPage> createState() => _DeckReviewPageState();
}

class _DeckReviewPageState extends ConsumerState<DeckReviewPage> {
  late String? _filter = widget.deckId;
  final _changing = <String>{};

  Future<void> _remove(DeckQuestion item) async {
    setState(() => _changing.add(item.id));
    final repo = ref.read(deckRepositoryProvider);
    try {
      if (widget.wrongBook) {
        await repo.removeFromWrongBook(item.id);
      } else {
        await repo.toggleFavorite(item.id);
      }
    } catch (_) {
      if (mounted) brushMessage(context, '更新失败，请重试。');
    } finally {
      if (mounted) setState(() => _changing.remove(item.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final wrong = widget.wrongBook;
    final collection = ref.watch(
      _reviewQuestionsProvider((wrongBook: wrong, deckId: widget.deckId)),
    );
    final deckNames = {
      for (final item in ref.watch(decksWithStatsProvider).value ?? [])
        item.deck.id: item.deck.title,
    };
    final items = collection.value ?? const <DeckQuestion>[];
    final deckIds = items.map((item) => item.deckId).toSet();
    final filtered = wrong && _filter != null
        ? items.where((item) => item.deckId == _filter).toList()
        : items;
    return Scaffold(
      appBar: AppBar(
        title: Text(wrong ? '错题本' : '我的收藏'),
        actions: [
          if (wrong)
            TextButton.icon(
              icon: const Icon(Icons.print_outlined, size: 19),
              label: const Text('打印/导出'),
              onPressed: filtered.isEmpty
                  ? null
                  : () => exportDeckQuestions(
                      context,
                      ref,
                      title: _filter == null
                          ? '错题练习卷'
                          : '${deckNames[_filter] ?? '题库'} · 错题练习卷',
                      loadQuestions: () async => filtered,
                    ),
            ),
        ],
      ),
      body: collection.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) =>
            const BrushEmpty(icon: Icons.error_outline, title: '暂时无法读取题目'),
        data: (_) => BrushWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (wrong && deckIds.length > 1) ...[
                      DropdownButtonFormField<String>(
                        key: ValueKey(_filter),
                        initialValue: _filter ?? '',
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: '题库'),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('全部题库'),
                          ),
                          for (final id in {...deckIds, ?_filter})
                            DropdownMenuItem(
                              value: id,
                              child: Text(
                                deckNames[id] ?? '当前题库',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) => setState(
                          () => _filter = value == '' ? null : value,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton.icon(
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: Text(
                        wrong
                            ? '重刷错题 (${filtered.length} 题)'
                            : '刷收藏题 (${filtered.length} 题)',
                      ),
                      onPressed: filtered.isEmpty
                          ? null
                          : () => context.push(
                              (wrong
                                      ? BrushMode.wrongBook
                                      : BrushMode.favorites)
                                  .location(
                                    deckId: wrong ? _filter : widget.deckId,
                                  ),
                            ),
                    ),
                    if (wrong && filtered.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      BrushDiagnosisButton(
                        wrongQuestions: filtered,
                        contextTitle: deckNames[_filter] ?? '错题本',
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? BrushEmpty(
                        icon: wrong
                            ? Icons.history_edu_outlined
                            : Icons.star_border_rounded,
                        title: wrong ? '没有待复习的错题' : '还没有收藏的题目',
                        message: wrong
                            ? '刷题时答错的题目会自动收在这里。'
                            : '刷题时点击星标，就能在这里找到它。',
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, index) {
                          final item = filtered[index];
                          final brush = BrushColors.of(context);
                          return Card(
                            child: ListTile(
                              title: Text(
                                item.stem,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: wrong
                                  ? Text(
                                      '错 ${item.wrongCount} 次',
                                      style: TextStyle(color: brush.wrong),
                                    )
                                  : null,
                              trailing: wrong
                                  ? TextButton(
                                      onPressed: _changing.contains(item.id)
                                          ? null
                                          : () => _remove(item),
                                      child: const Text('已掌握'),
                                    )
                                  : IconButton(
                                      tooltip: '取消收藏',
                                      color: brush.favorite,
                                      icon: const Icon(Icons.star_rounded),
                                      onPressed: _changing.contains(item.id)
                                          ? null
                                          : () => _remove(item),
                                    ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
