import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

enum EndpointKind { tailscaleHttps, tailscaleDirect, lan, legacy }

extension EndpointKindValue on EndpointKind {
  String get wireName => switch (this) {
    EndpointKind.tailscaleHttps => 'tailscale_https',
    EndpointKind.tailscaleDirect => 'tailscale_direct',
    EndpointKind.lan => 'lan',
    EndpointKind.legacy => 'legacy',
  };

  String get displayName => switch (this) {
    EndpointKind.tailscaleHttps => 'Tailscale HTTPS',
    EndpointKind.tailscaleDirect => 'Tailscale',
    EndpointKind.lan => 'Local network',
    EndpointKind.legacy => 'Legacy',
  };

  static EndpointKind parse(String? value) => switch (value) {
    'tailscale_https' => EndpointKind.tailscaleHttps,
    'tailscale_direct' => EndpointKind.tailscaleDirect,
    'lan' => EndpointKind.lan,
    _ => EndpointKind.legacy,
  };
}

class HarborEndpoint {
  const HarborEndpoint({required this.kind, required this.url});

  final EndpointKind kind;
  final String url;

  Map<String, dynamic> toJson() => {'kind': kind.wireName, 'url': url};

  static HarborEndpoint? fromJson(Object? value) {
    if (value is! Map) return null;
    final url = value['url'];
    if (url is! String || !_validBaseUrl(url)) return null;
    return HarborEndpoint(
      kind: EndpointKindValue.parse(value['kind'] as String?),
      url: _normalizeUrl(url),
    );
  }

  static bool _validBaseUrl(String raw) {
    final uri = Uri.tryParse(raw);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        (uri.path.isEmpty || uri.path == '/') &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }

  static String _normalizeUrl(String raw) {
    final uri = Uri.parse(raw.trim());
    return uri.replace(path: '').toString().replaceAll(RegExp(r'/$'), '');
  }

  @override
  bool operator ==(Object other) =>
      other is HarborEndpoint && other.kind == kind && other.url == url;

  @override
  int get hashCode => Object.hash(kind, url);
}

enum HarborAuthMode { hmac, legacyBearer }

class HarborCredentials {
  const HarborCredentials({
    required this.baseUrl,
    required this.deviceToken,
    this.serverId,
    this.clientId,
    this.authMode = HarborAuthMode.legacyBearer,
    this.endpoints = const [],
  });

  final String baseUrl;
  final String deviceToken;
  final String? serverId;
  final String? clientId;
  final HarborAuthMode authMode;
  final List<HarborEndpoint> endpoints;
}

class PairedDevice {
  const PairedDevice({
    required this.id,
    required this.baseUrl,
    required this.deviceToken,
    this.serverId,
    this.clientId,
    this.authMode = HarborAuthMode.legacyBearer,
    this.endpoints = const [],
    this.lastSuccessfulEndpoint,
    this.allowLanFallback = true,
    this.deviceName,
    this.hostName,
  });

  final String id;
  final String baseUrl;
  final String deviceToken;
  final String? serverId;
  final String? clientId;
  final HarborAuthMode authMode;
  final List<HarborEndpoint> endpoints;
  final HarborEndpoint? lastSuccessfulEndpoint;
  final bool allowLanFallback;
  final String? deviceName;
  final String? hostName;

  List<HarborEndpoint> get effectiveEndpoints {
    final values = <HarborEndpoint>{...endpoints};
    if (HarborEndpoint._validBaseUrl(baseUrl)) {
      values.add(HarborEndpoint(kind: EndpointKind.legacy, url: baseUrl));
    }
    final ordered = values.toList()
      ..sort((a, b) {
        final rank = {
          EndpointKind.tailscaleHttps: 0,
          EndpointKind.tailscaleDirect: 1,
          EndpointKind.lan: 2,
          EndpointKind.legacy: 3,
        };
        final byKind = rank[a.kind]!.compareTo(rank[b.kind]!);
        if (byKind != 0) return byKind;
        if (a == lastSuccessfulEndpoint) return -1;
        if (b == lastSuccessfulEndpoint) return 1;
        return a.url.compareTo(b.url);
      });
    return List.unmodifiable(ordered);
  }

  HarborCredentials credentialsFor(HarborEndpoint endpoint) =>
      HarborCredentials(
        baseUrl: endpoint.url,
        deviceToken: deviceToken,
        serverId: serverId,
        clientId: clientId,
        authMode: authMode,
      );

