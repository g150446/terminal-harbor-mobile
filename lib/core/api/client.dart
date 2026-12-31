import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../models/screen.dart';
import '../models/harbor_tab.dart';
import '../models/workspace.dart';
import '../pairing/pair_uri.dart';
import '../storage/credentials.dart';

enum HarborTerminalKey {
  left('left'),
  right('right'),
  up('up'),
  down('down'),
  escape('escape'),
  ctrlC('ctrl-c'),
  space('space'),
  tab('tab'),
  shiftTab('shift-tab'),
  backspace('backspace');

  const HarborTerminalKey(this.wireName);

  /// The value sent as the `key` field to the desktop bridge. It is kept
  /// distinct from [name] so control keys can use hyphenated names such as
  /// `ctrl-c` that Dart identifiers cannot express.
  final String wireName;
}

class HarborApiException implements Exception {
  HarborApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class HarborIdentity {
  const HarborIdentity({required this.serverId, required this.version});
  final String serverId;
  final String version;
}

class HarborSession {
  const HarborSession({
    required this.version,
    this.deviceName,
    this.hostName,
    this.serverId,
    this.clientId,
    this.endpoints = const [],
  });
  final String version;
  final String? deviceName;
  final String? hostName;
  final String? serverId;
  final String? clientId;
  final List<HarborEndpoint> endpoints;
}

class HarborApiClient {
  HarborApiClient({http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  static const _hmacVersion = 'hmac-sha256-v1';
  final http.Client _http;
  final _hmac = Hmac.sha256();
  final _sha = Sha256();
  HarborCredentials? _credentials;

  HarborCredentials? get credentials => _credentials;
  bool get isPaired => _credentials != null;
  void setCredentials(HarborCredentials? credentials) =>
      _credentials = credentials;

  Future<HarborCredentials> pair(
    PairPayload payload, {
    String? deviceName,
  }) async {
    if (!payload.supportsHmac) return _legacyPair(payload, deviceName);

    final clientId = const Uuid().v4();
    final clientNonce = _randomBytes(32);
    final requestBody = utf8.encode(
      jsonEncode({
        'auth_version': _hmacVersion,
        'client_id': clientId,
        'client_nonce': _b64(clientNonce),
        'device_name': ?deviceName,
      }),
    );
    final key = await _deriveDeviceKey(
      payload.token,
      payload.serverId!,
      clientId,
      clientNonce,
    );
    http.Response? response;
    HarborEndpoint? connectedEndpoint;
    for (final endpoint in payload.pairingEndpoints) {
      try {
        response = await _request(
          method: 'POST',
          baseUrl: endpoint.url,
          path: '/v1/pair',
          body: requestBody,
          signingKey: utf8.encode(payload.token),
          responseKey: key,
        ).timeout(const Duration(seconds: 3));
        connectedEndpoint = endpoint;
        break;
      } on TimeoutException {
        continue;
      } on http.ClientException {
        continue;
      }
    }
    if (response == null || connectedEndpoint == null) {
      throw HarborApiException(
        'Could not reach the Mac through Tailscale or the local network',
      );
    }
    _throwUnlessOk(response, 'Pairing failed');
    final json = _jsonMap(response);
    final serverId = json['server_id'] as String?;
    if (serverId != payload.serverId) {
      throw HarborApiException('Pair response came from a different Mac');
    }
    final endpoints = _parseEndpoints(json['endpoints']);
    final credentials = HarborCredentials(
      baseUrl: connectedEndpoint.url,
      deviceToken: 'h2:${_b64(key)}',
      serverId: serverId,
      clientId: json['client_id'] as String? ?? clientId,
      authMode: HarborAuthMode.hmac,
      endpoints: endpoints.isEmpty ? payload.endpoints : endpoints,
    );
    _credentials = credentials;
    return credentials;
  }

  Future<HarborCredentials> _legacyPair(
    PairPayload payload,
    String? deviceName,
  ) async {
    final response = await _http.post(
      Uri.parse('${payload.baseUrl}/v1/pair'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'token': payload.token, 'device_name': ?deviceName}),
    );
    _throwUnlessOk(response, 'Pairing failed');
    final json = _jsonMap(response);
    final token = json['device_token'] as String?;
    if (token == null || token.isEmpty) {
      throw HarborApiException('Pair response missing device_token');
    }
    final credentials = HarborCredentials(
      baseUrl: (json['base_url'] as String?)?.trim().isNotEmpty == true
          ? json['base_url'] as String
          : payload.baseUrl,
      deviceToken: token,
      serverId: json['server_id'] as String?,
      clientId: json['client_id'] as String?,
      endpoints: _parseEndpoints(json['endpoints']),
    );
    _credentials = credentials;
    return credentials;
  }

  Future<HarborIdentity> checkIdentity() async {
    final response = await _authorizedRequest('GET', '/v1/identity');
    _throwUnlessOk(response, 'Identity check failed');
    final json = _jsonMap(response);
    final serverId = json['server_id'] as String?;
    if (serverId == null || serverId.isEmpty) {
      throw HarborApiException('Identity response missing server_id');
    }
    return HarborIdentity(
      serverId: serverId,
      version: json['version'] as String? ?? 'unknown',
    );
  }

  Future<HarborSession> checkSession() async {
    final response = await _authorizedRequest('GET', '/v1/session');
    _throwUnlessOk(response, 'Session check failed');
    final json = _jsonMap(response);
    return HarborSession(
      version: json['version'] as String? ?? 'unknown',
      deviceName: json['device_name'] as String?,
      hostName: json['host_name'] as String?,
      serverId: json['server_id'] as String?,
      clientId: json['client_id'] as String?,
      endpoints: _parseEndpoints(json['endpoints']),
    );
  }

  Future<List<HarborWorkspace>> listWorkspaces() async {
    final response = await _authorizedRequest('GET', '/v1/workspaces');
    _throwUnlessOk(response, 'Failed to load workspaces');
    final list = _jsonMap(response)['workspaces'] as List<dynamic>? ?? const [];
    return list
        .map((item) => HarborWorkspace.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<HarborWorkspace> createWorkspace({String? root}) async {
    final response = await _authorizedRequest(
      'POST',
      '/v1/workspaces',
      body: utf8.encode(jsonEncode({'root': ?root})),
    );
    _throwUnlessOk(response, 'Failed to create workspace');
    return HarborWorkspace.fromJson(_jsonMap(response));
  }

  Future<List<HarborTab>> listTabs(String workspaceId) async {
    final response = await _authorizedRequest(
      'GET',
      '/v1/workspaces/$workspaceId/tabs',
    );
    _throwUnlessOk(response, 'Failed to load tabs');
    final list = _jsonMap(response)['tabs'] as List<dynamic>? ?? const [];
    return list
        .map((item) => HarborTab.fromJson(item as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<void> createTab(String workspaceId) async {
    final response = await _authorizedRequest(
      'POST',
      '/v1/workspaces/$workspaceId/tabs',
    );
    _throwUnlessOk(response, 'Failed to create tab');
  }

  Future<void> activateTab(String workspaceId, String tabId) async {
    final response = await _authorizedRequest(
      'POST',
      '/v1/workspaces/$workspaceId/tabs/$tabId/activate',
    );
    _throwUnlessOk(response, 'Failed to activate tab');
  }

  Future<void> closeTab(String workspaceId, String tabId) async {
    final response = await _authorizedRequest(
      'DELETE',
      '/v1/workspaces/$workspaceId/tabs/$tabId',
      body: utf8.encode(jsonEncode({'confirm': true})),
    );
    _throwUnlessOk(response, 'Failed to close tab');
  }

  Future<void> closeWorkspace(String workspaceId) async {
    final response = await _authorizedRequest(
      'DELETE',
      '/v1/workspaces/$workspaceId',
      body: utf8.encode(jsonEncode({'confirm': true})),
    );
    _throwUnlessOk(response, 'Failed to close workspace');
  }

  Future<void> activateWorkspace(String id) async {
    final response = await _authorizedRequest(
      'POST',
      '/v1/workspaces/$id/activate',
    );
    _throwUnlessOk(response, 'Failed to activate workspace');
  }

  Future<void> sendInstruction(
    String id,
    String text, {
    bool submit = true,
  }) async {
    final response = await _authorizedRequest(
      'POST',
      '/v1/workspaces/$id/instruction',
      body: utf8.encode(jsonEncode({'text': text, 'submit': submit})),
    );
    _throwUnlessOk(response, 'Failed to send instruction');
  }

  Future<void> sendKey(String id, HarborTerminalKey key) async {
    final response = await _authorizedRequest(
      'POST',
      '/v1/workspaces/$id/key',
      body: utf8.encode(jsonEncode({'key': key.wireName})),
    );
    _throwUnlessOk(response, 'Failed to send key');
  }

  Future<List<String>> fetchSpeechHints(String id) async {
    final response = await _authorizedRequest(
      'GET',
      '/v1/workspaces/$id/speech/hints',
    );
    _throwUnlessOk(response, 'Failed to load speech hints');
    final hints = _jsonMap(response)['hints'] as List<dynamic>? ?? const [];
    return hints
        .whereType<String>()
        .where((hint) => hint.trim().isNotEmpty)
        .toList(growable: false);
  }

  Future<WorkspaceScreen> fetchScreen(String id, {int lines = 60}) async {
    final response = await _authorizedRequest(
      'GET',
      '/v1/workspaces/$id/screen?lines=$lines',
    );
    _throwUnlessOk(response, 'Failed to load screen');
    return WorkspaceScreen.fromJson(_jsonMap(response));
  }

  Future<http.Response> _authorizedRequest(
    String method,
    String path, {
    List<int> body = const [],
  }) {
    final credentials = _credentials;
    if (credentials == null) throw HarborApiException('Not paired');
    if (credentials.authMode == HarborAuthMode.legacyBearer) {
      return _legacyRequest(method, path, body, credentials);
    }
    final clientId = credentials.clientId;
    if (clientId == null) throw HarborApiException('Missing HMAC client ID');
    return _request(
      method: method,
      baseUrl: credentials.baseUrl,
      path: path,
      body: body,
      signingKey: _credentialKey(credentials.deviceToken),
      clientId: clientId,
    );
  }

  Future<http.Response> _legacyRequest(
    String method,
    String path,
    List<int> body,
    HarborCredentials credentials,
  ) async {
    final request =
        http.Request(method, Uri.parse('${credentials.baseUrl}$path'))
          ..headers.addAll({
            'Authorization': 'Bearer ${credentials.deviceToken}',
            'Accept': 'application/json',
            if (body.isNotEmpty) 'Content-Type': 'application/json',
          });
    request.bodyBytes = body;
    return http.Response.fromStream(await _http.send(request));
  }

  Future<http.Response> _request({
    required String method,
    required String baseUrl,
    required String path,
    required List<int> body,
    required List<int> signingKey,
    List<int>? responseKey,
    String? clientId,
  }) async {
    final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final nonce = _b64(_randomBytes(18));
    final canonical = await _canonical(method, path, '$timestamp', nonce, body);
    final signature = await _mac(signingKey, utf8.encode(canonical));
    final request = http.Request(method, Uri.parse('$baseUrl$path'))
      ..headers.addAll({
        'Accept': 'application/json',
        if (body.isNotEmpty) 'Content-Type': 'application/json',
        'X-Harbor-Client-Id': ?clientId,
        'X-Harbor-Timestamp': '$timestamp',
        'X-Harbor-Nonce': nonce,
        'X-Harbor-Signature': _b64(signature),
      })
      ..bodyBytes = body;
    final response = await http.Response.fromStream(await _http.send(request));
    final expectedKey = responseKey ?? signingKey;
    final responseSignature = response.headers.entries
        .where(
          (entry) => entry.key.toLowerCase() == 'x-harbor-response-signature',
        )
        .map((entry) => entry.value)
        .firstOrNull;
    if (responseSignature == null) {
      throw HarborApiException('Mac did not return an authenticated response');
    }
    final responseHash = await _hashHex(response.bodyBytes);
    final responseCanonical =
        'TH-HMAC-V1-RESPONSE\n$nonce\n${response.statusCode}\n$responseHash';
    final expected = await _mac(expectedKey, utf8.encode(responseCanonical));
    if (!_constantTimeEqual(expected, _unb64(responseSignature))) {
      throw HarborApiException('Mac response signature is invalid');
    }
    return response;
  }

  Future<List<int>> _deriveDeviceKey(
    String pairToken,
    String serverId,
    String clientId,
    List<int> clientNonce,
  ) async {
    final info = <int>[
      ...utf8.encode('terminal-harbor/device/v2\u0000'),
      ...utf8.encode(clientId),
      0,
      ...clientNonce,
    ];
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(utf8.encode(pairToken)),
      nonce: utf8.encode(serverId),
      info: info,
    );
    return key.extractBytes();
  }

  Future<String> _canonical(
    String method,
    String path,
    String timestamp,
    String nonce,
    List<int> body,
  ) async =>
      'TH-HMAC-V1\n${method.toUpperCase()}\n$path\n$timestamp\n$nonce\n${await _hashHex(body)}';

  Future<String> _hashHex(List<int> value) async => (await _sha.hash(
    value,
  )).bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

  Future<List<int>> _mac(List<int> key, List<int> value) async =>
      (await _hmac.calculateMac(value, secretKey: SecretKey(key))).bytes;

  List<int> _credentialKey(String value) =>
      value.startsWith('h2:') ? _unb64(value.substring(3)) : utf8.encode(value);

  List<int> _randomBytes(int count) {
    final random = Random.secure();
    return List.generate(count, (_) => random.nextInt(256));
  }

  String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
  List<int> _unb64(String value) => base64Url.decode(
    value.padRight(value.length + ((4 - value.length % 4) % 4), '='),
  );

  bool _constantTimeEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var i = 0; i < a.length; i++) {
      difference |= a[i] ^ b[i];
    }
    return difference == 0;
  }

  List<HarborEndpoint> _parseEndpoints(Object? value) => value is List
      ? value
            .map(HarborEndpoint.fromJson)
            .whereType<HarborEndpoint>()
            .toList(growable: false)
      : const [];

  Map<String, dynamic> _jsonMap(http.Response response) {
    final value = jsonDecode(response.body);
    if (value is! Map<String, dynamic>) {
      throw HarborApiException('Invalid JSON response');
    }
    return value;
  }

  void _throwUnlessOk(http.Response response, String fallback) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    String message = '$fallback (${response.statusCode})';
    try {
      final value = jsonDecode(response.body);
      if (value is Map && value['error'] is String) {
        message = value['error'] as String;
      }
    } catch (_) {}
    throw HarborApiException(message, statusCode: response.statusCode);
  }
}
