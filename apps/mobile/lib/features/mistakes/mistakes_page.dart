import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/layout.dart';
import '../../core/database/app_database.dart';
import '../../core/database/knowledge_repository.dart';
import '../../core/database/mistake_repository.dart';
import '../../core/models/study_labels.dart';
import '../../core/pdf/exam_paper_builder.dart';
import '../../core/widgets/safe_math_markdown.dart';
import '../../core/widgets/study_badges.dart';
import 'category_picker.dart';

enum _LibraryAction { categories, export, bank, mergeTags }

enum _MistakeAction { move, edit, delete }

final _mistakeSearchProvider = StreamProvider.autoDispose
    .family<List<Mistake>, String>(
      (ref, keywords) => ref
          .watch(mistakeRepositoryProvider)
          .watch(MistakeFilter(keywords: keywords)),
    );

class MistakesPage extends ConsumerStatefulWidget {
  const MistakesPage({super.key});

  @override
  ConsumerState<MistakesPage> createState() => _MistakesPageState();
}

class _MistakesPageState extends ConsumerState<MistakesPage> {
  final _searchController = TextEditingController();
  String _keywords = '';
  String? _categoryId;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _showExportDialog(List<Mistake> rows, String? category) async {
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('当前筛选下没有可导出的错题。')));
      return;
    }
    var title = category == null ? '错题专项复习卷' : '$category 错题专项卷';
    var includeAnswers = true;
    var includeNotes = true;
    var layout = ExamPaperLayout.formatted;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('导出可打印错题试卷（PDF / 打印页）'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('将导出当前筛选出的 ${rows.length} 道错题。'),
                const SizedBox(height: 12),
                TextFormField(
                  initialValue: title,
                  onChanged: (value) => title = value,
                  decoration: const InputDecoration(labelText: '试卷标题'),
                ),
                const SizedBox(height: 12),
                SegmentedButton<ExamPaperLayout>(
                  segments: const [
                    ButtonSegment(
                      value: ExamPaperLayout.formatted,
                      label: Text('排版公式卷'),
                    ),
                    ButtonSegment(
                      value: ExamPaperLayout.originalImages,
                      label: Text('原图拼接卷'),
                    ),
                  ],
                  selected: {layout},
                  onSelectionChanged: (s) => setLocal(() => layout = s.single),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('附带独立答案与解析页'),
                  value: includeAnswers,
                  onChanged: (v) => setLocal(() => includeAnswers = v),
                ),
                if (includeAnswers)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('答案页附带我的错因笔记'),
                    value: includeNotes,
                    onChanged: (v) => setLocal(() => includeNotes = v),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.of(ctx).pop(true),
              icon: const Icon(Icons.print_outlined, size: 18),
              label: const Text('生成试卷'),
            ),
          ],
        ),
      ),
    );
    final paperTitle = title.trim().isEmpty ? '错题专项复习卷' : title.trim();
    if (ok != true || !mounted) return;

    final mediaPaths = <String>[
      for (final m in rows) ...[
        if (m.originalImagePath != null) m.originalImagePath!,
        if (m.figureImagePath != null) m.figureImagePath!,
      ],
    ];
    final mediaBytes = await ref
        .read(mediaStoreProvider)
        .readAllReferenced(mediaPaths);
    final html = ref
        .read(examPaperBuilderProvider)
        .buildHtml(
          mistakes: rows,
          mediaBytes: mediaBytes,
          options: ExamPaperOptions(
            title: paperTitle,
            subtitle: category ?? '错题复习',
            includeAnswers: includeAnswers,
            includeNotes: includeNotes,
            layout: layout,
          ),
        );
    final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    final exported = await ref
        .read(fileExportServiceProvider)
        .exportPrintableHtml(
          fileName: 'mistake_paper_$stamp.html',
          htmlContent: html,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(exported.locationLabel)));
  }

  Future<void> _showMergeTagsDialog() async {
    final knowledge = ref.read(knowledgeRepositoryProvider);
    final tags = await knowledge.listTags();
    final courseTitles = {
      for (final course in await knowledge.coverage())
        course.material.id: course.material.title,
    };
    String tagLabel(KnowledgeTag tag) {
      final title = courseTitles[tag.materialId];
      return title == null ? tag.name : '${tag.name} · $title';
    }

    if (!mounted) return;
    final bySubject = <String, List<KnowledgeTag>>{};
    for (final tag in tags) {
      bySubject.putIfAbsent(tag.subject, () => []).add(tag);
    }
    final mergeableSubjects = bySubject.entries
        .where((e) => e.value.length >= 2)
        .map((e) => e.key)
        .toList();
    if (mergeableSubjects.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('同一分类下至少需要 2 个知识点标签才能合并。')));
      return;
    }

    var selectedSubject = mergeableSubjects.first;
    var sourceId = bySubject[selectedSubject]!.first.id;
    var targetId = bySubject[selectedSubject]![1].id;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final subjectTags = bySubject[selectedSubject]!;
          return AlertDialog(
            title: const Text('合并重复知识点标签'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('把“旧标签”关联的所有错题和练习题迁移到“保留标签”下，避免知识点统计碎片化。'),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('merge_subject:$selectedSubject'),
                  initialValue: selectedSubject,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '选择分类'),
                  items: [
                    for (final s in mergeableSubjects)
                      DropdownMenuItem(
                        value: s,
                        child: Text(s, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setLocal(() {
                      selectedSubject = v;
                      sourceId = bySubject[v]!.first.id;
                      targetId = bySubject[v]![1].id;
                    });
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  key: ValueKey('merge_source:$selectedSubject:$sourceId'),
                  initialValue: sourceId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '将被合并（移除）的标签'),
                  items: [
                    for (final t in subjectTags)
                      DropdownMenuItem(
                        value: t.id,
                        child: Text(
                          tagLabel(t),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => sourceId = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  key: ValueKey('merge_target:$selectedSubject:$targetId'),
                  initialValue: targetId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '合并到（保留）的标签'),
                  items: [
                    for (final t in subjectTags)
                      DropdownMenuItem(
                        value: t.id,
                        child: Text(
                          tagLabel(t),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => targetId = v);
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: sourceId == targetId
                    ? null
                    : () => Navigator.of(ctx).pop(true),
                child: const Text('确认合并'),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref
        .read(knowledgeRepositoryProvider)
        .mergeTags(sourceId: sourceId, targetId: targetId);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已完成知识点合并，相关错题与学情已同步更新。')));
  }

  Future<void> _deleteMistake(Mistake mistake) async {
    final confirmed = await showStudyConfirmDialog(
      context,
      title: '删除这道错题？',
      message: '这道错题将从错题本和复习计划中移除。',
      confirmLabel: '删除',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await ref.read(mistakeRepositoryProvider).delete(mistake.id);
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(mistakesLibraryTabProvider);
    final categories = ref.watch(userCategoriesProvider).value ?? const [];
    final selectedCategory = categories
        .where((c) => c.id == _categoryId)
        .firstOrNull;
    final categoryName = selectedCategory?.name;
    final onMistakes = view == MistakesLibraryTab.mistakes;
    final mistakes = onMistakes && _keywords.isNotEmpty
        ? ref.watch(_mistakeSearchProvider(_keywords))
        : ref.watch(savedMistakesProvider);
    final visible = (mistakes.value ?? const <Mistake>[])
        .where(
          (row) =>
              !onMistakes ||
              categoryName == null ||
              row.subject == categoryName,
        )
        .toList();
    final courses = onMistakes ? null : ref.watch(courseCoverageProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('错题本'),
        automaticallyImplyLeading: false,
        actions: [
          PopupMenuButton<_LibraryAction>(
            tooltip: '更多',
            onSelected: (action) async {
              switch (action) {
                case _LibraryAction.categories:
                  await context.push('/categories');
                case _LibraryAction.export:
                  await _showExportDialog(
                    visible,
                    onMistakes ? categoryName : null,
                  );
                case _LibraryAction.bank:
                  await context.push('/bank');
                case _LibraryAction.mergeTags:
                  await _showMergeTagsDialog();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: _LibraryAction.categories,
                child: Text('管理分类'),
              ),
              PopupMenuItem(value: _LibraryAction.export, child: Text('导出试卷')),
              PopupMenuItem(value: _LibraryAction.bank, child: Text('题库管理')),
              PopupMenuItem(
                value: _LibraryAction.mergeTags,
                child: Text('合并重复标签'),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () =>
            context.push(onMistakes ? '/capture' : '/knowledge/import'),
        icon: Icon(onMistakes ? Icons.add : Icons.upload_file_outlined),
        label: Text(onMistakes ? '录错题' : '导入期末重点'),
      ),
      body: StudyList(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SegmentedButton<MistakesLibraryTab>(
              segments: const [
                ButtonSegment(
                  value: MistakesLibraryTab.mistakes,
                  label: Text('错题列表'),
                ),
                ButtonSegment(
                  value: MistakesLibraryTab.courses,
                  label: Text('课程知识清单'),
                ),
              ],
              selected: {view},
              onSelectionChanged: (selection) => ref
                  .read(mistakesLibraryTabProvider.notifier)
                  .select(selection.single),
            ),
          ),
          const SizedBox(height: 16),
          if (onMistakes) ...[
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: '搜索错题、解析或笔记…',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _keywords.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清除搜索',
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _keywords = '');
                        },
                        icon: const Icon(Icons.clear),
                      ),
              ),
              onChanged: (value) => setState(() => _keywords = value.trim()),
            ),
            const SizedBox(height: 8),
            ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                dragDevices: {
                  ...ScrollConfiguration.of(context).dragDevices,
                  PointerDeviceKind.mouse,
                },
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('全部'),
                      selected: selectedCategory == null,
                      onSelected: (_) => setState(() => _categoryId = null),
                    ),
                    for (final category in categories)
                      ChoiceChip(
                        label: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 160),
                          child: Text(
                            category.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        labelStyle: Theme.of(context).textTheme.labelLarge,
                        selected: selectedCategory?.id == category.id,
                        onSelected: (_) =>
                            setState(() => _categoryId = category.id),
                      ),
                    TextButton(
                      onPressed: () => context.push('/categories'),
                      child: const Text('调整分类'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            ...mistakes.when(
              loading: () => const [Center(child: CircularProgressIndicator())],
              error: (_, _) => const [
                EmptyStudyState(icon: Icons.info_outline, label: '无法读取错题。'),
              ],
              data: (_) => visible.isEmpty
                  ? const [
                      EmptyStudyState(
                        icon: Icons.book_outlined,
                        label: '这里还没有匹配的错题。',
                      ),
                    ]
                  : [
                      for (final row in visible)
                        _MistakeCard(
                          key: ValueKey(row.id),
                          row: row,
                          onAction: (action) async {
                            switch (action) {
                              case _MistakeAction.move:
                                await showMoveMistakeDialog(context, ref, row);
                              case _MistakeAction.edit:
                                await context.push('/mistakes/${row.id}/edit');
                              case _MistakeAction.delete:
                                await _deleteMistake(row);
                            }
                          },
                        ),
                    ],
            ),
          ] else
            ...courses!.when(
              loading: () => const [Center(child: CircularProgressIndicator())],
              error: (_, _) => const [
                EmptyStudyState(icon: Icons.info_outline, label: '无法读取课程知识清单。'),
              ],
              data: (rows) => rows.isEmpty
                  ? const [
                      EmptyStudyState(
                        icon: Icons.list_alt,
                        label: '导入复习大纲，生成背诵卡与期末自测。',
                      ),
                    ]
                  : [for (final row in rows) _CourseCard(coverage: row)],
            ),
          const SizedBox(height: 72),
        ],
      ),
    );
  }
}

class _MistakeCard extends StatelessWidget {
  const _MistakeCard({required this.row, required this.onAction, super.key});

  final Mistake row;
  final ValueChanged<_MistakeAction> onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final metadata = theme.textTheme.bodySmall?.copyWith(color: muted);
    final hasPhoto =
        (row.originalImagePath?.isNotEmpty ?? false) ||
        (row.figureImagePath?.isNotEmpty ?? false);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/mistakes/${row.id}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 12, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      row.subject,
                      style: metadata,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text('  ·  ', style: metadata),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: StudyLabels.masteryColor(
                        context,
                        row.masteryScore,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    StudyLabels.masteryLabel(row.masteryScore),
                    style: metadata,
                  ),
                  if (hasPhoto) ...[
                    const SizedBox(width: 10),
                    Tooltip(
                      message: '含图片',
                      child: Icon(Icons.image_outlined, size: 15, color: muted),
                    ),
                  ],
                  const Spacer(),
                  PopupMenuButton<_MistakeAction>(
                    tooltip: '错题操作',
                    icon: Icon(Icons.more_horiz, color: muted),
                    onSelected: onAction,
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: _MistakeAction.move,
                        child: Text('移动分类'),
                      ),
                      PopupMenuItem(
                        value: _MistakeAction.edit,
                        child: Text('编辑'),
                      ),
                      PopupMenuItem(
                        value: _MistakeAction.delete,
                        child: Text('删除'),
                      ),
                    ],
                  ),
                ],
              ),
              SafeMathMarkdown(row.stem),
              if (row.errorNote.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  row.errorNote,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: metadata,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CourseCard extends StatelessWidget {
  const _CourseCard({required this.coverage});
  final CourseCoverage coverage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final material = coverage.material;
    final date = material.examDate?.toLocal();
    final now = DateTime.now();
    final daysLeft = date == null
        ? null
        : DateTime.utc(
            date.year,
            date.month,
            date.day,
          ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
    final countdown = switch (daysLeft) {
      null => null,
      0 => '今天考试',
      < 0 => '已过考试日',
      final days => '距考试 $days 天',
    };

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/knowledge/course/${material.id}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(material.title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(
                [
                  material.subject,
                  '已掌握 ${coverage.mastered}/${coverage.total} 个重点',
                  ?countdown,
                ].join(' · '),
                style: muted,
              ),
              const SizedBox(height: 12),
              LinearProgressIndicator(value: coverage.fraction, minHeight: 5),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => context.push(
                      '/practice/flashcards?materialId=${material.id}',
                    ),
                    child: const Text('背诵卡'),
                  ),
                  TextButton(
                    onPressed: () => context.push(
                      '/practice/quiz?materialId=${material.id}',
                    ),
                    child: const Text('期末自测'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
