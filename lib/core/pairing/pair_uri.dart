import '../storage/credentials.dart';

class PairPayload {
  const PairPayload({
    required this.version,
    required this.host,
    required this.port,
    required this.tls,
    required this.token,
    this.fingerprint,
    this.serverId,
    this.auth,
    this.endpoints = const [],
  });

  final int version;
  final String host;
  final int port;
  final bool tls;
  final String token;
  final String? fingerprint;
  final String? serverId;
  final String? auth;
  final List<HarborEndpoint> endpoints;

  bool get supportsHmac => serverId != null && auth == 'hmac-sha256-v1';

  List<HarborEndpoint> get pairingEndpoints {
    final candidates = <HarborEndpoint>{...endpoints};
    if (!candidates.any((endpoint) => endpoint.url == baseUrl)) {
      candidates.add(HarborEndpoint(kind: EndpointKind.legacy, url: baseUrl));
    }
    final ordered = candidates.toList()
      ..sort((a, b) {
        const rank = {
          EndpointKind.tailscaleHttps: 0,
          EndpointKind.tailscaleDirect: 1,
          EndpointKind.lan: 2,
          EndpointKind.legacy: 3,
        };
        return rank[a.kind]!.compareTo(rank[b.kind]!);
      });
    return List.unmodifiable(ordered);
  }

  String get baseUrl {
    final scheme = tls ? 'https' : 'http';
    return '$scheme://$host:$port';
  }

  /// Build the QR payload string.
  String toUriString() {
    final params = <String, String>{
      'v': '$version',
      'host': host,
      'port': '$port',
      'tls': tls ? '1' : '0',
      'token': token,
    };
    if (fingerprint != null && fingerprint!.isNotEmpty) {
      params['fp'] = fingerprint!;
    }
    if (serverId != null && serverId!.isNotEmpty) params['sid'] = serverId!;
    if (auth != null && auth!.isNotEmpty) params['auth'] = auth!;
    final queryParts = params.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .toList();
    for (final endpoint in endpoints) {
      queryParts.add(
        'endpoint=${Uri.encodeQueryComponent('${endpoint.kind.wireName},${endpoint.url}')}',
      );
    }
    return 'harbor://pair?${queryParts.join('&')}';
  }

  /// Parse `harbor://pair?v=1&host=...&port=...&tls=0|1&token=...`.
  static PairPayload parse(String raw) {
    final trimmed = raw.trim();
    final uri = Uri.parse(trimmed);
    if (uri.scheme != 'harbor' || uri.host != 'pair') {
      throw const FormatException('Expected harbor://pair?...');
    }
    final v = int.tryParse(uri.queryParameters['v'] ?? '');
    final host = uri.queryParameters['host']?.trim();
    final port = int.tryParse(uri.queryParameters['port'] ?? '');
    final tlsRaw = uri.queryParameters['tls'] ?? '0';
    final token = uri.queryParameters['token']?.trim();
    if (v == null ||
        host == null ||
        host.isEmpty ||
        port == null ||
        token == null ||
        token.isEmpty) {
      throw const FormatException('Missing required pair parameters');
    }
    if (v != 1) {
      throw FormatException('Unsupported pair URI version: $v');
    }
    if (port < 1 || port > 65535) {
      throw const FormatException('Invalid port');
    }
    final tls = tlsRaw == '1' || tlsRaw.toLowerCase() == 'true';
    final endpoints = <HarborEndpoint>[];
    for (final encoded in uri.queryParametersAll['endpoint'] ?? const []) {
      final separator = encoded.indexOf(',');
      if (separator < 1) continue;
      final candidate = HarborEndpoint.fromJson({
        'kind': encoded.substring(0, separator),
        'url': encoded.substring(separator + 1),
      });
      if (candidate != null) endpoints.add(candidate);
    }
    return PairPayload(
      version: v,
      host: host,
      port: port,
      tls: tls,
      token: token,
      fingerprint: uri.queryParameters['fp'],
      serverId: uri.queryParameters['sid'],
      auth: uri.queryParameters['auth'],
      endpoints: List.unmodifiable(endpoints),
    );
  }
}
