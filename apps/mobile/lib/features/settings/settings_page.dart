import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_providers.dart';
import '../../app/layout.dart';
import '../../core/network/gateway_client.dart';
import '../../core/network/gateway_settings.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  final _url = TextEditingController();
  final _token = TextEditingController();
  bool _busy = true;
  String? _feedback;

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
    } on Exception {
      if (mounted) setState(() => _feedback = '无法保存网关设置。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('设置')),
    body: StudyList(
      children: [
        Text('AI 网关', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 14),
        TextField(
          controller: _url,
          enabled: !_busy,
          keyboardType: TextInputType.url,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: '网关地址',
            hintText: 'https://',
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _token,
          enabled: !_busy,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: const InputDecoration(labelText: '访问口令'),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: const Text('保存设置'),
        ),
        if (_feedback case final message?)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(message),
          ),
      ],
    ),
  );
}
