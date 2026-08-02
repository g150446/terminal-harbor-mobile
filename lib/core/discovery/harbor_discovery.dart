import 'dart:async';

import 'package:bonsoir/bonsoir.dart';

import '../storage/credentials.dart';

class HarborDiscovery {
  const HarborDiscovery();

  Future<List<HarborEndpoint>> findServer(
    String serverId, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final discovery = BonsoirDiscovery(
      type: '_terminal-harbor._tcp',
      printLogs: false,
    );
    final found = <HarborEndpoint>{};
    StreamSubscription<BonsoirDiscoveryEvent>? subscription;
    try {
      await discovery.initialize();
      subscription = discovery.eventStream?.listen((event) {
        final service = switch (event) {
          BonsoirDiscoveryServiceResolvedEvent() => event.service,
          BonsoirDiscoveryServiceUpdatedEvent() => event.service,
          _ => null,
        };
        if (service == null || service.attributes['sid'] != serverId) return;
        for (final address in service.hostAddresses) {
          final host = address.trim();
          if (host.isEmpty || host.startsWith('fe80:')) continue;
          final url = Uri(
            scheme: 'http',
            host: host,
            port: service.port,
          ).toString().replaceAll(RegExp(r'/$'), '');
          found.add(HarborEndpoint(kind: EndpointKind.lan, url: url));
        }
      });
      await discovery.start();
      await Future<void>.delayed(timeout);
    } finally {
      await subscription?.cancel();
      if (discovery.isReady && !discovery.isStopped) {
        await discovery.stop();
      }
    }
    return List.unmodifiable(found);
  }
}
