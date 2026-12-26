import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/layout.dart';
import '../../core/database/app_database.dart';
import '../../core/models/study_labels.dart';
import '../../core/widgets/safe_math_markdown.dart';
import '../../core/widgets/study_badges.dart';
import 'category_picker.dart';

class MistakeDetailPage extends ConsumerStatefulWidget {
  const MistakeDetailPage({required this.mistakeId, super.key});
  final String mistakeId;

  @override
  ConsumerState<MistakeDetailPage> createState() => _MistakeDetailPageState();
}

class _MistakeDetailPageState extends ConsumerState<MistakeDetailPage> {
  bool _showAnswer = false;

  Future<void> _deleteMistake(Mistake mistake) async {
    final confirmed = await showStudyConfirmDialog(
      context,
      title: '删除这道错题？',
      message: '删除后将从错题本与复习计划中移除（已导出的备份不受影响）。',
      confirmLabel: '确认删除',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await ref.read(mistakeRepositoryProvider).delete(mistake.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已删除错题')));
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final media = ref.watch(mediaStoreProvider);
    final mistakesAsync = ref.watch(savedMistakesProvider);

    final mistake = mistakesAsync.asData?.value
        .where((m) => m.id == widget.mistakeId)
        .firstOrNull;

    if (mistakesAsync.isLoading && mistake == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (mistake == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('错题详情')),
        body: const StudyList(
          children: [
            EmptyStudyState(icon: Icons.info_outline, label: '未找到这道错题或已被删除。'),
          ],
        ),
      );
    }

    final options = StudyLabels.decodeStringList(mistake.optionsJson);
    final nextReviewText = mistake.nextReviewAt == null
        ? '建议今日复习'
        : DateFormat('MM-dd HH:mm').format(mistake.nextReviewAt!.toLocal());

    return Scaffold(
      appBar: AppBar(
        title: const Text('错题详情'),
        actions: [
          IconButton(
            tooltip: '编辑',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push('/mistakes/${mistake.id}/edit'),
          ),
          IconButton(
            tooltip: '删除',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _deleteMistake(mistake),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: StudyList(
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${mistake.subject} · ${StudyLabels.masteryLabel(mistake.masteryScore)} ${mistake.masteryScore}%',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            showMoveMistakeDialog(context, ref, mistake),
                        child: const Text('移动分类'),
                      ),
                    ],
                  ),
                  if (mistake.chapterNote.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      '章节备注：${mistake.chapterNote}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  SafeMathMarkdown(mistake.stem),
                  if (mistake.figureImagePath case final figPath?) ...[
                    const SizedBox(height: 12),
                    StoredImagePreview(
                      mediaStore: media,
                      relativePath: figPath,
                      label: '题目配图',
                    ),
                  ],
                  if (mistake.originalImagePath case final origPath?) ...[
                    const SizedBox(height: 12),
                    StoredImagePreview(
                      mediaStore: media,
                      relativePath: origPath,
                      label: '原题照片',
                    ),
                  ],
                  if (options.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    for (var i = 0; i < options.length; i++)
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${StudyLabels.optionLetter(i)}. ',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Expanded(child: SafeMathMarkdown(options[i])),
                          ],
                        ),
                      ),
                  ],
                  const SizedBox(height: 12),
                  Builder(
                    builder: (context) {
                      final tags =
                          ref
                              .watch(mistakeTagsProvider(mistake.id))
                              .asData
                              ?.value ??
                          const <KnowledgeTag>[];
                      if (tags.isEmpty) return const SizedBox.shrink();
                      return Text(
                        tags.map((tag) => tag.name).join(' · '),
                        style: muted,
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '参考答案与解析',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () =>
                            setState(() => _showAnswer = !_showAnswer),
                        icon: Icon(
                          _showAnswer
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                        label: Text(_showAnswer ? '收起' : '点击查看'),
                      ),
                    ],
                  ),
                  if (_showAnswer) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer.withValues(
                          alpha: 0.45,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '参考答案',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.secondary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          SafeMathMarkdown(
                            mistake.answer.isEmpty ? '（暂未填写）' : mistake.answer,
                          ),
                          if (mistake.analysis.isNotEmpty) ...[
                            const Divider(height: 20),
                            Text(
                              '详细解析',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: theme.colorScheme.secondary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            SafeMathMarkdown(mistake.analysis),
                          ],
                        ],
                      ),
                    ),
                  ] else
                    Text(
                      '先在心里或草稿纸上重做一遍，再点开核对思路效果更好。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.psychology_alt_outlined, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        '错因复盘与复习节奏',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    [
                      '错因：${StudyLabels.errorReasonLabel(mistake.errorReasonType)}',
                      '已复习 ${mistake.repetitions} 轮',
                      nextReviewText,
                    ].join(' · '),
                    style: muted,
                  ),
                  if (mistake.errorNote.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(mistake.errorNote, style: theme.textTheme.bodyMedium),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () =>
                      context.push('/practice/similar?mistakeId=${mistake.id}'),
                  icon: const Icon(Icons.layers_outlined),
                  label: const Text('练同类变式题'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => context.push('/mistakes/${mistake.id}/edit'),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('补充笔记'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
