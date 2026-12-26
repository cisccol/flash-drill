import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_providers.dart';
import '../../core/database/deck_repository.dart';
import '../../core/network/ai_provider_presets.dart';
import '../../core/network/gateway_settings.dart';
import '../brush/brush_preferences.dart';
import '../brush/brush_ui.dart';

class MePage extends ConsumerStatefulWidget {
  const MePage({super.key});

  @override
  ConsumerState<MePage> createState() => _MePageState();
}

class _MePageState extends ConsumerState<MePage> {
  bool _restoring = false;

  Future<void> _settings() async {
    await context.push('/settings');
    if (mounted) ref.invalidate(gatewayStatusProvider);
  }

  Future<void> _restoreStarter() async {
    setState(() => _restoring = true);
    try {
      final deck = await ref.read(sampleDeckSeederProvider).seedStarterDeck();
      if (!mounted) return;
      await ref
          .read(studyPrefsProvider.notifier)
          .updatePrefs((prefs) => prefs.copyWith(activeDeckId: deck.id));
      if (mounted) brushMessage(context, '已恢复体验题库（16 题）');
    } catch (_) {
      if (mounted) brushMessage(context, '恢复体验题库失败，请重试。');
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stats = ref.watch(overallBrushStatsProvider);
    final gatewayStatus = ref
        .watch(gatewayStatusProvider)
        .when(
          loading: () => '正在读取接入设置…',
          error: (_, _) => '暂时无法读取配置',
          data: (settings) =>
              settings.mode == AiConnectionMode.directApi &&
                  settings.hasDirectCredentials
              ? AiProviderPreset.byId(settings.providerId).name
              : '未配置（点击粘贴 API Key）',
        );
    return Scaffold(
      appBar: AppBar(title: const Text('我的')),
      body: BrushWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
          children: [
            _StatsCard(stats: stats.value),
            const SizedBox(height: 14),
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                leading: Icon(
                  Icons.key_rounded,
                  color: theme.colorScheme.primary,
                ),
                title: const Text('AI 模型接入（导入 API Key）'),
                subtitle: Text(gatewayStatus),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _settings,
              ),
            ),
            const SizedBox(height: 14),
            BrushCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('刷题偏好', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  const BrushPreferences(),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
                    child: Text('数据与体验', style: theme.textTheme.titleMedium),
                  ),
                  ListTile(
                    leading: const Icon(Icons.archive_outlined),
                    title: const Text('导出 / 恢复本地 ZIP 备份'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: _settings,
                  ),
                  ListTile(
                    leading: const Icon(Icons.restart_alt_rounded),
                    title: const Text('恢复体验题库（16 题）'),
                    enabled: !_restoring,
                    onTap: _restoring ? null : _restoreStarter,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({this.stats});
  final OverallBrushStats? stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final answered = stats?.totalAnswered ?? 0;
    final counts = stats?.last7DaysCounts ?? List.filled(7, 0);
    final peak = counts.fold(1, math.max);
    return BrushCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _stat(theme, '累计刷题', '$answered'),
              _stat(
                theme,
                '总正确率',
                answered == 0 ? '--' : '${(stats!.accuracy * 100).round()}%',
              ),
              _stat(theme, '连续天数', '${stats?.streakDays ?? 0}'),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            '近 7 天',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 5),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (day, count) in counts.indexed)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Tooltip(
                      message: day == counts.length - 1
                          ? '今天 · $count 题'
                          : '${counts.length - 1 - day} 天前 · $count 题',
                      child: Container(
                        height: 4 + 28 * count / peak,
                        decoration: BoxDecoration(
                          color: count == 0
                              ? colors.outlineVariant
                              : colors.primary,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(ThemeData theme, String label, String value) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: theme.textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}
