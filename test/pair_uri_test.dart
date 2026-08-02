import 'package:flutter_test/flutter_test.dart';
import 'package:terminal_harbor_mobile/core/pairing/pair_uri.dart';
import 'package:terminal_harbor_mobile/core/storage/credentials.dart';

void main() {
  test('parses harbor pair URI', () {
    const raw =
        'harbor://pair?v=1&host=192.168.1.20&port=7780&tls=0&token=abc123';
    final payload = PairPayload.parse(raw);
    expect(payload.host, '192.168.1.20');
    expect(payload.port, 7780);
    expect(payload.tls, isFalse);
    expect(payload.token, 'abc123');
    expect(payload.baseUrl, 'http://192.168.1.20:7780');
  });

  test('round-trips toUriString', () {
    const original = PairPayload(
      version: 1,
      host: '10.0.0.5',
      port: 7780,
      tls: true,
      token: 'tok',
    );
    final parsed = PairPayload.parse(original.toUriString());
    expect(parsed.host, original.host);
    expect(parsed.port, original.port);
    expect(parsed.tls, isTrue);
    expect(parsed.token, 'tok');
    expect(parsed.baseUrl, 'https://10.0.0.5:7780');
  });

  test('rejects bad scheme', () {
    expect(
      () => PairPayload.parse('https://example.com'),
      throwsFormatException,
    );
  });

  test('round-trips typed repeated endpoints and HMAC capability', () {
    const original = PairPayload(
      version: 1,
      host: '192.168.1.20',
      port: 7780,
      tls: false,
      token: 'secret',
      serverId: '11111111-1111-1111-1111-111111111111',
      auth: 'hmac-sha256-v1',
      endpoints: [
        HarborEndpoint(
          kind: EndpointKind.tailscaleHttps,
          url: 'https://mac.example.ts.net',
        ),
        HarborEndpoint(kind: EndpointKind.lan, url: 'http://192.168.1.20:7780'),
      ],
    );

    final parsed = PairPayload.parse(original.toUriString());

    expect(parsed.supportsHmac, isTrue);
    expect(parsed.serverId, original.serverId);
    expect(parsed.endpoints, original.endpoints);
    expect(parsed.pairingEndpoints.map((endpoint) => endpoint.kind), [
      EndpointKind.tailscaleHttps,
      EndpointKind.lan,
    ]);
  });
}
