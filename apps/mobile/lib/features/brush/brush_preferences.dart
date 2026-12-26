import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../app/app_theme.dart';
import '../../core/storage/study_prefs.dart';
import 'brush_ui.dart';

class BrushPreferences extends ConsumerWidget {
  const BrushPreferences({this.session = false, super.key});
  final bool session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(studyPrefsProvider).value ?? const StudyPrefs();
    final fontSize = switch (prefs.fontScale) {
      < 0.95 => 0.9,
      > 1.1 => 1.2,
      _ => 1.0,
    };
    Future<void> update(StudyPrefs Function(StudyPrefs) change) async {
      try {
        await ref.read(studyPrefsProvider.notifier).updatePrefs(change);
      } catch (_) {
        if (context.mounted) brushMessage(context, '偏好保存失败，请重试。');
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!session) ...[
          _autoAdvance(prefs, update),
          _PreferenceSegments<int>(
            label: '错题斩题条件',
            segments: const [
              ButtonSegment(value: 1, label: Text('答对 1 次')),
              ButtonSegment(value: 2, label: Text('连续 2 次')),
            ],
            current: prefs.slayThreshold,
            onChanged: (value) =>
                update((p) => p.copyWith(slayThreshold: value)),
          ),
          const SizedBox(height: 12),
        ],
        _SkinSelector(
          current: prefs.readingSkin,
          onChanged: (skin) => update((p) => p.copyWith(readingSkin: skin)),
        ),
        const SizedBox(height: 12),
        _PreferenceSegments<double>(
          label: session ? '字号' : '刷题字号',
          segments: const [
            ButtonSegment(value: 0.9, label: Text('小')),
            ButtonSegment(value: 1.0, label: Text('标准')),
            ButtonSegment(value: 1.2, label: Text('大')),
          ],
          current: fontSize,
          onChanged: (value) => update((p) => p.copyWith(fontScale: value)),
        ),
        if (session) _autoAdvance(prefs, update),
      ],
    );
  }

  Widget _autoAdvance(
    StudyPrefs prefs,
    void Function(StudyPrefs Function(StudyPrefs)) update,
  ) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(session ? '答对自动下一题' : '答对自动滑下一题'),
    value: prefs.autoAdvanceOnCorrect,
    onChanged: (value) =>
        update((p) => p.copyWith(autoAdvanceOnCorrect: value)),
  );
}

class _SkinSelector extends StatelessWidget {
  const _SkinSelector({required this.current, required this.onChanged});

  final ReadingSkin current;
  final ValueChanged<ReadingSkin> onChanged;

  static const _labels = {
    ReadingSkin.apple: '清透苹果白',
    ReadingSkin.paper: '温润纸感',
    ReadingSkin.midnight: '静谧暗夜',
    ReadingSkin.mint: '森系薄荷',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('护眼外观', style: theme.textTheme.labelLarge),
        const SizedBox(height: 5),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 240 ? 2 : 1;
            return Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final skin in ReadingSkin.values)
                  SizedBox(
                    width: (constraints.maxWidth - 8 * (columns - 1)) / columns,
                    child: ChoiceChip(
                      label: Text(
                        _labels[skin]!,
                        overflow: TextOverflow.ellipsis,
                      ),
                      avatar: _SkinSwatch(skin: skin),
                      showCheckmark: false,
                      selected: current == skin,
                      onSelected: (_) => onChanged(skin),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _SkinSwatch extends StatelessWidget {
  const _SkinSwatch({required this.skin});
  final ReadingSkin skin;

  @override
  Widget build(BuildContext context) {
    final preview = AppTheme.forSkin(skin);
    final brush = preview.extension<BrushColors>()!;
    return Container(
      width: 19,
      height: 19,
      decoration: BoxDecoration(
        gradient: brush.heroGradient,
        border: Border.all(color: brush.heroBorder, width: 1.5),
        borderRadius: BorderRadius.circular(6),
      ),
      alignment: Alignment.bottomRight,
      child: Container(
        width: 7,
        height: 7,
        margin: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          color: preview.colorScheme.primary,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _PreferenceSegments<T> extends StatelessWidget {
  const _PreferenceSegments({
    required this.label,
    required this.segments,
    required this.current,
    required this.onChanged,
  });

  final String label;
  final List<ButtonSegment<T>> segments;
  final T current;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 5),
      SegmentedButton<T>(
        expandedInsets: EdgeInsets.zero,
        segments: segments,
        selected: {current},
        showSelectedIcon: false,
        onSelectionChanged: (selection) => onChanged(selection.single),
      ),
    ],
  );
}
