import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_mistake_book/core/widgets/safe_math_markdown.dart';

Widget page(String data) =>
    MaterialApp(home: Scaffold(body: SafeMathMarkdown(data)));

void main() {
  testWidgets(
    'renders Markdown and mixed calculus, physics, chemistry and English math',
    (tester) async {
      await tester.pumpWidget(
        page(r'''
## Review

Calculus: $\int_0^1 x^2\,dx$. Physics: $E=mc^2$.

$$
\frac{1}{2}mv^2
$$

**Chemistry**: $2\mathrm{H}_2+\mathrm{O}_2\to 2\mathrm{H}_2\mathrm{O}$.

English: use the past tense. Display $$a=b$$ next to text. Inline code `$literal$` stays literal.
'''),
      );
      expect(find.text('Review'), findsOneWidget);
      expect(find.textContaining('past tense'), findsOneWidget);
      expect(find.textContaining(r'$literal$'), findsOneWidget);
      expect(find.byType(Math), findsNWidgets(5));
      expect(find.byKey(const ValueKey('latex-fallback')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a malformed formula falls back without losing valid neighbors', (
    tester,
  ) async {
    await tester.pumpWidget(
      page(r'''
Before $x^2$ and $\notsupported{4}$.

$$\frac{1}{2$$

After $y=3$.
'''),
    );
    expect(find.byKey(const ValueKey('latex-fallback')), findsNWidgets(2));
    expect(find.text(r'\notsupported{4}'), findsOneWidget);
    expect(find.text(r'\frac{1}{2'), findsOneWidget);
    expect(find.textContaining('After'), findsOneWidget);
    expect(find.byType(Math), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });
}
