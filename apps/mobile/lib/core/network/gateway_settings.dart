import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'ai_provider_presets.dart';
import 'direct_openai_gateway.dart';
import 'gateway_client.dart';

enum AiConnectionMode { demo, directApi, gateway }

const missingDirectSettings = GatewayException(
  code: 'missing_api_key',
  message: '请先在「设置 → AI 模型接入」中填写并保存 API Key。',
);

const missingGatewaySettings = GatewayException(
  code: 'invalid_gateway_url',
  message: '请先在「设置 → AI 模型接入」中填写并保存有效的网关地址。',
);

class GatewaySettings {
  const GatewaySettings({
    this.mode = AiConnectionMode.demo,
    this.hasExplicitMode = false,
    this.url = '',
    this.token = '',
    this.providerId = 'aliyun_bailian',
    this.directBaseUrl = '',
    this.directTextModel = '',
    this.directVisionModel = '',
    this.directApiKey = '',
    this.customExplainPrompt = '',
  });

  final AiConnectionMode mode;
  final bool hasExplicitMode;
  final String url;
  final String token;
  final String providerId;
  final String directBaseUrl;
  final String directTextModel;
  final String directVisionModel;
  final String directApiKey;
  final String customExplainPrompt;

  Uri? get gatewayUri => _httpUri(url);
  Uri? get directUri => _httpUri(directBaseUrl);

  bool get hasDirectCredentials =>
      directApiKey.trim().isNotEmpty &&
      directUri != null &&
      (directTextModel.trim().isNotEmpty ||
          directVisionModel.trim().isNotEmpty);

  static Uri? _httpUri(String url) {
    final uri = Uri.tryParse(url.trim());
    return uri != null && GatewayClient.isGatewayUri(uri) ? uri : null;
  }
}

abstract interface class GatewaySettingsStore {
  Future<GatewaySettings> load({String? directProviderId});
  Future<void> save(GatewaySettings settings);
  Future<void> saveExplainPrompt(String prompt);
  Future<GatewayClient?> client({GatewaySettings? settings});
}

class PluginGatewaySettingsStore implements GatewaySettingsStore {
  PluginGatewaySettingsStore({
    SharedPreferencesAsync? preferences,
    FlutterSecureStorage? secureStorage,
  }) : _preferences = preferences ?? SharedPreferencesAsync(),
       _secure = secureStorage ?? const FlutterSecureStorage();

  static const _promptKey = 'ai_explain_prompt';
  static const _modeKey = 'ai_connection_mode';
  static const _providerKey = 'direct_provider_id';
  static const _gatewayUrlKey = 'gateway_url';
  static const _gatewayTokenKey = 'gateway_app_token';

  final SharedPreferencesAsync _preferences;
  final FlutterSecureStorage _secure;
  Future<String>? _device;

  @override
  Future<GatewaySettings> load({String? directProviderId}) async {
    final savedMode = await _preferences.getString(_modeKey);
    final url = await _preferences.getString(_gatewayUrlKey) ?? '';
    final mode =
        AiConnectionMode.values.asNameMap()[savedMode] ??
        (GatewaySettings._httpUri(url) == null
            ? AiConnectionMode.demo
            : AiConnectionMode.gateway);
    final provider = AiProviderPreset.byId(
      directProviderId ?? await _preferences.getString(_providerKey) ?? '',
    );

    return GatewaySettings(
      mode: mode,
      customExplainPrompt: await _preferences.getString(_promptKey) ?? '',
      hasExplicitMode: savedMode != null,
      url: url,
      token: await _readCredential(_gatewayTokenKey),
      providerId: provider.id,
      directBaseUrl:
          await _preferences.getString('direct_base_url_${provider.id}') ??
          provider.baseUrl,
      directTextModel:
          await _preferences.getString('direct_text_model_${provider.id}') ??
          provider.defaultTextModel,
      directVisionModel:
          await _preferences.getString('direct_vision_model_${provider.id}') ??
          provider.defaultVisionModel,
      directApiKey: await loadApiKeyForProvider(provider.id),
    );
  }

  Future<String> loadApiKeyForProvider(String providerId) =>
      _readCredential('direct_api_key_$providerId');

  Future<String> _readCredential(String key) async {
    try {
      return await _secure.read(key: key) ?? '';
    } on UnsupportedError {
      // The web secure store requires a secure context. Demo still works on HTTP.
      return '';
    } on Exception {
      throw const GatewayException(
        code: 'secure_storage_error',
        message: '无法读取本机加密保存的 AI 接入凭据，请检查设备设置。',
      );
    }
  }

  @override
  Future<void> save(GatewaySettings settings) async {
    switch (settings.mode) {
      case AiConnectionMode.demo:
        break;
      case AiConnectionMode.directApi:
        final id = AiProviderPreset.byId(settings.providerId).id;
        await _secure.write(
          key: 'direct_api_key_$id',
          value: settings.directApiKey.trim(),
        );
        await _preferences.setString(
          'direct_base_url_$id',
          settings.directBaseUrl.trim(),
        );
        await _preferences.setString(
          'direct_text_model_$id',
          settings.directTextModel.trim(),
        );
        await _preferences.setString(
          'direct_vision_model_$id',
          settings.directVisionModel.trim(),
        );
        await _preferences.setString(_providerKey, id);
      case AiConnectionMode.gateway:
        await _secure.write(
          key: _gatewayTokenKey,
          value: settings.token.trim(),
        );
        await _preferences.setString(_gatewayUrlKey, settings.url.trim());
    }
    await saveExplainPrompt(settings.customExplainPrompt);
    await _preferences.setString(_modeKey, settings.mode.name);
  }

  @override
  Future<void> saveExplainPrompt(String prompt) =>
      _preferences.setString(_promptKey, prompt.trim());

  Future<String> _loadDevice() async {
    final existing = await _preferences.getString('gateway_device_id');
    if (existing != null && existing.isNotEmpty) return existing;
    final id = const Uuid().v4();
    await _preferences.setString('gateway_device_id', id);
    return id;
  }

  @override
  Future<GatewayClient?> client({GatewaySettings? settings}) async {
    final config = settings ?? await load();
    switch (config.mode) {
      case AiConnectionMode.demo:
        return null;
      case AiConnectionMode.directApi:
        if (!config.hasDirectCredentials) throw missingDirectSettings;
        return DirectOpenAiGatewayClient(
          baseUri: config.directUri!,
          apiKey: config.directApiKey.trim(),
          providerName: AiProviderPreset.byId(config.providerId).name,
          textModel: config.directTextModel.trim(),
          visionModel: config.directVisionModel.trim(),
        );
      case AiConnectionMode.gateway:
        final uri = config.gatewayUri;
        if (uri == null) throw missingGatewaySettings;
        final id = await (_device ??= _loadDevice());
        return GatewayClient(
          baseUri: uri,
          appToken: config.token,
          deviceId: id,
        );
    }
  }
}
