import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:terminal_harbor_mobile/core/storage/credentials.dart';

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  test(
    'stores multiple paired devices and removes only the selected one',
    () async {
      final store = CredentialStore();
      const first = PairedDevice(
        id: 'one',
        baseUrl: 'http://192.168.1.10:7780',
        deviceToken: 'token-one',
        deviceName: 'Office Mac',
        hostName: 'office-mac.local',
      );
      const second = PairedDevice(
        id: 'two',
        baseUrl: 'http://192.168.1.20:7780',
        deviceToken: 'token-two',
        deviceName: 'Home Mac',
        hostName: 'home-mac.local',
      );

      await store.upsert(first);
      await store.upsert(second);
      expect(await store.loadAll(), hasLength(2));

      await store.remove(first.id);
      final remaining = await store.loadAll();
      expect(remaining, hasLength(1));
      expect(remaining.single.id, second.id);
      expect(remaining.single.deviceName, second.deviceName);
    },
  );

  test('migrates legacy single-device credentials', () async {
    FlutterSecureStorage.setMockInitialValues({
      'harbor_base_url': 'http://192.168.1.30:7780',
      'harbor_device_token': 'legacy-token',
    });
    final store = CredentialStore();

    final devices = await store.loadAll();
    expect(devices, hasLength(1));
    expect(devices.single.baseUrl, 'http://192.168.1.30:7780');
    expect(devices.single.deviceToken, 'legacy-token');

    final loadedAgain = await store.loadAll();
    expect(loadedAgain.single.id, devices.single.id);
  });

  test('upserting the same URL replaces its token', () async {
    final store = CredentialStore();
    await store.upsert(
      const PairedDevice(
        id: 'old-id',
        baseUrl: 'http://mac.local:7780',
        deviceToken: 'old-token',
      ),
    );
    await store.upsert(
      const PairedDevice(
        id: 'new-id',
        baseUrl: 'http://mac.local:7780',
        deviceToken: 'new-token',
      ),
    );

    final devices = await store.loadAll();
    expect(devices, hasLength(1));
    expect(devices.single.id, 'new-id');
    expect(devices.single.deviceToken, 'new-token');
  });

  test('deduplicates changed URLs by stable server ID', () async {
    final store = CredentialStore();
    await store.upsert(
      const PairedDevice(
        id: 'old-id',
        baseUrl: 'http://192.168.1.10:7780',
        deviceToken: 'token',
        serverId: 'server-one',
      ),
    );
    await store.upsert(
      const PairedDevice(
        id: 'new-id',
        baseUrl: 'http://192.168.1.99:7780',
        deviceToken: 'token',
        serverId: 'server-one',
      ),
    );

    final devices = await store.loadAll();
    expect(devices, hasLength(1));
    expect(devices.single.id, 'new-id');
    expect(devices.single.baseUrl, 'http://192.168.1.99:7780');
  });

  test('orders routes by security and last success only within a group', () {
    const lastLan = HarborEndpoint(
      kind: EndpointKind.lan,
      url: 'http://192.168.1.11:7780',
    );
    const device = PairedDevice(
      id: 'one',
      baseUrl: 'http://192.168.1.10:7780',
      deviceToken: 'token',
      endpoints: [
        HarborEndpoint(kind: EndpointKind.lan, url: 'http://192.168.1.10:7780'),
        HarborEndpoint(
          kind: EndpointKind.tailscaleDirect,
          url: 'http://100.64.0.1:7780',
        ),
        HarborEndpoint(
          kind: EndpointKind.tailscaleHttps,
          url: 'https://mac.example.ts.net',
        ),
        lastLan,
      ],
      lastSuccessfulEndpoint: lastLan,
    );

    expect(
      device.effectiveEndpoints
          .take(3)
          .map((endpoint) => endpoint.kind)
          .toList(),
      [
        EndpointKind.tailscaleHttps,
        EndpointKind.tailscaleDirect,
        EndpointKind.lan,
      ],
    );
    expect(device.effectiveEndpoints[2], lastLan);
  });
}
