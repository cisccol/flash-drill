import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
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
        _PreferenceSegments<ReadingSkin>(
          label: '护眼外观',
          segments: const [
            ButtonSegment(value: ReadingSkin.light, label: Text('纯白')),
            ButtonSegment(value: ReadingSkin.warm, label: Text('暖纸')),
            ButtonSegment(value: ReadingSkin.dark, label: Text('暗夜')),
          ],
          current: prefs.readingSkin,
          onChanged: (value) => update((p) => p.copyWith(readingSkin: value)),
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
