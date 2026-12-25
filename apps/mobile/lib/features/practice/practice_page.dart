import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/layout.dart';
import '../../core/widgets/safe_math_markdown.dart';

enum PracticeView {
  today('today', '今日建议复习', Icons.event_available_outlined),
  similar('similar', '按错题练同类', Icons.layers_outlined),
  quiz('quiz', '期末知识点自测', Icons.fact_check_outlined),
  flashcards('flashcards', '知识点背诵卡', Icons.view_carousel_outlined);

  const PracticeView(this.path, this.label, this.icon);
  final String path;
  final String label;
  final IconData icon;
}

class PracticePage extends StatelessWidget {
  const PracticePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('刷题'), automaticallyImplyLeading: false),
    body: StudyList(
      children: [
        for (final mode in PracticeView.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                leading: Icon(
                  mode.icon,
                  color: Theme.of(context).colorScheme.primary,
                ),
                title: Text(mode.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/practice/${mode.path}'),
              ),
            ),
          ),
      ],
    ),
  );
}

class PracticeModePage extends ConsumerWidget {
  const PracticeModePage(this.mode, {super.key});
  final PracticeView mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final List<Widget> children;
    if (mode == PracticeView.today || mode == PracticeView.similar) {
      children = ref
          .watch(savedMistakesProvider)
          .when(
            loading: () => const [Center(child: CircularProgressIndicator())],
            error: (_, _) => const [
              EmptyStudyState(icon: Icons.info_outline, label: '无法读取错题。'),
            ],
            data: (rows) {
              final list = rows
                  .where(
                    (row) =>
                        mode == PracticeView.similar ||
                        row.nextReviewAt == null ||
                        !row.nextReviewAt!.isAfter(now),
                  )
                  .toList();
              return list.isEmpty
                  ? const [
                      EmptyStudyState(
                        icon: Icons.check_circle_outline,
                        label: '当前没有可复习的错题。',
                      ),
                    ]
                  : [
                      for (final row in list)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card(
                            child: ExpansionTile(
                              title: SafeMathMarkdown(row.stem),
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: SafeMathMarkdown(
                                    row.analysis.isEmpty
                                        ? row.answer
                                        : row.analysis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ];
            },
          );
    } else {
      children = ref
          .watch(courseCoverageProvider)
          .when(
            loading: () => const [Center(child: CircularProgressIndicator())],
            error: (_, _) => const [
              EmptyStudyState(icon: Icons.info_outline, label: '无法读取课程。'),
            ],
            data: (courses) => courses.isEmpty
                ? const [
                    EmptyStudyState(
                      icon: Icons.school_outlined,
                      label: '添加课程知识清单后即可查看复习重点。',
                    ),
                  ]
                : [
                    for (final course in courses)
                      Card(
                        child: ListTile(
                          leading: Icon(mode.icon),
                          title: Text(course.material.title),
                          subtitle: Text('${course.total} 个知识点'),
                        ),
                      ),
                  ],
          );
    }
    return Scaffold(
      appBar: AppBar(title: Text(mode.label)),
      body: StudyList(children: children),
    );
  }
}
