import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:terminal_harbor_mobile/core/api/client.dart';
import 'package:terminal_harbor_mobile/core/storage/credentials.dart';

void main() {
  test('instruction requests a real Enter submission', () async {
    final client = HarborApiClient(
      httpClient: MockClient((request) async {
        expect(request.url.path, '/v1/workspaces/workspace-1/instruction');
        expect(jsonDecode(request.body), {
          'text': 'continue',
          'submit': true,
        });
        return http.Response('{"ok":true}', 200);
      }),
    );
    client.setCredentials(
      const HarborCredentials(
        baseUrl: 'http://192.168.1.10:7780',
        deviceToken: 'token',
      ),
    );

    await client.sendInstruction('workspace-1', 'continue');
  });

  test('session returns device and host names', () async {
    final client = HarborApiClient(
      httpClient: MockClient((request) async {
        expect(request.url.path, '/v1/session');
        expect(request.headers['Authorization'], 'Bearer token');
        return http.Response(
          '{"ok":true,"version":"1.0.0",'
          '"device_name":"Example MacBook Air",'
          '"host_name":"example-mac.local"}',
          200,
        );
      }),
    );
    client.setCredentials(
      const HarborCredentials(
        baseUrl: 'http://192.168.1.10:7780',
        deviceToken: 'token',
      ),
    );

    final session = await client.checkSession();

    expect(session.deviceName, 'Example MacBook Air');
    expect(session.hostName, 'example-mac.local');
    expect(session.version, '1.0.0');
  });

  test('session remains compatible when device name is absent', () async {
    final client = HarborApiClient(
      httpClient: MockClient(
        (_) async => http.Response(
          '{"ok":true,"version":"1.0.0","host_name":"old-mac.local"}',
          200,
        ),
      ),
    );
    client.setCredentials(
      const HarborCredentials(
        baseUrl: 'http://192.168.1.20:7780',
        deviceToken: 'token',
      ),
    );

    final session = await client.checkSession();

    expect(session.deviceName, isNull);
    expect(session.hostName, 'old-mac.local');
  });
}
