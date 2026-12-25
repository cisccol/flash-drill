import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../app/layout.dart';
import '../../core/database/analytics_repository.dart';
import '../../core/database/knowledge_repository.dart';
import '../../core/models/study_labels.dart';
import '../../core/widgets/study_badges.dart';

class AnalyticsPage extends ConsumerWidget {
  const AnalyticsPage({super.key});

  String _buildSuggestion({
    required StudyOverviewStats? overview,
    required List<WeakTagStat> weakTags,
    required List<ErrorReasonStat> reasons,
    required List<CourseCoverage> courses,
  }) {
    if (overview == null ||
        (overview.totalMistakes == 0 && overview.totalTags == 0)) {
      return '录入几道错题或导入一门课的复习大纲后，这里会自动生成针对你的薄弱点复习建议。';
    }
    final parts = <String>[];
    if (weakTags.isNotEmpty) {
      final topNames = weakTags.take(2).map((w) => '「${w.tag.name}」').join('、');
      parts.add('当前最需要优先巩固的薄弱点是 $topNames，建议先刷 2~3 道同类题或背诵卡片。');
    }
    if (reasons.isNotEmpty) {
      final topReason = reasons.first;
      parts.add(
        '你的高频错因偏向「${StudyLabels.errorReasonLabel(topReason.reasonType)}」（${topReason.count} 次），复盘时建议重点圈出关键条件或验算步骤。',
      );
    }
    final urgentCourses = courses
        .where((c) => c.material.examDate != null && c.fraction < 0.8)
        .toList();
    if (urgentCourses.isNotEmpty) {
      final next = urgentCourses.first;
      final days = next.material.examDate!
          .difference(DateTime.now().toUtc())
          .inDays;
      if (days >= 0) {
        parts.add(
          '「${next.material.title}」距考试约 $days 天，目前重点覆盖率为 ${(next.fraction * 100).round()}%，建议优先清零“核心必考”卡片。',
        );
      }
    }
    return parts.isEmpty ? '整体掌握状态非常扎实！保持轻量间隔复习即可稳步巩固。' : parts.join('\n');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.extension<MasteryColors>()!;
    final overview = ref.watch(studyOverviewProvider).asData?.value;
    final subjectMastery = ref.watch(subjectMasteryProvider);
    final courses = ref.watch(courseCoverageProvider);
    final weakTags = ref.watch(weakTagsProvider).asData?.value ?? const [];
    final reasons = ref.watch(errorReasonsProvider).asData?.value ?? const [];
    final achievements =
        ref.watch(achievementsProvider).asData?.value ?? const [];

    final masteryPct = overview == null || overview.totalMistakes == 0
        ? 0
        : ((overview.masteredMistakes / overview.totalMistakes) * 100).round();

    return Scaffold(
      appBar: AppBar(title: const Text('学情'), automaticallyImplyLeading: false),
      body: StudyList(
        children: [
          Row(
            children: [
              Expanded(
                child: _MetricTile(
                  label: '错题总数',
                  value: '${overview?.totalMistakes ?? 0}',
                  accent: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricTile(
                  label: '错题掌握率',
                  value: '$masteryPct%',
                  accent: colors.mastered,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricTile(
                  label: '累计复习',
                  value: '${overview?.totalAttempts ?? 0} 次',
                  accent: theme.colorScheme.secondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Card(
            color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.55),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.tips_and_updates_outlined,
                        color: theme.colorScheme.secondary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '个性化复习建议',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _buildSuggestion(
                      overview: overview,
                      weakTags: weakTags,
                      reasons: reasons,
                      courses: courses.asData?.value ?? const [],
                    ),
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          Text(
            '薄弱知识点排行',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          if (weakTags.isEmpty)
            const EmptyStudyState(
              icon: Icons.verified_outlined,
              label: '暂无明显薄弱知识点，继续保持！',
            )
          else
            for (final item in weakTags)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 8,
                    ),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.tag.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        MasteryBadge(score: item.avgMastery),
                      ],
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          StudyPill(
                            label: StudyLabels.subjectLabel(item.tag.subject),
                          ),
                          ExamWeightBadge(weight: item.tag.examWeight),
                          if (item.mistakeCount > 0)
                            StudyPill(label: '关联 ${item.mistakeCount} 道错题'),
                        ],
                      ),
                    ),
                    onTap: item.tag.materialId != null
                        ? () => context.push(
                            '/knowledge/course/${item.tag.materialId}',
                          )
                        : () => context.go('/mistakes'),
                  ),
                ),
              ),
          const SizedBox(height: 20),
          Text(
            '各学科掌握度',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          ...subjectMastery.when(
            loading: () => const [Center(child: CircularProgressIndicator())],
            error: (_, _) => const [
              EmptyStudyState(icon: Icons.info_outline, label: '无法读取学情。'),
            ],
            data: (rows) => rows.isEmpty
                ? const [
                    EmptyStudyState(
                      icon: Icons.insights_outlined,
                      label: '保存错题并完成复习后，这里会显示各学科掌握度。',
                    ),
                  ]
                : [
                    for (final row in rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Card(
                          child: ListTile(
                            title: Text(
                              StudyLabels.subjectLabel(row.subject),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  minHeight: 8,
                                  value: row.total == 0
                                      ? 0
                                      : row.mastered / row.total,
                                  color: colors.mastered,
                                ),
                              ),
                            ),
                            trailing: Text(
                              '${row.mastered}/${row.total}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
          ),
          if (reasons.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              '错因分布分析',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    for (final stat in reasons) ...[
                      Row(
                        children: [
                          SizedBox(
                            width: 88,
                            child: Text(
                              StudyLabels.errorReasonLabel(stat.reasonType),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                minHeight: 8,
                                value: overview == null ||
                                        overview.totalMistakes == 0
                                    ? 0
                                    : stat.count / overview.totalMistakes,
                                color: colors.vague,
                                backgroundColor:
                                    theme.colorScheme.surfaceContainerHighest,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text('${stat.count} 题'),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Text(
            '期末重点覆盖率',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          ...courses.when(
            loading: () => const [Center(child: CircularProgressIndicator())],
            error: (_, _) => const [
              EmptyStudyState(icon: Icons.info_outline, label: '无法读取课程进度。'),
            ],
            data: (rows) => rows.isEmpty
                ? const [
                    EmptyStudyState(
                      icon: Icons.school_outlined,
                      label: '导入课程复习重点后，这里会实时追踪重点覆盖率。',
                    ),
                  ]
                : [
                    for (final row in rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Card(
                          child: ListTile(
                            title: Text(
                              row.material.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  minHeight: 8,
                                  value: row.fraction,
                                  color: colors.mastered,
                                ),
                              ),
                            ),
                            trailing: Text(
                              '${(row.fraction * 100).round()}%',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: colors.mastered,
                              ),
                            ),
                            onTap: () => context.push(
                              '/knowledge/course/${row.material.id}',
                            ),
                          ),
                        ),
                      ),
                  ],
          ),
          const SizedBox(height: 20),
          Text(
            '学习成就（无强制打卡）',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final a in achievements)
                SizedBox(
                  width: 205,
                  child: Card(
                    color: a.unlockedAt != null
                        ? theme.colorScheme.primaryContainer.withValues(
                            alpha: 0.65,
                          )
                        : Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            a.unlockedAt != null
                                ? Icons.emoji_events_rounded
                                : Icons.outlined_flag_rounded,
                            color: a.unlockedAt != null
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            a.title,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            a.description,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            a.unlockedAt != null
                                ? '已达成'
                                : '进度 ${a.progress}/${a.target}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: a.unlockedAt != null
                                  ? colors.mastered
                                  : theme.colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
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

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
