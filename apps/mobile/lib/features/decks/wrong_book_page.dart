import 'package:material_ui/material_ui.dart';

import 'deck_review_page.dart';

class WrongBookPage extends StatelessWidget {
  const WrongBookPage({this.deckId, super.key});
  final String? deckId;

  @override
  Widget build(BuildContext context) =>
      DeckReviewPage(deckId: deckId, wrongBook: true);
}
