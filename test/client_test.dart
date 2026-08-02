import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:terminal_harbor_mobile/core/api/client.dart';
import 'package:terminal_harbor_mobile/core/storage/credentials.dart';

void main() {
  test('HKDF device key matches the desktop test vector', () async {
    final nonce = List<int>.filled(32, 7);
    final info = <int>[
      ...utf8.encode('terminal-harbor/device/v2\u0000'),
      ...utf8.encode('client-one'),
      0,
      ...nonce,
    ];
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(utf8.encode('pair-token')),
      nonce: utf8.encode('server-one'),
      info: info,
    );
    final hex = (await key.extractBytes())
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    expect(
      hex,
      '313c4fbd5eb8f46a4a6a25427b18281b3ad8b351aaad1e650f561b37aaa6fdff',
    );
  });

  test('instruction requests a real Enter submission', () async {
    final client = HarborApiClient(
      httpClient: MockClient((request) async {
        expect(request.url.path, '/v1/workspaces/workspace-1/instruction');
        expect(jsonDecode(request.body), {'text': 'continue', 'submit': true});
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

  test('HMAC identity accepts a response bound to the request nonce', () async {
    final client = HarborApiClient(
      httpClient: MockClient((request) async {
        final nonce = request.headers['X-Harbor-Nonce']!;
        const body =
            '{"server_id":"11111111-1111-1111-1111-111111111111",'
            '"version":"2.0.0","auth_versions":["hmac-sha256-v1"]}';
        final hash = await Sha256().hash(utf8.encode(body));
        final hashHex = hash.bytes
            .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
            .join();
        final canonical = 'TH-HMAC-V1-RESPONSE\n$nonce\n200\n$hashHex';
        final signature = await Hmac.sha256().calculateMac(
          utf8.encode(canonical),
          secretKey: SecretKey(utf8.encode('legacy-token')),
        );
        return http.Response(
          body,
          200,
          headers: {
            'X-Harbor-Response-Signature': base64Url
                .encode(signature.bytes)
                .replaceAll('=', ''),
          },
        );
      }),
    );
    client.setCredentials(
      const HarborCredentials(
        baseUrl: 'http://192.168.1.10:7780',
        deviceToken: 'legacy-token',
        serverId: '11111111-1111-1111-1111-111111111111',
        clientId: '22222222-2222-2222-2222-222222222222',
        authMode: HarborAuthMode.hmac,
      ),
    );

    final identity = await client.checkIdentity();

    expect(identity.serverId, '11111111-1111-1111-1111-111111111111');
  });

  test('HMAC identity rejects an altered response', () async {
    final client = HarborApiClient(
      httpClient: MockClient(
        (_) async => http.Response(
          '{"server_id":"attacker","version":"2"}',
          200,
          headers: {'X-Harbor-Response-Signature': 'AAAAAAAA'},
        ),
      ),
    );
    client.setCredentials(
      const HarborCredentials(
        baseUrl: 'http://192.168.1.10:7780',
        deviceToken: 'legacy-token',
        clientId: '22222222-2222-2222-2222-222222222222',
        authMode: HarborAuthMode.hmac,
      ),
    );

    expect(client.checkIdentity(), throwsA(isA<HarborApiException>()));
  });
}
