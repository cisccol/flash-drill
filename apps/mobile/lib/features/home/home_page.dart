import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../app/layout.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  bool _seeding = false;

  Future<void> _loadDemoData() async {
    setState(() => _seeding = true);
    try {
      await ref.read(sampleDataSeederProvider).seedDemoData();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已加载多学科示例（初中数学、高中物理、大学高数与数据结构期末重点）！')),
      );
    } finally {
      if (mounted) setState(() => _seeding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<MasteryColors>()!;
    final mistakes = ref.watch(savedMistakesProvider).asData?.value;
    final courses = ref.watch(courseCoverageProvider).asData?.value;
    final dueCards = ref.watch(dueFlashcardsProvider).asData?.value;
    final overview = ref.watch(studyOverviewProvider).asData?.value;

    final now = DateTime.now().toUtc();
    final dueMistakes = mistakes
        ?.where((m) => m.nextReviewAt == null || !m.nextReviewAt!.isAfter(now))
        .length;
    final isEmpty =
        mistakes != null &&
        courses != null &&
        mistakes.isEmpty &&
        courses.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('错题小助手'),
        actions: [
          IconButton(
            tooltip: '设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: StudyList(
        children: [
          Card(
            color: theme.colorScheme.surfaceContainerLow,
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.event_note_outlined,
                        color: theme.colorScheme.primary,
                        size: 28,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '今日建议复习',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    dueMistakes == null
                        ? '正在读取复习安排…'
                        : '$dueMistakes 道错题待复习 · ${dueCards?.length ?? 0} 张重点卡片待背诵',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: () => context.push('/practice/today'),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('开始错题复习'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => context.push('/practice/flashcards'),
                        icon: const Icon(Icons.view_carousel_outlined),
                        label: const Text('背诵重点卡片'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (isEmpty) ...[
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.auto_awesome_rounded,
                          color: theme.colorScheme.secondary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '体验示例',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '载入数学、物理和大学期末复习示例，体验错题、背诵卡与题库。',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _seeding ? null : _loadDemoData,
                      icon: _seeding
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_done_rounded),
                      label: Text(_seeding ? '载入中…' : '一键载入多学科体验示例'),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _QuickActionCard(
                  icon: Icons.add_a_photo_outlined,
                  title: '拍题 / 录错题',
                  subtitle: 'AI 识图或手动录入',
                  color: theme.colorScheme.primary,
                  onTap: () => context.push('/capture'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _QuickActionCard(
                  icon: Icons.upload_file_outlined,
                  title: '导入期末重点',
                  subtitle: '大纲/清单拆知识卡',
                  color: theme.colorScheme.secondary,
                  onTap: () => context.push('/knowledge/import'),
                ),
              ),
            ],
          ),
          if (courses != null && courses.isNotEmpty) ...[
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '期末 / 课程重点进度',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextButton(
                  onPressed: () {
                    ref
                        .read(mistakesLibraryTabProvider.notifier)
                        .select(MistakesLibraryTab.courses);
                    context.go('/mistakes');
                  },
                  child: const Text('全部'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final course in courses.take(3))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: () =>
                        context.push('/knowledge/course/${course.material.id}'),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            course.material.title,
                            style: theme.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              course.material.subject,
                              if (course.material.examDate case final date?)
                                date.isBefore(now)
                                    ? '已过考试日'
                                    : '距考试 ${date.difference(now).inDays} 天',
                            ].join(' · '),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: LinearProgressIndicator(
                                    minHeight: 7,
                                    value: course.fraction,
                                    color: colors.mastered,
                                    backgroundColor: theme
                                        .colorScheme
                                        .surfaceContainerHighest,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '${course.mastered}/${course.total} 重点',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 18),
          Text(
            '我的学习资料',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 8,
              ),
              leading: const Icon(Icons.bookmarks_outlined),
              title: const Text('错题本与课程清单'),
              subtitle: Text(
                '${mistakes?.length ?? '—'} 道错题 · ${courses?.length ?? '—'} 门课程 · ${overview?.totalQuestions ?? '—'} 道练习题库',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/mistakes'),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  const _QuickActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
