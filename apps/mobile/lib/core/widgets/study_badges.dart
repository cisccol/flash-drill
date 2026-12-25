import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../models/study_labels.dart';
import '../storage/media_store.dart';

class StudyPill extends StatelessWidget {
  const StudyPill({
    required this.label,
    this.background,
    this.foreground,
    this.icon,
    super.key,
  });

  final String label;
  final Color? background;
  final Color? foreground;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = background ?? scheme.surfaceContainerHighest;
    final fg = foreground ?? scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class MasteryBadge extends StatelessWidget {
  const MasteryBadge({required this.score, super.key});
  final int score;

  @override
  Widget build(BuildContext context) {
    final color = StudyLabels.masteryColor(context, score);
    return StudyPill(
      label: '${StudyLabels.masteryLabel(score)} $score%',
      background: color.withValues(alpha: 0.12),
      foreground: color,
    );
  }
}

class ExamWeightBadge extends StatelessWidget {
  const ExamWeightBadge({required this.weight, super.key});
  final int weight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = switch (weight) {
      >= 3 => (const Color(0xfffde8ed), const Color(0xffa44359)),
      2 => (const Color(0xfffff2dc), const Color(0xff996417)),
      _ => (scheme.secondaryContainer, scheme.onSecondaryContainer),
    };
    return StudyPill(
      label: StudyLabels.examWeightLabel(weight),
      background: bg,
      foreground: fg,
      icon: weight >= 3 ? Icons.local_fire_department_rounded : null,
    );
  }
}

class StoredImagePreview extends StatelessWidget {
  const StoredImagePreview({
    required this.mediaStore,
    required this.relativePath,
    this.label,
    this.maxHeight = 220,
    super.key,
  });

  final MediaStore mediaStore;
  final String relativePath;
  final String? label;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: mediaStore.readBytes(relativePath),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (label != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  label!,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
            ),
          ],
        );
      },
    );
  }
}

Future<bool> showStudyConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确定',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error,
                )
              : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}
