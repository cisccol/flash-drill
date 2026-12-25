import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/analytics/analytics_page.dart';
import '../features/bank/question_bank_page.dart';
import '../features/capture/capture_mistake_page.dart';
import '../features/home/home_page.dart';
import '../features/knowledge/course_detail_page.dart';
import '../features/knowledge/knowledge_import_page.dart';
import '../features/mistakes/mistake_detail_page.dart';
import '../features/mistakes/mistakes_page.dart';
import '../features/practice/flashcard_review_page.dart';
import '../features/practice/practice_page.dart';
import '../features/practice/practice_session_page.dart';
import '../features/settings/settings_page.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => ApplicationShell(shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/', builder: (_, _) => const HomePage())],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/mistakes',
                builder: (_, _) => const MistakesPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/practice',
                builder: (_, _) => const PracticePage(),
                routes: [
                  GoRoute(
                    path: 'today',
                    builder: (_, _) =>
                        const PracticeSessionPage(mode: PracticeView.today),
                  ),
                  GoRoute(
                    path: 'similar',
                    builder: (_, state) => PracticeSessionPage(
                      mode: PracticeView.similar,
                      initialMistakeId: state.uri.queryParameters['mistakeId'],
                    ),
                  ),
                  GoRoute(
                    path: 'quiz',
                    builder: (_, state) {
                      final rawTags = state.uri.queryParameters['tagIds'] ?? '';
                      final tags = rawTags
                          .split(',')
                          .map((e) => e.trim())
                          .where((e) => e.isNotEmpty)
                          .toSet();
                      return PracticeSessionPage(
                        mode: PracticeView.quiz,
                        initialMaterialId:
                            state.uri.queryParameters['materialId'],
                        initialTagIds: tags,
                      );
                    },
                  ),
                  GoRoute(
                    path: 'flashcards',
                    builder: (_, state) => FlashcardReviewPage(
                      materialId: state.uri.queryParameters['materialId'],
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/analytics',
                builder: (_, _) => const AnalyticsPage(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(path: '/capture', builder: (_, _) => const CaptureMistakePage()),
      GoRoute(
        path: '/mistakes/:id',
        builder: (_, state) =>
            MistakeDetailPage(mistakeId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/mistakes/:id/edit',
        builder: (_, state) =>
            CaptureMistakePage(mistakeId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/knowledge/import',
        builder: (_, _) => const KnowledgeImportPage(),
      ),
      GoRoute(
        path: '/knowledge/course/:id',
        builder: (_, state) =>
            CourseDetailPage(materialId: state.pathParameters['id']!),
      ),
      GoRoute(path: '/bank', builder: (_, _) => const QuestionBankPage()),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsPage()),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class ApplicationShell extends StatelessWidget {
  const ApplicationShell(this.shell, {super.key});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: shell,
    bottomNavigationBar: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (index) =>
            shell.goBranch(index, initialLocation: index == shell.currentIndex),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: '首页',
          ),
          NavigationDestination(
            icon: Icon(Icons.book_outlined),
            selectedIcon: Icon(Icons.book_rounded),
            label: '错题本',
          ),
          NavigationDestination(
            icon: Icon(Icons.quiz_outlined),
            selectedIcon: Icon(Icons.quiz_rounded),
            label: '刷题',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights_rounded),
            label: '学情',
          ),
        ],
      ),
    ),
  );
}
