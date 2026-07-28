import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class HarborCredentials {
  const HarborCredentials({
    required this.baseUrl,
    required this.deviceToken,
  });

  final String baseUrl;
  final String deviceToken;
}

class CredentialStore {
  CredentialStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  static const _baseUrlKey = 'harbor_base_url';
  static const _tokenKey = 'harbor_device_token';

  final FlutterSecureStorage _storage;

  Future<HarborCredentials?> load() async {
    final baseUrl = await _storage.read(key: _baseUrlKey);
    final token = await _storage.read(key: _tokenKey);
    if (baseUrl == null || baseUrl.isEmpty || token == null || token.isEmpty) {
      return null;
    }
    return HarborCredentials(baseUrl: baseUrl, deviceToken: token);
  }

  Future<void> save(HarborCredentials credentials) async {
    await _storage.write(key: _baseUrlKey, value: credentials.baseUrl);
    await _storage.write(key: _tokenKey, value: credentials.deviceToken);
  }

  Future<void> clear() async {
    await _storage.delete(key: _baseUrlKey);
    await _storage.delete(key: _tokenKey);
  }
}
