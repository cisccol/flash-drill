import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../core/database/app_database.dart';
import '../brush/brush_models.dart';
import '../brush/brush_ui.dart';
import 'deck_actions.dart';
import 'question_editor.dart';

final _deckQuestionsProvider = StreamProvider.autoDispose
    .family<List<DeckQuestion>, String>(
      (ref, id) => ref.watch(deckRepositoryProvider).watchDeckQuestions(id),
    );

class DeckDetailPage extends ConsumerStatefulWidget {
  const DeckDetailPage({required this.deckId, super.key});
  final String deckId;

  @override
  ConsumerState<DeckDetailPage> createState() => _DeckDetailPageState();
}

class _DeckDetailPageState extends ConsumerState<DeckDetailPage> {
  String _search = '';
  String? _questionType;

  Future<void> _edit([DeckQuestion? existing]) async {
    final repo = ref.read(deckRepositoryProvider);
    final edit = await editDeckQuestion(
      context,
      question: existing == null ? null : parsedDeckQuestion(existing),
      canDelete: existing != null,
    );
    if (edit == null || !mounted) return;
    try {
      if (existing != null && edit.delete) {
        await repo.deleteQuestion(existing.id);
      } else if (edit.question case final question?) {
        if (existing == null) {
          await repo.appendQuestionsToDeck(widget.deckId, [question]);
        } else {
          await repo.updateQuestion(
            existing.id,
            DeckQuestionsCompanion(
              questionType: Value(question.questionType),
              stem: Value(question.stem),
              optionsJson: Value(jsonEncode(question.options)),
              answer: Value(question.answer),
              analysis: Value(question.analysis),
            ),
          );
        }
      }
    } catch (_) {
      if (mounted) brushMessage(context, '题目更新失败，请重试。');
    }
  }

  Future<void> _unmaster(DeckQuestion question) async {
    try {
      await ref
          .read(deckRepositoryProvider)
          .setQuestionMastered(question.id, false);
    } catch (_) {
      if (mounted) brushMessage(context, '取消标熟失败，请重试。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final deckId = widget.deckId;
    final prefs = ref.watch(studyPrefsProvider).value;
    final decks = ref.watch(decksWithStatsProvider);
    final deck = decks.value
        ?.where((item) => item.deck.id == deckId)
        .firstOrNull;
    final questions = ref.watch(_deckQuestionsProvider(deckId));
    final filters = deck != null && deck.hasMultipleQuestionTypes
        ? deckTypeFilters(deck.typeCounts)
        : [];
    final selectedFilter = filters
        .where((filter) => filter.code == _questionType)
        .firstOrNull;
    final activeTypeCounts = deck?.activeTypeCounts ?? const <String, int>{};
    final activeCount = switch (selectedFilter?.code) {
      null => deck?.activeTotalCount ?? 0,
      'choice' =>
        (activeTypeCounts['single_choice'] ?? 0) +
            (activeTypeCounts['multi_choice'] ?? 0),
      final type => activeTypeCounts[type] ?? 0,
    };
    final examDate = deck?.deck.examDate;
    final brush = BrushColors.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          deck?.deck.title ?? '题库详情',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (deck != null)
            IconButton(
              tooltip: examDate == null
                  ? '设置考试日期'
                  : deckExamCountdown(examDate),
              color: examDate == null ? null : brush.countdownInk,
              icon: const Icon(Icons.event_outlined),
              onPressed: () => editDeckExamDate(
                context,
                ref.read(deckRepositoryProvider),
                deck.deck,
              ),
            ),
          IconButton(
            tooltip: '导入更多题目',
            onPressed: deck == null
                ? null
                : () => context.push(deckLocation('/import', deckId)),
            icon: const Icon(Icons.file_upload_outlined),
          ),
        ],
      ),
      body: deck == null
          ? decks.isLoading
                ? const Center(child: CircularProgressIndicator())
                : BrushEmpty(
                    icon: Icons.inbox_outlined,
                    title: decks.hasError ? '暂时无法读取题库' : '题库不存在或已删除',
                  )
          : BrushWidth(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      onChanged: (value) =>
                          setState(() => _search = value.trim().toLowerCase()),
                      decoration: const InputDecoration(
                        hintText: '搜索题干或答案',
                        prefixIcon: Icon(Icons.search_rounded),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('添加一题'),
                            onPressed: _edit,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            onPressed: activeCount == 0
                                ? null
                                : () => context.push(
                                    BrushMode.sequential.location(
                                      deckId: deckId,
                                      questionType: selectedFilter?.code,
                                      startIndex: selectedFilter == null
                                          ? 0
                                          : prefs?.typePositionFor(
                                                  deckId,
                                                  selectedFilter.code,
                                                ) ??
                                                0,
                                    ),
                                  ),
                            child: Text(
                              selectedFilter == null
                                  ? '开始刷这套题'
                                  : '刷${selectedFilter.label} ($activeCount)',
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (filters.isNotEmpty)
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            ChoiceChip(
                              label: const Text('全部'),
                              selected: selectedFilter == null,
                              onSelected: (_) =>
                                  setState(() => _questionType = null),
                            ),
                            for (final filter in filters) ...[
                              const SizedBox(width: 8),
                              ChoiceChip(
                                label: Text(filter.label),
                                selected: selectedFilter?.code == filter.code,
                                onSelected: (_) =>
                                    setState(() => _questionType = filter.code),
                              ),
                            ],
                          ],
                        ),
                      ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: questions.when(
                        loading: () =>
                            const Center(child: CircularProgressIndicator()),
                        error: (_, _) => const BrushEmpty(
                          icon: Icons.error_outline,
                          title: '暂时无法读取题目',
                        ),
                        data: (items) {
                          final byType = switch (selectedFilter?.code) {
                            null => items.indexed,
                            'choice' => items.indexed.where(
                              (entry) =>
                                  entry.$2.questionType == 'single_choice' ||
                                  entry.$2.questionType == 'multi_choice',
                            ),
                            final type => items.indexed.where(
                              (entry) => entry.$2.questionType == type,
                            ),
                          };
                          final filtered = [
                            for (final (index, item) in byType)
                              if (_search.isEmpty ||
                                  item.stem.toLowerCase().contains(_search) ||
                                  item.answer.toLowerCase().contains(_search) ||
                                  displayBrushAnswer(
                                    item.questionType,
                                    item.answer,
                                  ).contains(_search))
                                (index, item),
                          ];
                          if (filtered.isEmpty) {
                            return BrushEmpty(
                              icon: Icons.search_rounded,
                              title: _search.isEmpty ? '还没有题目' : '未找到匹配的题目',
                            );
                          }
                          return ListView.separated(
                            padding: const EdgeInsets.only(bottom: 22),
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final (index, item) = filtered[i];
                              return Card(
                                child: ListTile(
                                  title: Text(
                                    '${index + 1}. ${item.stem}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Wrap(
                                    spacing: 8,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(brushTypeLabel(item.questionType)),
                                      if (item.isMastered)
                                        DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: brush.correctBg,
                                            border: Border.all(
                                              color: brush.correctBorder,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          child: const Padding(
                                            padding: EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2,
                                            ),
                                            child: Text('已标熟'),
                                          ),
                                        ),
                                    ],
                                  ),
                                  trailing: item.isMastered
                                      ? TextButton(
                                          onPressed: () => _unmaster(item),
                                          child: const Text('取消标熟'),
                                        )
                                      : const Icon(Icons.chevron_right_rounded),
                                  onTap: () => _edit(item),
                                ),
                              );
                            },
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
