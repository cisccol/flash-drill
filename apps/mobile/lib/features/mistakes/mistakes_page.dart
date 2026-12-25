import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../app/layout.dart';
import '../../core/widgets/safe_math_markdown.dart';

enum _LibraryView { mistakes, courses }

class MistakesPage extends ConsumerStatefulWidget {
  const MistakesPage({super.key});

  @override
  ConsumerState<MistakesPage> createState() => _MistakesPageState();
}

class _MistakesPageState extends ConsumerState<MistakesPage> {
  _LibraryView _view = _LibraryView.mistakes;

  @override
  Widget build(BuildContext context) {
    final mistakes = ref.watch(savedMistakesProvider);
    final courses = ref.watch(courseCoverageProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('错题本'),
        automaticallyImplyLeading: false,
      ),
      body: StudyList(
        children: [
          SegmentedButton<_LibraryView>(
            segments: const [
              ButtonSegment(
                value: _LibraryView.mistakes,
                label: Text('错题列表'),
                icon: Icon(Icons.edit_note),
              ),
              ButtonSegment(
                value: _LibraryView.courses,
                label: Text('课程知识清单'),
                icon: Icon(Icons.list_alt),
              ),
            ],
            selected: {_view},
            onSelectionChanged: (selection) =>
                setState(() => _view = selection.single),
          ),
          const SizedBox(height: 16),
          if (_view == _LibraryView.mistakes)
            ...mistakes.when(
              loading: () => const [Center(child: CircularProgressIndicator())],
              error: (_, _) => const [
                EmptyStudyState(icon: Icons.info_outline, label: '无法读取错题。'),
              ],
              data: (rows) => rows.isEmpty
                  ? const [
                      EmptyStudyState(
                        icon: Icons.book_outlined,
                        label: '还没有保存错题。',
                      ),
                    ]
                  : [
                      for (final row in rows)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: SafeMathMarkdown(row.stem),
                            ),
                          ),
                        ),
                    ],
            )
          else
            ...courses.when(
              loading: () => const [Center(child: CircularProgressIndicator())],
              error: (_, _) => const [
                EmptyStudyState(icon: Icons.info_outline, label: '无法读取课程知识清单。'),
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
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Card(
                            child: ListTile(
                              title: Text(row.material.title),
                              subtitle: Text(
                                '${row.total} 个知识点 · 已掌握 ${row.mastered} 个',
                              ),
                              leading: const Icon(Icons.school_outlined),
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
