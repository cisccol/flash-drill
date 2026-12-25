import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/layout.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final mistakes = ref.watch(savedMistakesProvider).asData?.value;
    final courses = ref.watch(courseCoverageProvider).asData?.value;
    final now = DateTime.now();
    final due = mistakes
        ?.where((m) => m.nextReviewAt == null || !m.nextReviewAt!.isAfter(now))
        .length;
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
            color: theme.colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.event_note_outlined,
                    color: theme.colorScheme.primary,
                    size: 30,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '今日建议复习',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    due == null ? '正在读取复习安排' : '$due 道错题待复习',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: () => context.go('/practice/today'),
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: const Text('查看复习'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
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
              title: const Text('错题本'),
              subtitle: Text(
                '${mistakes?.length ?? '—'} 道错题 · ${courses?.length ?? '—'} 门课程',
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
