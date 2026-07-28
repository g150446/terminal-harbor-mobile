class PairPayload {
  const PairPayload({
    required this.version,
    required this.host,
    required this.port,
    required this.tls,
    required this.token,
    this.fingerprint,
  });

  final int version;
  final String host;
  final int port;
  final bool tls;
  final String token;
  final String? fingerprint;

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
    final query = params.entries
        .map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    return 'harbor://pair?$query';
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
    if (v == null || host == null || host.isEmpty || port == null || token == null || token.isEmpty) {
      throw const FormatException('Missing required pair parameters');
    }
    if (v != 1) {
      throw FormatException('Unsupported pair URI version: $v');
    }
    if (port < 1 || port > 65535) {
      throw const FormatException('Invalid port');
    }
    final tls = tlsRaw == '1' || tlsRaw.toLowerCase() == 'true';
    return PairPayload(
      version: v,
      host: host,
      port: port,
      tls: tls,
      token: token,
      fingerprint: uri.queryParameters['fp'],
    );
  }
}
