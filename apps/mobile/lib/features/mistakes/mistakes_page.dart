import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../app/layout.dart';
import '../../core/database/app_database.dart';
import '../../core/database/knowledge_repository.dart';
import '../../core/database/mistake_repository.dart';
import '../../core/models/study_labels.dart';
import '../../core/pdf/exam_paper_builder.dart';
import '../../core/widgets/safe_math_markdown.dart';
import '../../core/widgets/study_badges.dart';

enum _MasteryBand { all, weak, vague, mastered }

class MistakesPage extends ConsumerStatefulWidget {
  const MistakesPage({super.key});

  @override
  ConsumerState<MistakesPage> createState() => _MistakesPageState();
}

class _MistakesPageState extends ConsumerState<MistakesPage> {
  final _searchController = TextEditingController();
  String _keywords = '';
  String? _stageFilter;
  String? _subjectFilter;
  _MasteryBand _masteryBand = _MasteryBand.all;
  List<Mistake>? _ftsResults;
  bool _searchingFts = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _onKeywordsChanged(String value) async {
    final trimmed = value.trim();
    setState(() {
      _keywords = trimmed;
      if (trimmed.isEmpty) {
        _ftsResults = null;
        _searchingFts = false;
      } else {
        _searchingFts = true;
      }
    });
    if (trimmed.isEmpty) return;
    final found = await ref
        .read(mistakeRepositoryProvider)
        .search(MistakeFilter(keywords: trimmed));
    if (!mounted || _keywords != trimmed) return;
    setState(() {
      _ftsResults = found;
      _searchingFts = false;
    });
  }

  List<Mistake> _applyLocalFilters(List<Mistake> rows) {
    return rows.where((m) {
      if (_stageFilter != null && m.stage != _stageFilter) return false;
      if (_subjectFilter != null && m.subject != _subjectFilter) return false;
      return switch (_masteryBand) {
        _MasteryBand.all => true,
        _MasteryBand.weak => m.masteryScore < 45,
        _MasteryBand.vague => m.masteryScore >= 45 && m.masteryScore < 80,
        _MasteryBand.mastered => m.masteryScore >= 80,
      };
    }).toList();
  }

