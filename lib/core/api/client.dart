import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/screen.dart';
import '../models/workspace.dart';
import '../pairing/pair_uri.dart';
import '../storage/credentials.dart';

class HarborApiException implements Exception {
  HarborApiException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class HarborSession {
  const HarborSession({required this.version, this.deviceName, this.hostName});

  final String version;
  final String? deviceName;
  final String? hostName;
}

class HarborApiClient {
  HarborApiClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  final http.Client _http;
  HarborCredentials? _credentials;

  HarborCredentials? get credentials => _credentials;
  bool get isPaired => _credentials != null;

  void setCredentials(HarborCredentials? credentials) {
    _credentials = credentials;
  }

  Future<HarborCredentials> pair(PairPayload payload, {String? deviceName}) async {
    final uri = Uri.parse('${payload.baseUrl}/v1/pair');
    final response = await _http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'token': payload.token,
        'device_name': ?deviceName,
      }),
    );
    if (response.statusCode != 200) {
      throw HarborApiException(
        _errorMessage(response, fallback: 'Pairing failed'),
        statusCode: response.statusCode,
      );
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final deviceToken = body['device_token'] as String?;
    final baseUrl = (body['base_url'] as String?)?.trim().isNotEmpty == true
        ? body['base_url'] as String
        : payload.baseUrl;
    if (deviceToken == null || deviceToken.isEmpty) {
      throw HarborApiException('Pair response missing device_token');
    }
    final credentials = HarborCredentials(baseUrl: baseUrl, deviceToken: deviceToken);
    _credentials = credentials;
    return credentials;
  }

  Future<HarborSession> checkSession() async {
    final response = await _authorizedGet('/v1/session');
    if (response.statusCode != 200) {
      throw HarborApiException(
        _errorMessage(response, fallback: 'Session check failed'),
        statusCode: response.statusCode,
      );
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return HarborSession(
      version: body['version'] as String? ?? 'unknown',
      deviceName: body['device_name'] as String?,
      hostName: body['host_name'] as String?,
    );
  }

  Future<List<HarborWorkspace>> listWorkspaces() async {
    final response = await _authorizedGet('/v1/workspaces');
    if (response.statusCode != 200) {
      throw HarborApiException(
        _errorMessage(response, fallback: 'Failed to load workspaces'),
        statusCode: response.statusCode,
      );
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final list = body['workspaces'] as List<dynamic>? ?? const [];
    return list
        .map((item) => HarborWorkspace.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<void> activateWorkspace(String id) async {
    final response = await _authorizedPost('/v1/workspaces/$id/activate');
    if (response.statusCode != 200) {
      throw HarborApiException(
        _errorMessage(response, fallback: 'Failed to activate workspace'),
        statusCode: response.statusCode,
      );
    }
  }

  Future<void> sendInstruction(
    String id,
    String text, {
    bool submit = true,
  }) async {
    final response = await _authorizedPost(
      '/v1/workspaces/$id/instruction',
      body: {'text': text, 'submit': submit},
    );
    if (response.statusCode != 200) {
      throw HarborApiException(
        _errorMessage(response, fallback: 'Failed to send instruction'),
        statusCode: response.statusCode,
      );
    }
  }

  Future<WorkspaceScreen> fetchScreen(String id, {int lines = 60}) async {
    final response =
        await _authorizedGet('/v1/workspaces/$id/screen?lines=$lines');
    if (response.statusCode != 200) {
      throw HarborApiException(
        _errorMessage(response, fallback: 'Failed to load screen'),
        statusCode: response.statusCode,
      );
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    return WorkspaceScreen.fromJson(body);
  }

  Future<http.Response> _authorizedGet(String path) async {
    final creds = _requireCredentials();
    return _http.get(
      Uri.parse('${creds.baseUrl}$path'),
      headers: _headers(creds),
    );
  }

  Future<http.Response> _authorizedPost(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final creds = _requireCredentials();
    return _http.post(
      Uri.parse('${creds.baseUrl}$path'),
      headers: {
        ..._headers(creds),
        if (body != null) 'Content-Type': 'application/json',
      },
      body: body == null ? null : jsonEncode(body),
    );
  }

  HarborCredentials _requireCredentials() {
    final creds = _credentials;
    if (creds == null) {
      throw HarborApiException('Not paired');
    }
    return creds;
  }

  Map<String, String> _headers(HarborCredentials creds) => {
        'Authorization': 'Bearer ${creds.deviceToken}',
        'Accept': 'application/json',
      };

  String _errorMessage(http.Response response, {required String fallback}) {
    try {
      final body = jsonDecode(response.body);
      if (body is Map && body['error'] is String) {
        return body['error'] as String;
      }
    } catch (_) {}
    return '$fallback (${response.statusCode})';
  }
}
