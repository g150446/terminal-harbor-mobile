import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

class HarborCredentials {
  const HarborCredentials({required this.baseUrl, required this.deviceToken});

  final String baseUrl;
  final String deviceToken;
}

class PairedDevice {
  const PairedDevice({
    required this.id,
    required this.baseUrl,
    required this.deviceToken,
    this.deviceName,
    this.hostName,
  });

  final String id;
  final String baseUrl;
  final String deviceToken;
  final String? deviceName;
  final String? hostName;

  HarborCredentials get credentials =>
      HarborCredentials(baseUrl: baseUrl, deviceToken: deviceToken);

  String get displayName {
    final name = deviceName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final host = hostName?.trim();
    if (host != null && host.isNotEmpty) return host;
    return Uri.tryParse(baseUrl)?.host.isNotEmpty == true
        ? Uri.parse(baseUrl).host
        : baseUrl;
  }

  String get displayHost {
    final host = hostName?.trim();
    if (host != null && host.isNotEmpty) return host;
    final uri = Uri.tryParse(baseUrl);
    return uri == null ? baseUrl : uri.authority;
  }

  PairedDevice copyWith({
    String? deviceName,
    String? hostName,
    String? deviceToken,
  }) {
    return PairedDevice(
      id: id,
      baseUrl: baseUrl,
      deviceToken: deviceToken ?? this.deviceToken,
      deviceName: deviceName ?? this.deviceName,
      hostName: hostName ?? this.hostName,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'base_url': baseUrl,
    'device_token': deviceToken,
    if (deviceName != null) 'device_name': deviceName,
    if (hostName != null) 'host_name': hostName,
  };

  static PairedDevice? fromJson(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    final baseUrl = value['base_url'];
    final token = value['device_token'];
    final deviceName = value['device_name'];
    final hostName = value['host_name'];
    if (id is! String ||
        id.isEmpty ||
        baseUrl is! String ||
        baseUrl.isEmpty ||
        token is! String ||
        token.isEmpty) {
      return null;
    }
    return PairedDevice(
      id: id,
      baseUrl: baseUrl,
      deviceToken: token,
      deviceName: deviceName is String ? deviceName : null,
      hostName: hostName is String ? hostName : null,
    );
  }
}

class CredentialStore {
  CredentialStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _baseUrlKey = 'harbor_base_url';
  static const _tokenKey = 'harbor_device_token';
  static const _devicesKey = 'harbor_paired_devices_v1';

  final FlutterSecureStorage _storage;

  Future<List<PairedDevice>> loadAll() async {
    final encoded = await _storage.read(key: _devicesKey);
    if (encoded != null && encoded.isNotEmpty) {
      try {
        final values = jsonDecode(encoded);
        if (values is List) {
          return values
              .map(PairedDevice.fromJson)
              .whereType<PairedDevice>()
              .toList(growable: false);
        }
      } catch (_) {
        // Treat a corrupt list as empty, while still attempting legacy migration.
      }
    }

    final baseUrl = await _storage.read(key: _baseUrlKey);
    final token = await _storage.read(key: _tokenKey);
    if (baseUrl == null || baseUrl.isEmpty || token == null || token.isEmpty) {
      return const [];
    }
    final migrated = PairedDevice(
      id: const Uuid().v4(),
      baseUrl: baseUrl,
      deviceToken: token,
    );
    await saveAll([migrated]);
    await _storage.delete(key: _baseUrlKey);
    await _storage.delete(key: _tokenKey);
    return [migrated];
  }

  Future<void> saveAll(List<PairedDevice> devices) {
    return _storage.write(
      key: _devicesKey,
      value: jsonEncode(devices.map((device) => device.toJson()).toList()),
    );
  }

  Future<void> upsert(PairedDevice device) async {
    final devices = (await loadAll()).toList();
    devices.removeWhere(
      (item) => item.id == device.id || item.baseUrl == device.baseUrl,
    );
    devices.add(device);
    await saveAll(devices);
  }

  Future<void> remove(String id) async {
    final devices = (await loadAll())
        .where((device) => device.id != id)
        .toList();
    await saveAll(devices);
  }
}
