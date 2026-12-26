import 'package:material_ui/material_ui.dart';

class ScratchpadOverlay extends StatefulWidget {
  const ScratchpadOverlay({required this.onClose, super.key});

  static const canvasKey = ValueKey('scratchpad-canvas');
  final VoidCallback onClose;

  @override
  State<ScratchpadOverlay> createState() => _ScratchpadOverlayState();
}

class _ScratchpadOverlayState extends State<ScratchpadOverlay> {
  final _strokes = <_Stroke>[];
  int _ink = 0;
  _Stroke? _current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final inks = [
      (dark ? const Color(0xfff1f5f9) : const Color(0xff172133), '墨色'),
      (dark ? const Color(0xff93c5fd) : const Color(0xff2159cd), '蓝色'),
      (dark ? const Color(0xfffda4af) : const Color(0xffbc3150), '红色'),
    ];

    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          key: ScratchpadOverlay.canvasKey,
          behavior: HitTestBehavior.opaque,
          onPanDown: (details) => setState(() {
            _current = _Stroke(inks[_ink].$1, [details.localPosition]);
            _strokes.add(_current!);
          }),
          onPanUpdate: (details) =>
              setState(() => _current?.points.add(details.localPosition)),
          onPanEnd: (_) => _current = null,
          onPanCancel: () => _current = null,
          child: ColoredBox(
            color: Colors.black.withValues(alpha: dark ? 0.25 : 0.06),
            child: RepaintBoundary(
              child: CustomPaint(painter: _InkPainter(_strokes)),
            ),
          ),
        ),
        Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Material(
              color: colors.surface,
              shape: StadiumBorder(
                side: BorderSide(color: colors.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final (index, (ink, label)) in inks.indexed)
                      IconButton(
                        tooltip: label,
                        isSelected: _ink == index,
                        color: ink,
                        onPressed: () => setState(() => _ink = index),
                        icon: const Icon(Icons.circle, size: 15),
                        selectedIcon: const Icon(
                          Icons.radio_button_checked,
                          size: 20,
                        ),
                      ),
                    IconButton(
                      tooltip: '撤销',
                      icon: const Icon(Icons.undo_rounded, size: 20),
                      onPressed: _strokes.isEmpty
                          ? null
                          : () => setState(() => _strokes.removeLast()),
                    ),
                    IconButton(
                      tooltip: '清空',
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                      onPressed: _strokes.isEmpty
                          ? null
                          : () => setState(_strokes.clear),
                    ),
                    IconButton(
                      tooltip: '收起',
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Stroke {
  _Stroke(this.ink, this.points);
  final Color ink;
  final List<Offset> points;
}

class _InkPainter extends CustomPainter {
  _InkPainter(this.strokes);
  final List<_Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    for (final stroke in strokes) {
      final points = stroke.points;
      final paint = Paint()
        ..color = stroke.ink
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      if (points.length == 1) {
        canvas.drawCircle(points.first, 1.3, paint);
        continue;
      }
      paint.style = PaintingStyle.stroke;
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < points.length - 1; i++) {
        final point = points[i];
        final midpoint = Offset.lerp(point, points[i + 1], 0.5)!;
        path.quadraticBezierTo(point.dx, point.dy, midpoint.dx, midpoint.dy);
      }
      path.lineTo(points.last.dx, points.last.dy);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _InkPainter oldDelegate) => true;
}