  Future<void> _showExportDialog(List<Mistake> rows) async {
    if (rows.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前筛选下没有可导出的错题。')));
      return;
    }
    final titleCtrl = TextEditingController(
      text: _subjectFilter == null
          ? '错题专项复习卷'
          : '${StudyLabels.subjectLabel(_subjectFilter!)} 错题专项卷',
    );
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
                TextField(
                  controller: titleCtrl,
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
    final paperTitle = titleCtrl.text.trim().isEmpty
        ? '错题专项复习卷'
        : titleCtrl.text.trim();
    titleCtrl.dispose();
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
            subtitle: _subjectFilter == null
                ? '多学科精选错题'
                : StudyLabels.subjectLabel(_subjectFilter!),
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
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(exported.locationLabel)));
  }

  Future<void> _showMergeTagsDialog() async {
    final tags = await ref.read(knowledgeRepositoryProvider).listTags();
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('同一学科下至少需要 2 个知识点标签才能合并。')),
      );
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
                  decoration: const InputDecoration(labelText: '选择学科 / 课程'),
                  items: [
                    for (final s in mergeableSubjects)
                      DropdownMenuItem(
                        value: s,
                        child: Text(StudyLabels.subjectLabel(s)),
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
                  decoration: const InputDecoration(labelText: '将被合并（移除）的标签'),
                  items: [
                    for (final t in subjectTags)
                      DropdownMenuItem(value: t.id, child: Text(t.name)),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => sourceId = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  key: ValueKey('merge_target:$selectedSubject:$targetId'),
                  initialValue: targetId,
                  decoration: const InputDecoration(labelText: '合并到（保留）的标签'),
                  items: [
                    for (final t in subjectTags)
                      DropdownMenuItem(value: t.id, child: Text(t.name)),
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
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已完成知识点合并，相关错题与学情已同步更新。')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<MasteryColors>()!;
    final view = ref.watch(mistakesLibraryTabProvider);
    ref.listen<AsyncValue<List<Mistake>>>(savedMistakesProvider, (_, next) {
      if (_keywords.isNotEmpty && next.hasValue) {
        _onKeywordsChanged(_keywords);
      }
    });
    final allMistakes = ref.watch(savedMistakesProvider).asData?.value ?? const [];
    final availableSubjects = {for (final m in allMistakes) m.subject}.toList()
      ..sort();
    if (_subjectFilter != null && !availableSubjects.contains(_subjectFilter)) {
      _subjectFilter = null;
    }
    final courses = ref.watch(courseCoverageProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('错题本'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            tooltip: '题库管理',
            icon: const Icon(Icons.inventory_2_outlined),
            onPressed: () => context.push('/bank'),
          ),
          IconButton(
            tooltip: '合并重复标签',
            icon: const Icon(Icons.merge_type_rounded),
            onPressed: _showMergeTagsDialog,
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: view == MistakesLibraryTab.mistakes
          ? FloatingActionButton.extended(
              onPressed: () => context.push('/capture'),
              icon: const Icon(Icons.add_a_photo_outlined),
              label: const Text('录错题'),
            )
          : FloatingActionButton.extended(
              onPressed: () => context.push('/knowledge/import'),
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('导入期末重点'),
            ),
      body: Builder(
        builder: (context) {
          final mistakesAsync = ref.watch(savedMistakesProvider);
          final baseRows = _keywords.isNotEmpty
              ? (_ftsResults ?? const <Mistake>[])
              : (mistakesAsync.asData?.value ?? const <Mistake>[]);
          final filtered = _applyLocalFilters(baseRows);
          return StudyList(
            children: [
              SegmentedButton<MistakesLibraryTab>(
                segments: const [
                  ButtonSegment(
                    value: MistakesLibraryTab.mistakes,
                    label: Text('错题列表'),
                    icon: Icon(Icons.edit_note),
                  ),
                  ButtonSegment(
                    value: MistakesLibraryTab.courses,
                    label: Text('课程知识清单'),
                    icon: Icon(Icons.list_alt),
                  ),
                ],
                selected: {view},
                onSelectionChanged: (selection) => ref
                    .read(mistakesLibraryTabProvider.notifier)
                    .select(selection.single),
              ),
              const SizedBox(height: 14),
              if (view == MistakesLibraryTab.mistakes) ...[
                TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: '搜索题干、解析、错因笔记或章节…',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _keywords.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchController.clear();
                              _onKeywordsChanged('');
                            },
                          )
                        : null,
                  ),
                  onChanged: _onKeywordsChanged,
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilterChip(
                        label: const Text('全部学段'),
                        selected: _stageFilter == null,
                        onSelected: (_) => setState(() => _stageFilter = null),
                      ),
                      const SizedBox(width: 6),
                      for (final stage in StudyLabels.stages) ...[
                        FilterChip(
                          label: Text(stage.label),
                          selected: _stageFilter == stage.code,
                          onSelected: (sel) => setState(
                            () => _stageFilter = sel ? stage.code : null,
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
                if (availableSubjects.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilterChip(
                          label: const Text('全部学科'),
                          selected: _subjectFilter == null,
                          onSelected: (_) =>
                              setState(() => _subjectFilter = null),
                        ),
                        const SizedBox(width: 6),
                        for (final subject in availableSubjects) ...[
                          FilterChip(
                            label: Text(StudyLabels.subjectLabel(subject)),
                            selected: _subjectFilter == subject,
                            onSelected: (sel) => setState(
                              () => _subjectFilter = sel ? subject : null,
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('全部状态'),
                            selected: _masteryBand == _MasteryBand.all,
                            onSelected: (_) =>
                                setState(() => _masteryBand = _MasteryBand.all),
                          ),
                          ChoiceChip(
                            label: const Text('待巩固'),
                            selected: _masteryBand == _MasteryBand.weak,
                            onSelected: (_) => setState(
                              () => _masteryBand = _MasteryBand.weak,
                            ),
                          ),
                          ChoiceChip(
                            label: const Text('有点模糊'),
                            selected: _masteryBand == _MasteryBand.vague,
                            onSelected: (_) => setState(
                              () => _masteryBand = _MasteryBand.vague,
                            ),
                          ),
                          ChoiceChip(
                            label: const Text('已掌握'),
                            selected: _masteryBand == _MasteryBand.mastered,
                            onSelected: (_) => setState(
                              () => _masteryBand = _MasteryBand.mastered,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _showExportDialog(filtered),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: const Text('导出试卷'),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if ((mistakesAsync.isLoading && !mistakesAsync.hasValue) ||
                    _searchingFts)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else if (filtered.isEmpty)
                  const EmptyStudyState(
                    icon: Icons.book_outlined,
                    label: '当前条件下还没有错题。点右下角「录错题」录入第一道，或到首页加载体验示例。',
                  )
                else ...[
                  for (final row in filtered)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Card(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(22),
                          onTap: () => context.push('/mistakes/${row.id}'),
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    StudyPill(
                                      label: StudyLabels.stageLabel(row.stage),
                                      background:
                                          theme.colorScheme.primaryContainer,
                                      foreground:
                                          theme.colorScheme.onPrimaryContainer,
                                    ),
                                    StudyPill(
                                      label: StudyLabels.subjectLabel(
                                        row.subject,
                                      ),
                                      background:
                                          theme.colorScheme.secondaryContainer,
                                      foreground: theme
                                          .colorScheme
                                          .onSecondaryContainer,
                                    ),
                                    StudyPill(
                                      label: StudyLabels.questionTypeLabel(
                                        row.questionType,
                                      ),
                                    ),
                                    MasteryBadge(score: row.masteryScore),
                                    if (row.originalImagePath != null ||
                                        row.figureImagePath != null)
                                      const StudyPill(
                                        label: '含图',
                                        icon: Icons.image_outlined,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                SafeMathMarkdown(row.stem),
                                if (row.errorNote.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.lightbulb_outline,
                                        size: 16,
                                        color: colors.vague,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          row.errorNote,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(color: colors.vague),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 64),
              ] else ...[
                Card(
                  color: theme.colorScheme.secondaryContainer.withValues(
                    alpha: 0.5,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '大学生期末 / 课程重点复习清单',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '把老师划的复习大纲、笔记文本或重点清单拍照导进来，自动拆成知识点卡片：概念课直接刷「背诵卡」，理科/专业课勾选重点让 AI 出期末自测题，做错自动收录进错题本。',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.tonalIcon(
                          onPressed: () => context.push('/knowledge/import'),
                          icon: const Icon(Icons.auto_awesome_outlined),
                          label: const Text('导入新的复习大纲 / 知识点'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                ...courses.when(
                  loading: () => const [
                    Center(child: CircularProgressIndicator()),
                  ],
                  error: (_, _) => const [
                    EmptyStudyState(
                      icon: Icons.info_outline,
                      label: '无法读取课程知识清单。',
                    ),
                  ],
                  data: (rows) => rows.isEmpty
                      ? const [
                          EmptyStudyState(
                            icon: Icons.list_alt,
                            label: '还没有课程知识清单。',
                          ),
                        ]
                      : [
                          for (final row in rows)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _CourseCard(
                                coverage: row,
                                masteredColor: colors.mastered,
                              ),
                            ),
                        ],
                ),
                const SizedBox(height: 64),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _CourseCard extends StatelessWidget {
  const _CourseCard({required this.coverage, required this.masteredColor});
  final CourseCoverage coverage;
  final Color masteredColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mat = coverage.material;
    final daysLeft = mat.examDate?.difference(DateTime.now().toUtc()).inDays;
    final pct = (coverage.fraction * 100).round();

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => context.push('/knowledge/course/${mat.id}'),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      mat.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (daysLeft != null)
                    StudyPill(
                      label: daysLeft >= 0 ? '距考试 $daysLeft 天' : '已过考试日',
                      background: const Color(0xfffde8ed),
                      foreground: const Color(0xffa44359),
                      icon: Icons.schedule_rounded,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  StudyPill(
                    label: StudyLabels.stageLabel(mat.stage),
                    background: theme.colorScheme.primaryContainer,
                    foreground: theme.colorScheme.onPrimaryContainer,
                  ),
                  StudyPill(
                    label: StudyLabels.subjectLabel(mat.subject),
                    background: theme.colorScheme.secondaryContainer,
                    foreground: theme.colorScheme.onSecondaryContainer,
                  ),
                  StudyPill(
                    label: '共 ${coverage.total} 个重点 · 已掌握 ${coverage.mastered}',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        minHeight: 8,
                        value: coverage.fraction,
                        color: masteredColor,
                        backgroundColor: theme.colorScheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '$pct%',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: masteredColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => context.push(
                      '/practice/flashcards?materialId=${mat.id}',
                    ),
                    icon: const Icon(Icons.view_carousel_outlined, size: 17),
                    label: const Text('背诵卡'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        context.push('/practice/quiz?materialId=${mat.id}'),
                    icon: const Icon(Icons.fact_check_outlined, size: 17),
                    label: const Text('AI 期末自测'),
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
