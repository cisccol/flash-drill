import 'package:drift/drift.dart' show Value;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../app/layout.dart';
import '../../core/database/app_database.dart';
import '../../core/database/mistake_repository.dart';
import '../../core/models/study_labels.dart';
import '../../core/pdf/exam_paper_builder.dart';
import '../../core/widgets/safe_math_markdown.dart';
import '../../core/widgets/study_badges.dart';

class CourseDetailPage extends ConsumerStatefulWidget {
  const CourseDetailPage({required this.materialId, super.key});
  final String materialId;

  @override
  ConsumerState<CourseDetailPage> createState() => _CourseDetailPageState();
}

class _CourseDetailPageState extends ConsumerState<CourseDetailPage> {
  final Set<String> _selectedTagIds = {};

  Future<void> _pickExamDate(StudyMaterial material) async {
    final initial =
        material.examDate?.toLocal() ??
        DateTime.now().add(const Duration(days: 14));
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
      initialDate: initial,
    );
    if (picked == null) return;
    await ref
        .read(knowledgeRepositoryProvider)
        .updateMaterial(
          material.id,
          StudyMaterialsCompanion(examDate: Value(picked.toUtc())),
        );
  }

  Future<void> _addOrEditCard(
    StudyMaterial material, {
    KnowledgeTag? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final summaryCtrl = TextEditingController(text: existing?.summary ?? '');
    var weight = existing?.examWeight ?? 2;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? '新增知识点卡片' : '编辑知识点卡片'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: '知识点名称'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: weight,
                  decoration: const InputDecoration(labelText: '考频 / 重要程度'),
                  items: const [
                    DropdownMenuItem(value: 3, child: Text('核心必考（权重 3）')),
                    DropdownMenuItem(value: 2, child: Text('高频重点（权重 2）')),
                    DropdownMenuItem(value: 1, child: Text('基础了解（权重 1）')),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => weight = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: summaryCtrl,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: '核心要点与背诵内容（支持 Markdown 和 \$公式\$）',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    final name = nameCtrl.text.trim();
    final summary = summaryCtrl.text.trim();
    nameCtrl.dispose();
    summaryCtrl.dispose();
    if (saved != true || name.isEmpty) return;

    final repo = ref.read(knowledgeRepositoryProvider);
    if (existing == null) {
      await repo.upsertTag(
        KnowledgeTagsCompanion.insert(
          materialId: Value(material.id),
          stage: material.stage,
          subject: material.subject,
          name: name,
          normalizedName: name,
          summary: Value(summary),
          examWeight: Value(weight),
        ),
      );
    } else {
      await repo.updateTag(
        existing.id,
        KnowledgeTagsCompanion(
          name: Value(name),
          summary: Value(summary),
          examWeight: Value(weight),
        ),
      );
    }
  }

  Future<void> _exportCourseSheet(
    StudyMaterial material,
    List<KnowledgeTag> tags,
  ) async {
    final relatedMistakes = await ref
        .read(mistakeRepositoryProvider)
        .search(MistakeFilter(subject: material.subject));
    final mediaPaths = <String>[
      for (final m in relatedMistakes) ...[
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
          mistakes: relatedMistakes,
          knowledgeCards: tags,
          mediaBytes: mediaBytes,
          options: ExamPaperOptions(
            title: '${material.title} · 考前冲刺复习单',
            subtitle: StudyLabels.subjectLabel(material.subject),
            includeAnswers: true,
            includeNotes: true,
          ),
        );
    final exported = await ref
        .read(fileExportServiceProvider)
        .exportPrintableHtml(
          fileName:
              'course_review_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.html',
          htmlContent: html,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(exported.locationLabel)));
  }

  Future<void> _deleteCourse(StudyMaterial material) async {
    final ok = await showStudyConfirmDialog(
      context,
      title: '删除整个课程清单？',
      message: '将移除「${material.title}」及其下属的所有知识点卡片（已收录到错题本的错题会保留）。',
      confirmLabel: '确认删除',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(knowledgeRepositoryProvider).deleteMaterial(material.id);
    if (!mounted) return;
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<MasteryColors>()!;
    final courses = ref.watch(courseCoverageProvider).asData?.value ?? const [];
    final coverage = courses
        .where((c) => c.material.id == widget.materialId)
        .firstOrNull;

    if (coverage == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('课程知识清单')),
        body: const StudyList(
          children: [
            EmptyStudyState(icon: Icons.school_outlined, label: '未找到该课程清单。'),
          ],
        ),
      );
    }

    final material = coverage.material;
    return StreamBuilder<List<KnowledgeTag>>(
      stream: ref
          .read(knowledgeRepositoryProvider)
          .watchTags(materialId: material.id),
      builder: (context, snapshot) {
        final tags = snapshot.data ?? const [];
        return Scaffold(
          appBar: AppBar(
            title: Text(material.title),
            actions: [
              IconButton(
                tooltip: '导出期末冲刺单',
                icon: const Icon(Icons.picture_as_pdf_outlined),
                onPressed: () => _exportCourseSheet(material, tags),
              ),
              IconButton(
                tooltip: '删除课程',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => _deleteCourse(material),
              ),
              const SizedBox(width: 4),
            ],
          ),
          bottomNavigationBar: SafeArea(
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(
                  top: BorderSide(color: theme.colorScheme.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: tags.isEmpty
                          ? null
                          : () => context.push(
                              '/practice/flashcards?materialId=${material.id}',
                            ),
                      icon: const Icon(Icons.view_carousel_outlined),
                      label: const Text('背诵卡片'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: tags.isEmpty
                          ? null
                          : () {
                              final query = _selectedTagIds.isEmpty
                                  ? 'materialId=${material.id}'
                                  : 'materialId=${material.id}&tagIds=${_selectedTagIds.take(5).join(',')}';
                              context.push('/practice/quiz?$query');
                            },
                      icon: const Icon(Icons.auto_awesome_rounded),
                      label: Text(
                        _selectedTagIds.isEmpty
                            ? 'AI 期末自测'
                            : '自测已选 (${_selectedTagIds.length})',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          body: StudyList(
            children: [
              Card(
                color: theme.colorScheme.primaryContainer.withValues(
                  alpha: 0.65,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          StudyPill(
                            label: StudyLabels.stageLabel(material.stage),
                          ),
                          StudyPill(
                            label: StudyLabels.subjectLabel(material.subject),
                          ),
                          StudyPill(
                            label:
                                '重点掌握 ${coverage.mastered}/${coverage.total}（权重 ${(coverage.fraction * 100).round()}%）',
                            background: colors.mastered.withValues(alpha: 0.14),
                            foreground: colors.mastered,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          minHeight: 8,
                          value: coverage.fraction,
                          color: colors.mastered,
                          backgroundColor: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              material.examDate == null
                                  ? '未设置考试日期（设置后复习间隔会自动冲刺加密）'
                                  : '目标考试日期：${DateFormat('yyyy-MM-dd').format(material.examDate!.toLocal())}',
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => _pickExamDate(material),
                            icon: const Icon(Icons.calendar_today, size: 16),
                            label: Text(
                              material.examDate == null ? '设考试日' : '修改',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '知识点清单（勾选 1~5 个可定向自测）',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _addOrEditCard(material),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('新增卡片'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (tags.isEmpty)
                const EmptyStudyState(
                  icon: Icons.style_outlined,
                  label: '这门课还没有知识点卡片，点右上角「新增卡片」添加吧。',
                )
              else
                for (final tag in tags)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: ExpansionTile(
                        leading: Checkbox(
                          value: _selectedTagIds.contains(tag.id),
                          onChanged: (checked) => setState(() {
                            if (checked == true) {
                              if (_selectedTagIds.length < 5) {
                                _selectedTagIds.add(tag.id);
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('单次定向自测最多选择 5 个知识点。'),
                                  ),
                                );
                              }
                            } else {
                              _selectedTagIds.remove(tag.id);
                            }
                          }),
                        ),
                        title: Text(
                          tag.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              ExamWeightBadge(weight: tag.examWeight),
                              MasteryBadge(score: tag.masteryScore),
                            ],
                          ),
                        ),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SafeMathMarkdown(
                                  tag.summary.isEmpty
                                      ? '（暂无核心要点摘要）'
                                      : tag.summary,
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => _addOrEditCard(
                                        material,
                                        existing: tag,
                                      ),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('编辑'),
                                    ),
                                    TextButton.icon(
                                      onPressed: () async {
                                        await ref
                                            .read(knowledgeRepositoryProvider)
                                            .deleteTag(tag.id);
                                      },
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 16,
                                      ),
                                      label: const Text('移除'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}
