import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../app/layout.dart';

class AnalyticsPage extends ConsumerWidget {
  const AnalyticsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.extension<MasteryColors>()!;
    return Scaffold(
      appBar: AppBar(title: const Text('学情'), automaticallyImplyLeading: false),
      body: StudyList(
        children: [
          Text('学科掌握度', style: theme.textTheme.titleLarge),
          const SizedBox(height: 10),
          ...ref
              .watch(subjectMasteryProvider)
              .when(
                loading: () => const [
                  Center(child: CircularProgressIndicator()),
                ],
                error: (_, _) => const [
                  EmptyStudyState(icon: Icons.info_outline, label: '无法读取学情。'),
                ],
                data: (rows) => rows.isEmpty
                    ? const [
                        EmptyStudyState(
                          icon: Icons.insights_outlined,
                          label: '保存错题并完成复习后，这里会显示掌握度。',
                        ),
                      ]
                    : [
                        for (final row in rows)
                          Card(
                            child: ListTile(
                              title: Text(row.subject),
                              subtitle: LinearProgressIndicator(
                                value: row.mastered / row.total,
                                color: colors.mastered,
                              ),
                              trailing: Text('${row.mastered}/${row.total}'),
                            ),
                          ),
                      ],
              ),
          const SizedBox(height: 24),
          Text('期末重点覆盖率', style: theme.textTheme.titleLarge),
          const SizedBox(height: 10),
          ...ref
              .watch(courseCoverageProvider)
              .when(
                loading: () => const [
                  Center(child: CircularProgressIndicator()),
                ],
                error: (_, _) => const [
                  EmptyStudyState(icon: Icons.info_outline, label: '无法读取课程进度。'),
                ],
                data: (rows) => rows.isEmpty
                    ? const [
                        EmptyStudyState(
                          icon: Icons.school_outlined,
                          label: '暂无课程复习进度。',
                        ),
                      ]
                    : [
                        for (final row in rows)
                          Card(
                            child: ListTile(
                              title: Text(row.material.title),
                              subtitle: LinearProgressIndicator(
                                value: row.fraction,
                                color: colors.mastered,
                              ),
                              trailing: Text(
                                '${(row.fraction * 100).round()}%',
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
