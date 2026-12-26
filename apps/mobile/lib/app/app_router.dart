import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/import/exam_paper_parser.dart';
import '../features/brush/brush_home_page.dart';
import '../features/brush/brush_models.dart';
import '../features/brush/brush_session_page.dart';
import '../features/decks/deck_detail_page.dart';
import '../features/decks/decks_page.dart';
import '../features/decks/favorites_page.dart';
import '../features/decks/import_deck_page.dart';
import '../features/decks/wrong_book_page.dart';
import '../features/me/me_page.dart';
import '../features/settings/settings_page.dart';
import 'app_providers.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => ApplicationShell(shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/', builder: (_, _) => const BrushHomePage()),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(path: '/decks', builder: (_, _) => const DecksPage()),
            ],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/me', builder: (_, _) => const MePage())],
          ),
        ],
      ),
      GoRoute(
        path: '/brush',
        builder: (_, state) {
          final query = state.uri.queryParameters;
          final questions = state.extra;
          return BrushSessionPage(
            mode: BrushMode.fromQuery(query['mode']),
            deckId: query['deckId'],
            questionType: query['type'],
            startIndex: int.tryParse(query['startIndex'] ?? '') ?? 0,
            count: int.tryParse(query['count'] ?? ''),
            minutes: int.tryParse(query['minutes'] ?? '') ?? 0,
            customQuestions: questions is List<ParsedExamQuestion>
                ? questions
                : const [],
          );
        },
      ),
      GoRoute(
        path: '/decks/:id',
        builder: (_, state) =>
            DeckDetailPage(deckId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/import',
        builder: (_, state) =>
            ImportDeckPage(deckId: state.uri.queryParameters['deckId']),
      ),
      GoRoute(
        path: '/wrong-book',
        builder: (_, state) =>
            WrongBookPage(deckId: state.uri.queryParameters['deckId']),
      ),
      GoRoute(
        path: '/favorites',
        builder: (_, state) =>
            FavoritesPage(deckId: state.uri.queryParameters['deckId']),
      ),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsPage()),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class ApplicationShell extends ConsumerStatefulWidget {
  const ApplicationShell(this.shell, {super.key});
  final StatefulNavigationShell shell;

  @override
  ConsumerState<ApplicationShell> createState() => _ApplicationShellState();
}

class _ApplicationShellState extends ConsumerState<ApplicationShell> {
  @override
  void initState() {
    super.initState();
    unawaited(_seedStarterDeck());
  }

  Future<void> _seedStarterDeck() async {
    try {
      await ref.read(sampleDeckSeederProvider).ensureStarterDeckSeeded();
    } catch (_) {
      // The home screen offers manual loading if initial seeding fails.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: widget.shell,
    bottomNavigationBar: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: NavigationBar(
        selectedIndex: widget.shell.currentIndex,
        onDestinationSelected: (index) {
          if (index == 2) ref.invalidate(gatewayStatusProvider);
          widget.shell.goBranch(
            index,
            initialLocation: index == widget.shell.currentIndex,
          );
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.bolt_outlined),
            selectedIcon: Icon(Icons.bolt_rounded),
            label: '刷题',
          ),
          NavigationDestination(
            icon: Icon(Icons.collections_bookmark_outlined),
            selectedIcon: Icon(Icons.collections_bookmark_rounded),
            label: '题库',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: '我的',
          ),
        ],
      ),
    ),
  );
}
