import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/layout.dart';
import '../../core/widgets/study_badges.dart';

enum PracticeView {
  today(
    'today',
    '今日建议复习',
    '按间隔重复曲线，优先重做今天到期的错题',
    Icons.event_available_outlined,
  ),
  similar(
    'similar',
    '按错题练同类',
    '优先匹配自有题库与缓存题，不足时一键 AI 生成变式',
    Icons.layers_outlined,
  ),
  quiz(
    'quiz',
    '期末知识点自测',
    '勾选课程重点定向刷题，答错自动收录到错题本',
    Icons.fact_check_outlined,
  ),
  flashcards(
    'flashcards',
    '知识点背诵卡',
    '先回忆核心要点再翻面核对，适合高数/专业课/概念课',
    Icons.view_carousel_outlined,
  );

  const PracticeView(this.path, this.label, this.subtitle, this.icon);
  final String path;
  final String label;
  final String subtitle;
  final IconData icon;
}

class PracticePage extends ConsumerWidget {
  const PracticePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final mistakes = ref.watch(savedMistakesProvider).asData?.value ?? const [];
    final courses = ref.watch(courseCoverageProvider).asData?.value ?? const [];
    final dueCards = ref.watch(dueFlashcardsProvider).asData?.value ?? const [];
    final bankQuestions =
        ref.watch(bankQuestionsProvider).asData?.value ?? const [];
    final now = DateTime.now().toUtc();
    final dueMistakes = mistakes
        .where((m) => m.nextReviewAt == null || !m.nextReviewAt!.isAfter(now))
        .length;

    String badgeFor(PracticeView mode) => switch (mode) {
      PracticeView.today => '$dueMistakes 道待复习',
      PracticeView.similar => '${mistakes.length} 道错题可选',
      PracticeView.quiz => '${courses.length} 门课程重点',
      PracticeView.flashcards => '${dueCards.length} 张待背诵',
    };

    return Scaffold(
      appBar: AppBar(title: const Text('刷题'), automaticallyImplyLeading: false),
      body: StudyList(
        children: [
          for (final mode in PracticeView.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () => context.push('/practice/${mode.path}'),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            mode.icon,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    mode.label,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(width: 8),
                                  StudyPill(
                                    label: badgeFor(mode),
                                    background:
                                        theme.colorScheme.secondaryContainer,
                                    foreground:
                                        theme.colorScheme.onSecondaryContainer,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                mode.subtitle,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 10,
              ),
              leading: Icon(
                Icons.inventory_2_outlined,
                color: theme.colorScheme.secondary,
              ),
              title: const Text('题库与 AI 缓存管理'),
              subtitle: Text('当前本地共 ${bankQuestions.length} 道练习题（支持导入 Excel / JSON）'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/bank'),
            ),
          ),
        ],
      ),
    );
  }
}
