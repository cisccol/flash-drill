import 'package:material_ui/material_ui.dart';

import '../../app/app_theme.dart';

enum AnswerMark { unanswered, selected, correct, wrong }

class BrushAnswerGrid extends StatelessWidget {
  const BrushAnswerGrid({
    required this.count,
    required this.markAt,
    required this.favoriteAt,
    required this.onJump,
    this.current,
    super.key,
  });

  final int count;
  final AnswerMark Function(int) markAt;
  final bool Function(int) favoriteAt;
  final ValueChanged<int> onJump;
  final int? current;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final brush = BrushColors.of(context);
    return LayoutBuilder(
      builder: (_, constraints) => GridView.builder(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: constraints.maxWidth >= 380 ? 6 : 5,
          mainAxisExtent: 44,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: count,
        itemBuilder: (_, index) {
          final mark = markAt(index);
          final (ink, background, label) = switch (mark) {
            AnswerMark.unanswered => (
              colors.onSurfaceVariant,
              colors.surfaceContainer,
              '未答',
            ),
            AnswerMark.selected => (colors.primary, brush.selectedBg, '已答'),
            AnswerMark.correct => (brush.correct, brush.correctBg, '答对'),
            AnswerMark.wrong => (brush.wrong, brush.wrongBg, '答错'),
          };
          final isCurrent = current == index;
          final favorite = favoriteAt(index);
          final shape = RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
            side: BorderSide(
              color: isCurrent ? colors.primary : colors.outlineVariant,
              width: isCurrent ? 1.5 : 1,
            ),
          );
          return Semantics(
            button: true,
            selected: isCurrent,
            label: '第 ${index + 1} 题 · $label${favorite ? ' · 已收藏' : ''}',
            child: Material(
              color: background,
              shape: shape,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('answer-sheet-${index + 1}'),
                onTap: () => onJump(index),
                child: ExcludeSemantics(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Text(
                        '${index + 1}',
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (favorite)
                        Positioned(
                          right: 3,
                          top: 2,
                          child: Icon(
                            Icons.star_rounded,
                            color: brush.favorite,
                            size: 12,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
