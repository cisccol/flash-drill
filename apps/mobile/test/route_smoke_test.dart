import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:smart_mistake_book/features/brush/brush_home_page.dart';
import 'package:smart_mistake_book/features/brush/brush_session_page.dart';
import 'package:smart_mistake_book/features/decks/deck_detail_page.dart';
import 'package:smart_mistake_book/features/decks/decks_page.dart';
import 'package:smart_mistake_book/features/decks/favorites_page.dart';
import 'package:smart_mistake_book/features/decks/import_deck_page.dart';
import 'package:smart_mistake_book/features/decks/wrong_book_page.dart';
import 'package:smart_mistake_book/features/me/me_page.dart';
import 'package:smart_mistake_book/features/settings/settings_page.dart';

import 'support/brush_app.dart';

void main() {
  brushWidgetTest(
    'root pushes return to each of the three preserved branches',
    (app, tester) async {
      await app.launch();
      expect(find.byType(BrushHomePage), findsOneWidget);
      await app.text('顺序刷题');
      expect(find.byType(BrushSessionPage), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      await app.tap(find.byType(BackButton));
      await app.text('错题本');
      expect(find.byType(WrongBookPage), findsOneWidget);
      await app.tap(find.byType(BackButton));
      await app.text('我的收藏');
      expect(find.byType(FavoritesPage), findsOneWidget);
      await app.tap(find.byType(BackButton));

      await app.tap(app.tab('题库'));
      await app.text('体验题库 · 数学与通识精选');
      expect(find.byType(DeckDetailPage), findsOneWidget);
      await app.text('开始刷这套题');
      expect(find.byType(BrushSessionPage), findsOneWidget);
      await app.tap(find.byType(BackButton));
      expect(find.byType(DeckDetailPage), findsOneWidget);
      await app.tap(find.byTooltip('导入更多题目'));
      expect(find.byType(ImportDeckPage), findsOneWidget);
      expect(find.text('导入更多题目'), findsOneWidget);
      await app.tap(find.byType(BackButton));
      await app.tap(find.byType(BackButton));
      expect(find.byType(DecksPage), findsOneWidget);

      await app.tap(app.tab('我的'));
      await app.text('AI 模型接入（导入 API Key）');
      expect(find.byType(SettingsPage), findsOneWidget);
      await app.tap(find.byType(BackButton));
      expect(find.byType(MePage), findsOneWidget);
    },
  );
}
