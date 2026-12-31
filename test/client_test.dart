import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:terminal_harbor_mobile/core/api/client.dart';
import 'package:terminal_harbor_mobile/core/pairing/pair_uri.dart';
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

  test('empty instruction still requests a real Enter submission', () async {
    final client = HarborApiClient(
      httpClient: MockClient((request) async {
        expect(jsonDecode(request.body), {'text': '', 'submit': true});
        return http.Response('{"ok":true}', 200);
      }),
    );
    client.setCredentials(
      const HarborCredentials(
        baseUrl: 'http://192.168.1.10:7780',
        deviceToken: 'token',
      ),
    );

    await client.sendInstruction('workspace-1', '');
  });

  test('instruction can be sent without Enter', () async {
    final client = HarborApiClient(
      httpClient: MockClient((request) async {
        expect(jsonDecode(request.body), {'text': 'draft', 'submit': false});
        return http.Response('{"ok":true}', 200);
      }),
    );
    client.setCredentials(
      const HarborCredentials(
        baseUrl: 'http://192.168.1.10:7780',
        deviceToken: 'token',
      ),
    );

    await client.sendInstruction('workspace-1', 'draft', submit: false);
  });

  test('sends terminal navigation and control keys', () async {
    final keys = <String>[];
    final client = HarborApiClient(
      httpClient: MockClient((request) async {
        expect(request.url.path, '/v1/workspaces/workspace-1/key');
        keys.add(
          (jsonDecode(request.body) as Map<String, dynamic>)['key'] as String,
        );
        return http.Response('{"ok":true}', 200);
      }),
    );
    client.setCredentials(
      const HarborCredentials(
        baseUrl: 'http://192.168.1.10:7780',
        deviceToken: 'token',
      ),
    );

    await client.sendKey('workspace-1', HarborTerminalKey.left);
    await client.sendKey('workspace-1', HarborTerminalKey.right);
    await client.sendKey('workspace-1', HarborTerminalKey.up);
    await client.sendKey('workspace-1', HarborTerminalKey.down);
    await client.sendKey('workspace-1', HarborTerminalKey.escape);
    await client.sendKey('workspace-1', HarborTerminalKey.ctrlC);
    await client.sendKey('workspace-1', HarborTerminalKey.space);
    await client.sendKey('workspace-1', HarborTerminalKey.tab);
    await client.sendKey('workspace-1', HarborTerminalKey.shiftTab);
    await client.sendKey('workspace-1', HarborTerminalKey.backspace);

    expect(keys, [
      'left',
      'right',
      'up',
      'down',
      'escape',
      'ctrl-c',
      'space',
      'tab',
      'shift-tab',
      'backspace',
    ]);
  });

  test('loads contextual speech recognition hints', () async {
    final client = HarborApiClient(
      httpClient: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/v1/workspaces/workspace-1/speech/hints');
        return http.Response(
          '{"hints":["Codex","client_test.dart",""],'
          '"source":"workspace_context_v1"}',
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

    final hints = await client.fetchSpeechHints('workspace-1');

    expect(hints, ['Codex', 'client_test.dart']);
  });

  test('creates a workspace for a Mac folder', () async {
    final client = HarborApiClient(
      httpClient: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/v1/workspaces');
        expect(jsonDecode(request.body), {'root': '/Users/test/project'});
        return http.Response(
          '{"id":"workspace-2","name":"project","root":"/Users/test/project",'
          '"activity":"idle","selected":true}',
          201,
        );
      }),
    );
    client.setCredentials(
      const HarborCredentials(
        baseUrl: 'http://192.168.1.10:7780',
        deviceToken: 'token',
      ),
    );

    final workspace = await client.createWorkspace(root: '/Users/test/project');

    expect(workspace.id, 'workspace-2');
    expect(workspace.name, 'project');
    expect(workspace.selected, isTrue);
  });

  test('manages tabs and confirms destructive close requests', () async {
    final requests = <http.Request>[];
    final client = HarborApiClient(
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET') {
          return http.Response(
            '{"tabs":[{"id":"7","title":"shell","selected":true,'
            '"pane_count":1}]}',
            200,
          );
        }
        return http.Response(
          '{"ok":true}',
          request.method == 'POST' ? 202 : 200,
        );
      }),
    );
    client.setCredentials(
      const HarborCredentials(
        baseUrl: 'http://192.168.1.10:7780',
        deviceToken: 'token',
      ),
    );

    final tabs = await client.listTabs('workspace-1');
    await client.createTab('workspace-1');
    await client.activateTab('workspace-1', '7');
    await client.closeTab('workspace-1', '7');
    await client.closeWorkspace('workspace-1');

    expect(tabs.single.title, 'shell');
    expect(tabs.single.paneCount, 1);
    expect(requests.map((request) => '${request.method} ${request.url.path}'), [
      'GET /v1/workspaces/workspace-1/tabs',
      'POST /v1/workspaces/workspace-1/tabs',
      'POST /v1/workspaces/workspace-1/tabs/7/activate',
      'DELETE /v1/workspaces/workspace-1/tabs/7',
      'DELETE /v1/workspaces/workspace-1',
    ]);
    for (final request in requests.where(
      (request) => request.method == 'DELETE',
    )) {
      expect(jsonDecode(request.body), {'confirm': true});
    }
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

  test('pairing falls back from Tailscale HTTPS to direct Tailscale', () async {
    final requestedHosts = <String>[];
    final client = HarborApiClient(
      httpClient: MockClient((request) async {
        requestedHosts.add(request.url.host);
        if (request.url.host == 'mac.example.ts.net') {
          throw http.ClientException('unreachable', request.url);
        }

        final requestJson = jsonDecode(request.body) as Map<String, dynamic>;
        final clientId = requestJson['client_id'] as String;
        final clientNonce = base64Url.decode(
          (requestJson['client_nonce'] as String).padRight(44, '='),
        );
        final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
          secretKey: SecretKey(utf8.encode('pair-token')),
          nonce: utf8.encode('server-one'),
          info: [
            ...utf8.encode('terminal-harbor/device/v2\u0000'),
            ...utf8.encode(clientId),
            0,
            ...clientNonce,
          ],
        );
        final body = jsonEncode({
          'server_id': 'server-one',
          'client_id': clientId,
          'endpoints': const [],
        });
        final hash = await Sha256().hash(utf8.encode(body));
        final hashHex = hash.bytes
            .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
            .join();
        final canonical =
            'TH-HMAC-V1-RESPONSE\n${request.headers['X-Harbor-Nonce']}\n200\n$hashHex';
        final signature = await Hmac.sha256().calculateMac(
          utf8.encode(canonical),
          secretKey: key,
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
    const payload = PairPayload(
      version: 1,
      host: '192.168.1.20',
      port: 7780,
      tls: false,
      token: 'pair-token',
      serverId: 'server-one',
      auth: 'hmac-sha256-v1',
      endpoints: [
        HarborEndpoint(
          kind: EndpointKind.tailscaleHttps,
          url: 'https://mac.example.ts.net',
        ),
        HarborEndpoint(
          kind: EndpointKind.tailscaleDirect,
          url: 'http://100.64.0.10:7780',
        ),
        HarborEndpoint(kind: EndpointKind.lan, url: 'http://192.168.1.20:7780'),
      ],
    );

    final credentials = await client.pair(payload);

    expect(requestedHosts, ['mac.example.ts.net', '100.64.0.10']);
    expect(credentials.baseUrl, 'http://100.64.0.10:7780');
  });
}
