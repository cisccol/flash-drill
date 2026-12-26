import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_providers.dart';
import '../../app/layout.dart';
import '../../core/network/ai_provider_presets.dart';
import '../../core/network/gateway_client.dart';
import '../../core/network/gateway_settings.dart';
import '../../core/widgets/study_badges.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _prompt = TextEditingController();
  final _url = TextEditingController();
  final _token = TextEditingController();
  final _apiKey = TextEditingController();
  final _baseUrl = TextEditingController();
  final _textModel = TextEditingController();
  final _visionModel = TextEditingController();
  GatewaySettings _saved = const GatewaySettings();
  AiConnectionMode _mode = AiConnectionMode.demo;
  String _providerId = kAiProviderPresets.first.id;
  bool _showApiKey = false;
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

  bool get _editingLocked => _busy || _testingGateway;

  String get _activeConnection => switch (_saved.mode) {
    AiConnectionMode.demo =>
      !_saved.hasExplicitMode && kIsWeb && isLocalPreviewHost(Uri.base.host)
          ? '本地演示网关'
          : '离线演示',
    AiConnectionMode.directApi => AiProviderPreset.byId(_saved.providerId).name,
    AiConnectionMode.gateway => '自建网关',
  };

  Future<void> _load() async {
    try {
      final saved = await ref.read(gatewaySettingsProvider).load();
      if (!mounted) return;
      _saved = saved;
      _mode = saved.mode;
      _prompt.text = saved.customExplainPrompt;
      _url.text = saved.url;
      _token.text = saved.token;
      _setDirectFields(saved);
    } on Object {
      if (mounted) _feedback = '无法读取已保存的 AI 接入设置。';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _setDirectFields(GatewaySettings settings) {
    _providerId = settings.providerId;
    _apiKey.text = settings.directApiKey;
    _baseUrl.text = settings.directBaseUrl;
    _visionModel.text = settings.directVisionModel;
    _textModel.text = settings.directTextModel;
    _showApiKey = false;
  }

  Future<void> _selectProvider(String? id) async {
    if (id == null || id == _providerId) return;
    final store = ref.read(gatewaySettingsProvider);
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final provider = await store.load(directProviderId: id);
      if (mounted) _setDirectFields(provider);
    } on Object {
      if (mounted) _feedback = '无法读取该平台已保存的设置。';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  GatewaySettings get _draft => GatewaySettings(
    mode: _mode,
    customExplainPrompt: _prompt.text.trim(),
    hasExplicitMode: true,
    url: _url.text.trim(),
    token: _token.text.trim(),
    providerId: _providerId,
    directBaseUrl: _baseUrl.text.trim(),
    directTextModel: _textModel.text.trim(),
    directVisionModel: _visionModel.text.trim(),
    directApiKey: _apiKey.text.trim(),
  );

  String? _validationMessage(GatewaySettings settings) {
    switch (settings.mode) {
      case AiConnectionMode.demo:
        return null;
      case AiConnectionMode.gateway:
        return settings.gatewayUri == null ? '请输入完整的 HTTP 或 HTTPS 网关地址。' : null;
      case AiConnectionMode.directApi:
        if (settings.directApiKey.isEmpty) return '请先填写 API Key。';
        if (settings.directUri == null) {
          return '请在高级模型设置中填写有效的 HTTP 或 HTTPS 接口地址。';
        }
        if (!settings.hasDirectCredentials) return '请在高级模型设置中至少填写一个模型名。';
        return null;
    }
  }

  Future<void> _save() async {
    final settings = _draft;
    if (_validationMessage(settings) case final message?) {
      setState(() => _feedback = message);
      return;
    }
    final store = ref.read(gatewaySettingsProvider);
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      await store.save(settings);
      if (mounted) {
        setState(() {
          _saved = settings;
          _feedback = switch (settings.mode) {
            AiConnectionMode.demo => '已启用离线演示。',
            AiConnectionMode.directApi => '已保存并启用当前大模型。',
            AiConnectionMode.gateway => '网关设置已保存。',
          };
        });
      }
    } on UnsupportedError {
      if (mounted) setState(() => _feedback = '请通过 HTTPS 打开应用后保存接入设置。');
    } on Object {
      if (mounted) setState(() => _feedback = '无法保存 AI 接入设置。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePrompt() async {
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      await ref.read(gatewaySettingsProvider).saveExplainPrompt(_prompt.text);
      if (mounted) {
        _feedback = _prompt.text.trim().isEmpty ? '已恢复默认解析提示词。' : '解析提示词已保存。';
      }
    } catch (_) {
      if (mounted) _feedback = '无法保存解析提示词。';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _testConnection() async {
    final settings = _draft;
    if (_validationMessage(settings) case final message?) {
      setState(() => _feedback = message);
      return;
    }
    final store = ref.read(gatewaySettingsProvider);
    setState(() {
      _testingGateway = true;
      _feedback = null;
    });
    try {
      final client =
          await store.client(settings: settings) ??
          (throw settings.mode == AiConnectionMode.directApi
              ? missingDirectSettings
              : missingGatewaySettings);
      final health = await client.health();
      if (mounted) {
        setState(
          () => _feedback = health.provider != null
              ? '连接成功！${health.provider}'
              : '连接成功！网关状态：${health.status}',
        );
      }
    } on GatewayException catch (e) {
      if (mounted) setState(() => _feedback = '连接失败：${e.message}');
    } on Object {
      if (mounted) setState(() => _feedback = '连接失败，请检查网络和接入设置。');
    } finally {
      if (mounted) setState(() => _testingGateway = false);
    }
  }

  Widget _connectionCard(ThemeData theme) {
    final caption = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'AI 模型接入',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<AiConnectionMode>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              segments: const [
                ButtonSegment(
                  value: AiConnectionMode.demo,
                  label: Text('离线演示'),
                ),
                ButtonSegment(
                  value: AiConnectionMode.directApi,
                  label: Text('直连大模型'),
                ),
                ButtonSegment(
                  value: AiConnectionMode.gateway,
                  label: Text('自建网关'),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: _editingLocked
                  ? null
                  : (selection) {
                      setState(() {
                        _mode = selection.single;
                        _showApiKey = false;
                        _feedback = null;
                      });
                    },
            ),
            const SizedBox(height: 8),
            Text('当前接入：$_activeConnection', style: caption),
            const SizedBox(height: 14),
            switch (_mode) {
              AiConnectionMode.demo => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('使用内置示例体验 AI 功能，无需联网或填写密钥。', style: caption),
                  if (_saved.mode != AiConnectionMode.demo ||
                      !_saved.hasExplicitMode)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: FilledButton(
                        onPressed: _editingLocked ? null : _save,
                        child: const Text('启用离线演示'),
                      ),
                    ),
                ],
              ),
              AiConnectionMode.directApi => _directFields(caption),
              AiConnectionMode.gateway => _gatewayFields(),
            },
            const Divider(height: 28),
            TextField(
              controller: _prompt,
              enabled: !_editingLocked,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: '自定义解析提示词（可选）',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                hintText: '留空使用内置极简解析（120 字内直击考点与关键步骤）；例如：用两句大白话讲清为什么选这个答案',
                hintMaxLines: 4,
              ),
            ),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: _editingLocked ? null : _prompt.clear,
                  child: const Text('恢复默认'),
                ),
                TextButton(
                  onPressed: _editingLocked ? null : _savePrompt,
                  child: const Text('仅保存提示词'),
                ),
              ],
            ),
            Text('留空即用内置极简模板', style: caption),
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
    );
  }

  Widget _directFields(TextStyle? caption) {
    final preset = AiProviderPreset.byId(_providerId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey('provider:$_providerId'),
          initialValue: _providerId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '模型平台'),
          items: [
            for (final provider in kAiProviderPresets)
              DropdownMenuItem(
                value: provider.id,
                child: Text(provider.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: _editingLocked ? null : _selectProvider,
        ),
        const SizedBox(height: 6),
        Text(preset.note, style: caption),
        const SizedBox(height: 12),
        TextField(
          controller: _apiKey,
          enabled: !_editingLocked,
          obscureText: !_showApiKey,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'API Key',
            hintText: preset.apiKeyHint,
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_apiKey.text.isNotEmpty)
                  IconButton(
                    tooltip: '清空 API Key',
                    onPressed: _editingLocked
                        ? null
                        : () => setState(_apiKey.clear),
                    icon: const Icon(Icons.clear),
                  ),
                IconButton(
                  tooltip: _showApiKey ? '隐藏 API Key' : '显示 API Key',
                  onPressed: _editingLocked
                      ? null
                      : () => setState(() => _showApiKey = !_showApiKey),
                  icon: Icon(
                    _showApiKey
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        ExpansionTile(
          key: ValueKey('advanced:$_providerId'),
          initiallyExpanded: preset.isCustom,
          tilePadding: EdgeInsets.zero,
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          title: const Text('高级模型设置（接口地址 / 模型名）'),
          children: [
            _directField(
              _baseUrl,
              '接口地址（Base URL）',
              keyboardType: TextInputType.url,
            ),
            _directField(_visionModel, '识图模型（拍照录题 / 图片大纲）'),
            _directField(_textModel, '文本模型（同类出题 / 期末自测）'),
            TextButton(
              onPressed: _editingLocked
                  ? null
                  : () {
                      _baseUrl.text = preset.baseUrl;
                      _visionModel.text = preset.defaultVisionModel;
                      _textModel.text = preset.defaultTextModel;
                    },
              child: const Text('恢复默认模型'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton(
              onPressed: _editingLocked ? null : _save,
              child: const Text('保存并启用'),
            ),
            _testButton('测试 API Key 连接'),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'API Key 仅加密保存在本机，不会上传到其他服务器，也不会写入 ZIP 备份包。'
          '发起 AI 请求时，密钥和相关学习内容会发送到你选择的接口。',
          style: caption,
        ),
      ],
    );
  }

  Widget _directField(
    TextEditingController controller,
    String label, {
    TextInputType? keyboardType,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: controller,
      enabled: !_editingLocked,
      keyboardType: keyboardType,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(labelText: label),
    ),
  );

  Widget _gatewayFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextField(
        controller: _url,
        enabled: !_editingLocked,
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
        enabled: !_editingLocked,
        obscureText: true,
        enableSuggestions: false,
        autocorrect: false,
        enableIMEPersonalizedLearning: false,
        decoration: const InputDecoration(labelText: '访问口令'),
      ),
      const SizedBox(height: 14),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          FilledButton(
            onPressed: _editingLocked ? null : _save,
            child: const Text('保存设置'),
          ),
          _testButton('测试连接'),
          TextButton(
            onPressed: _editingLocked
                ? null
                : () {
                    _url.text = 'http://127.0.0.1:8000';
                    _token.text = 'local-smart-mistake-demo';
                  },
            child: const Text('填入本地演示网关'),
          ),
        ],
      ),
    ],
  );

  Widget _testButton(String label) => FilledButton.tonalIcon(
    onPressed: _editingLocked ? null : _testConnection,
    icon: _testingGateway
        ? const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : const Icon(Icons.wifi_tethering_rounded, size: 18),
    label: Text(label),
  );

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
    _prompt.dispose();
    _url.dispose();
    _token.dispose();
    _apiKey.dispose();
    _baseUrl.dispose();
    _textModel.dispose();
    _visionModel.dispose();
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
          _connectionCard(theme),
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