  HarborCredentials get credentials =>
      credentialsFor(lastSuccessfulEndpoint ?? effectiveEndpoints.first);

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
    final route = lastSuccessfulEndpoint?.kind.displayName;
    final host = hostName?.trim();
    final value = host != null && host.isNotEmpty
        ? host
        : Uri.tryParse(baseUrl)?.authority ?? baseUrl;
    return route == null ? value : '$value · $route';
  }

  PairedDevice copyWith({
    String? baseUrl,
    String? deviceName,
    String? hostName,
    String? deviceToken,
    String? serverId,
    String? clientId,
    HarborAuthMode? authMode,
    List<HarborEndpoint>? endpoints,
    HarborEndpoint? lastSuccessfulEndpoint,
    bool? allowLanFallback,
  }) => PairedDevice(
    id: id,
    baseUrl: baseUrl ?? this.baseUrl,
    deviceToken: deviceToken ?? this.deviceToken,
    serverId: serverId ?? this.serverId,
    clientId: clientId ?? this.clientId,
    authMode: authMode ?? this.authMode,
    endpoints: endpoints ?? this.endpoints,
    lastSuccessfulEndpoint:
        lastSuccessfulEndpoint ?? this.lastSuccessfulEndpoint,
    allowLanFallback: allowLanFallback ?? this.allowLanFallback,
    deviceName: deviceName ?? this.deviceName,
    hostName: hostName ?? this.hostName,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'base_url': baseUrl,
    'device_token': deviceToken,
    if (serverId != null) 'server_id': serverId,
    if (clientId != null) 'client_id': clientId,
    'auth_mode': authMode.name,
    'endpoints': endpoints.map((endpoint) => endpoint.toJson()).toList(),
    if (lastSuccessfulEndpoint != null)
      'last_successful_endpoint': lastSuccessfulEndpoint!.toJson(),
    'allow_lan_fallback': allowLanFallback,
    if (deviceName != null) 'device_name': deviceName,
    if (hostName != null) 'host_name': hostName,
  };

  static PairedDevice? fromJson(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    final baseUrl = value['base_url'];
    final token = value['device_token'];
    if (id is! String ||
        id.isEmpty ||
        baseUrl is! String ||
        !HarborEndpoint._validBaseUrl(baseUrl) ||
        token is! String ||
        token.isEmpty) {
      return null;
    }
    final endpointValues = value['endpoints'];
    final endpoints = endpointValues is List
        ? endpointValues
              .map(HarborEndpoint.fromJson)
              .whereType<HarborEndpoint>()
              .toList(growable: false)
        : const <HarborEndpoint>[];
    return PairedDevice(
      id: id,
      baseUrl: HarborEndpoint._normalizeUrl(baseUrl),
      deviceToken: token,
      serverId: value['server_id'] as String?,
      clientId: value['client_id'] as String?,
      authMode: value['auth_mode'] == HarborAuthMode.hmac.name
          ? HarborAuthMode.hmac
          : HarborAuthMode.legacyBearer,
      endpoints: endpoints,
      lastSuccessfulEndpoint: HarborEndpoint.fromJson(
        value['last_successful_endpoint'],
      ),
      allowLanFallback: value['allow_lan_fallback'] as bool? ?? true,
      deviceName: value['device_name'] as String?,
      hostName: value['host_name'] as String?,
    );
  }
}

class CredentialStore {
  CredentialStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _baseUrlKey = 'harbor_base_url';
  static const _tokenKey = 'harbor_device_token';
  static const _v1Key = 'harbor_paired_devices_v1';
  static const _v2Key = 'harbor_paired_devices_v2';

  final FlutterSecureStorage _storage;

  Future<List<PairedDevice>> loadAll() async {
    final v2 = await _decode(_v2Key);
    if (v2 != null) return v2;

    var migrated = await _decode(_v1Key);
    if (migrated == null) {
      final baseUrl = await _storage.read(key: _baseUrlKey);
      final token = await _storage.read(key: _tokenKey);
      migrated = baseUrl == null || token == null
          ? const []
          : [
              PairedDevice(
                id: const Uuid().v4(),
                baseUrl: baseUrl,
                deviceToken: token,
              ),
            ];
    }
    await saveAll(migrated);
    final verified = await _decode(_v2Key);
    if (verified == null ||
        verified.length != migrated.length ||
        !verified
            .map((device) => device.id)
            .toSet()
            .containsAll(migrated.map((device) => device.id))) {
      throw StateError('Paired-device migration could not be verified');
    }
    await _storage.delete(key: _v1Key);
    await _storage.delete(key: _baseUrlKey);
    await _storage.delete(key: _tokenKey);
    return migrated;
  }

  Future<List<PairedDevice>?> _decode(String key) async {
    final encoded = await _storage.read(key: key);
    if (encoded == null || encoded.isEmpty) return null;
    try {
      final values = jsonDecode(encoded);
      if (values is! List) return null;
      return values
          .map(PairedDevice.fromJson)
          .whereType<PairedDevice>()
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveAll(List<PairedDevice> devices) => _storage.write(
    key: _v2Key,
    value: jsonEncode(devices.map((device) => device.toJson()).toList()),
  );

  Future<void> upsert(PairedDevice device) async {
    final devices = (await loadAll()).toList();
    devices.removeWhere(
      (item) =>
          item.id == device.id ||
          (device.serverId != null && item.serverId == device.serverId) ||
          (device.serverId == null && item.baseUrl == device.baseUrl),
    );
    devices.add(device);
    await saveAll(devices);
  }

  Future<void> remove(String id) async =>
      saveAll((await loadAll()).where((device) => device.id != id).toList());
}
