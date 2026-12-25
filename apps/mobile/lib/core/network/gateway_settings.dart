import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'gateway_client.dart';

class GatewaySettings {
  const GatewaySettings({this.url = '', this.token = ''});
  final String url;
  final String token;
}

abstract interface class GatewaySettingsStore {
  Future<GatewaySettings> load();
  Future<void> save(GatewaySettings settings);
  Future<GatewayClient?> client();
}

class PluginGatewaySettingsStore implements GatewaySettingsStore {
  PluginGatewaySettingsStore({
    SharedPreferencesAsync? preferences,
    FlutterSecureStorage? secureStorage,
  }) : _preferences = preferences ?? SharedPreferencesAsync(),
       _secure = secureStorage ?? const FlutterSecureStorage();

  final SharedPreferencesAsync _preferences;
  final FlutterSecureStorage _secure;
  Future<String>? _device;

  @override
  Future<GatewaySettings> load() async => GatewaySettings(
    url: await _preferences.getString('gateway_url') ?? '',
    token: await _secure.read(key: 'gateway_app_token') ?? '',
  );

  @override
  Future<void> save(GatewaySettings settings) async {
    await _secure.write(key: 'gateway_app_token', value: settings.token);
    await _preferences.setString('gateway_url', settings.url);
  }

  Future<String> _loadDevice() async {
    final existing = await _preferences.getString('gateway_device_id');
    if (existing != null && existing.isNotEmpty) return existing;
    final id = const Uuid().v4();
    await _preferences.setString('gateway_device_id', id);
    return id;
  }

  @override
  Future<GatewayClient?> client() async {
    final settings = await load();
    final uri = Uri.tryParse(settings.url);
    if (uri == null || !GatewayClient.isGatewayUri(uri)) return null;
    final id = await (_device ??= _loadDevice());
    return GatewayClient(baseUri: uri, appToken: settings.token, deviceId: id);
  }
}
