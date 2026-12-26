import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/layout.dart';
import '../../core/network/gateway_client.dart';
import '../../core/network/gateway_settings.dart';
import '../../core/network/local_demo_gateway.dart';
import '../../core/widgets/study_badges.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  bool _busy = true;
  bool _testingGateway = false;
  bool _backingUp = false;
  String? _feedback;
  String? _backupFeedback;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final saved = await ref.read(gatewaySettingsProvider).load();
      if (!mounted) return;
      _url.text = saved.url;
      _token.text = saved.token;
    } on Exception {
      if (mounted) _feedback = '无法读取已保存的网关设置。';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final uri = Uri.tryParse(_url.text.trim());
    if (uri == null || !GatewayClient.isGatewayUri(uri)) {
      setState(() => _feedback = '请输入完整的 HTTP 或 HTTPS 地址。');
      return;
    }
    final store = ref.read(gatewaySettingsProvider);
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      await store.save(
        GatewaySettings(url: uri.toString(), token: _token.text.trim()),
      );
      if (mounted) setState(() => _feedback = '网关设置已保存。');
    } on UnsupportedError {
      if (mounted) setState(() => _feedback = '请通过 HTTPS 打开应用后保存网关设置。');
    } on Exception {
      if (mounted) setState(() => _feedback = '无法保存网关设置。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _testConnection() async {
    setState(() {
      _testingGateway = true;
      _feedback = null;
    });
    try {
      final uri = Uri.tryParse(_url.text.trim());
      GatewayClient? client;
      if (uri != null && GatewayClient.isGatewayUri(uri)) {
        client = GatewayClient(
          baseUri: uri,
          appToken: _token.text.trim(),
          deviceId: 'settings-health-check',
        );
      } else {
        client = await resolveGatewayClient(ref);
      }
      if (client == null) {
        if (mounted) setState(() => _feedback = '请先填写合法的网关地址。');
        return;
      }
      if (kIsWeb && client is LocalDemoGatewayClient) {
        if (mounted) setState(() => _feedback = '内置离线演示模式可用。');
        return;
      }
      final health = await client.health();
      if (mounted) {
        setState(() => _feedback = '连接成功！网关状态：${health.status}（可正常使用 AI 功能）');
      }
    } on GatewayException catch (e) {
      if (mounted) setState(() => _feedback = '连接失败：${e.message}');
    } on Object catch (e) {
      if (mounted) setState(() => _feedback = '连接失败：$e');
    } finally {
      if (mounted) setState(() => _testingGateway = false);
    }
  }

  Future<void> _exportBackup() async {
    setState(() {
      _backingUp = true;
      _backupFeedback = null;
    });
    try {
      final (bytes, summary) = await ref
          .read(backupServiceProvider)
          .exportZip();
      final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final exported = await ref
          .read(fileExportServiceProvider)
          .exportBytes(
            fileName: 'mistake_book_backup_$stamp.zip',
            bytes: bytes,
            mimeType: 'application/zip',
          );
      if (!mounted) return;
      setState(
        () => _backupFeedback =
            '备份成功（${summary.mistakeCount} 道错题、${summary.materialCount} 门课程、${summary.mediaCount} 张图片）。${exported.locationLabel}',
      );
    } on Object catch (e) {
      if (mounted) setState(() => _backupFeedback = '导出备份失败：$e');
    } finally {
      if (mounted) setState(() => _backingUp = false);
    }
  }

  Future<void> _restoreBackup() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    if (file == null) return;
    final bytes = await file.xFile.readAsBytes();
    if (bytes.isEmpty || !mounted) return;

    final confirmed = await showStudyConfirmDialog(
      context,
      title: '确认从备份包恢复数据？',
      message: '恢复操作将用所选 ZIP 备份覆盖当前本地错题、课程清单和图片，建议先导出一份当前备份。',
      confirmLabel: '确认恢复',
      destructive: true,
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _backingUp = true;
      _backupFeedback = null;
    });
    try {
      final summary = await ref.read(backupServiceProvider).restoreZip(bytes);
      if (!mounted) return;
      setState(
        () => _backupFeedback =
            '恢复成功！已还原 ${summary.mistakeCount} 道错题、${summary.materialCount} 门课程、${summary.questionCount} 道题库题目与 ${summary.mediaCount} 张图片。',
      );
    } on Object catch (e) {
      if (mounted) setState(() => _backupFeedback = '恢复备份失败：$e');
    } finally {
      if (mounted) setState(() => _backingUp = false);
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('设置与本地备份')),
      body: StudyList(
        children: [
          if (kIsWeb) ...[
            Card(
              color: theme.colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '添加到苹果手机主屏幕',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.onSecondaryContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '用 iPhone Safari 打开本页面 → 点底部分享按钮 → 选择「添加到主屏幕」，'
                      '即可像原生 App 一样全屏离线使用（数据存在本机）。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSecondaryContainer,
                        height: 1.5,
                      ),
                    ),
                    if (Uri.base.scheme == 'http' &&
                        !isLocalPreviewHost(Uri.base.host)) ...[
                      const SizedBox(height: 6),
                      Text(
                        '局域网 HTTP 地址可联网预览，离线启动需通过 HTTPS 首次加载。',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'AI 网关配置',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '所有 AI 模型密钥均安全保存在网关服务器端，客户端不存放上游 API Key。未配置网关时，手机体验版默认使用内置离线演示模式；填入真实 AI 网关地址和口令后即刻无缝切换为真 AI。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _url,
                    enabled: !_busy,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: '网关地址',
                      hintText: 'http://127.0.0.1:8000 或你的 HTTPS 域名',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _token,
                    enabled: !_busy,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: '访问口令',
                      hintText: 'local-smart-mistake-demo',
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton(
                        onPressed: _busy ? null : _save,
                        child: const Text('保存设置'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _busy || _testingGateway
                            ? null
                            : _testConnection,
                        icon: _testingGateway
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.wifi_tethering_rounded, size: 18),
                        label: const Text('测试连接'),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _url.text = 'http://127.0.0.1:8000';
                                _token.text = 'local-smart-mistake-demo';
                              }),
                        child: const Text('填入本地演示网关'),
                      ),
                    ],
                  ),
                  if (_feedback case final message?)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        message,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.secondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '本地数据备份与恢复（ZIP）',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '你的错题、课程知识点、刷题进度与图片均保存在本机。换手机或清理前可一键导出完整 ZIP 备份包。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        onPressed: _backingUp ? null : _exportBackup,
                        icon: const Icon(Icons.archive_outlined),
                        label: const Text('导出 ZIP 备份包'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _backingUp ? null : _restoreBackup,
                        icon: const Icon(Icons.restore_outlined),
                        label: const Text('从 ZIP 恢复'),
                      ),
                    ],
                  ),
                  if (_backupFeedback case final msg?)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        msg,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.secondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '体验示例与题库管理',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => context.push('/bank'),
                        icon: const Icon(Icons.inventory_2_outlined),
                        label: const Text('题库管理与导入'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () async {
                          final added = await ref
                              .read(sampleDataSeederProvider)
                              .seedDemoData();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                added > 0
                                    ? '已加载多学科体验示例数据！'
                                    : '体验示例数据已在本地，无需重复加载。',
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.auto_awesome_outlined),
                        label: const Text('加载体验示例数据'),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final ok = await showStudyConfirmDialog(
                            context,
                            title: '清空全部本地学习数据？',
                            message: '该操作会删除本地分类、错题、课程清单、题库和复习记录，且不可撤销。',
                            confirmLabel: '确认清空',
                            destructive: true,
                          );
                          if (!ok) return;
                          await ref
                              .read(sampleDataSeederProvider)
                              .clearAllData();
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('已清空本地数据')),
                          );
                        },
                        icon: const Icon(Icons.delete_sweep_outlined),
                        label: const Text('清空本地数据'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
