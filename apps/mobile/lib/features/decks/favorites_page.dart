import 'package:material_ui/material_ui.dart';

import 'deck_review_page.dart';

class FavoritesPage extends StatelessWidget {
  const FavoritesPage({this.deckId, super.key});
  final String? deckId;

  @override
  Widget build(BuildContext context) =>
      DeckReviewPage(deckId: deckId, wrongBook: false);
}
