import 'package:flutter_test/flutter_test.dart';
import 'package:terminal_harbor_mobile/core/api/client.dart';
import 'package:terminal_harbor_mobile/core/app_state.dart';
import 'package:terminal_harbor_mobile/core/models/harbor_tab.dart';
import 'package:terminal_harbor_mobile/core/models/workspace.dart';
import 'package:terminal_harbor_mobile/core/pairing/pair_uri.dart';
import 'package:terminal_harbor_mobile/core/storage/credentials.dart';

void main() {
  const device = PairedDevice(
    id: 'device-1',
    baseUrl: 'http://192.168.1.10:7780',
    deviceToken: 'token',
  );

  test('bootstrap loads local devices without checking the network', () async {
    final client = _FakeClient();
    final state = HarborAppState(client: client, store: _FakeStore([device]));

    await state.bootstrap();

    expect(state.phase, AppPhase.deviceList);
    expect(state.pairedDevices, [device]);
    expect(client.sessionChecks, 0);
  });

  test('selecting a device connects and refreshes its names', () async {
    final client = _FakeClient();
    final store = _FakeStore([device]);
    final state = HarborAppState(client: client, store: store);
    await state.bootstrap();

    await state.connectToDevice(device);

    expect(state.phase, AppPhase.ready);
    expect(state.activeDevice?.deviceName, 'Example MacBook Air');
    expect(state.activeDevice?.hostName, 'example-mac.local');
    expect(state.workspaces.single.name, 'Project');
    expect(store.devices.single.deviceName, 'Example MacBook Air');
  });

  test(
    'a failed connection returns to the list and preserves pairing',
    () async {
      final client = _FakeClient(failSession: true);
      final store = _FakeStore([device]);
      final state = HarborAppState(client: client, store: store);
      await state.bootstrap();

      await state.connectToDevice(device);

      expect(state.phase, AppPhase.deviceList);
      expect(state.pairedDevices, [device]);
      expect(state.deviceErrors[device.id], 'Mac is unavailable');
      expect(store.devices, [device]);
    },
  );

  test('pairing the same URL updates instead of adding a duplicate', () async {
    final client = _FakeClient();
    final store = _FakeStore([device]);
    final state = HarborAppState(client: client, store: store);
    await state.bootstrap();

    await state.pairWithUri(
      'harbor://pair?v=1&host=192.168.1.10&port=7780&tls=0&token=one-time',
    );

    expect(state.pairedDevices, hasLength(1));
    expect(state.pairedDevices.single.id, device.id);
    expect(state.pairedDevices.single.deviceToken, 'new-token');
  });

  test('creating a workspace trims its root and refreshes the list', () async {
    final client = _FakeClient();
    final state = HarborAppState(client: client, store: _FakeStore([device]));

    final created = await state.createWorkspace(root: '  /Users/test/new  ');

    expect(client.createdRoot, '/Users/test/new');
    expect(created.id, 'workspace-2');
    expect(state.workspaces.single.id, 'workspace-2');
  });

  test('creates, closes tabs, and closes their workspace', () async {
    final client = _FakeClient();
    final state = HarborAppState(client: client, store: _FakeStore([device]));

    final createdTabs = await state.createTab('workspace-1');
    final remainingTabs = await state.closeTab('workspace-1', 'tab-2');
    await state.closeWorkspace('workspace-1');

    expect(createdTabs, hasLength(2));
    expect(remainingTabs.single.id, 'tab-1');
    expect(client.closedTabId, 'tab-2');
    expect(state.workspaces, isEmpty);
  });

  test('empty instructions send Enter and arrow keys are forwarded', () async {
    final client = _FakeClient();
    final state = HarborAppState(client: client, store: _FakeStore([device]));
    const workspace = HarborWorkspace(
      id: 'workspace-1',
      name: 'Project',
      activity: WorkspaceActivity.idle,
      selected: true,
    );

    await state.sendInstruction(workspace, '');
    await state.sendInstruction(workspace, 'draft', submit: false);
    await state.sendKey(workspace, HarborTerminalKey.up);
    await state.sendKey(workspace, HarborTerminalKey.down);
    await state.sendKey(workspace, HarborTerminalKey.escape);
    await state.sendKey(workspace, HarborTerminalKey.ctrlC);
    await state.sendKey(workspace, HarborTerminalKey.space);
    await state.sendKey(workspace, HarborTerminalKey.tab);
    await state.sendKey(workspace, HarborTerminalKey.shiftTab);

    expect(client.sentInstructions, ['', 'draft']);
    expect(client.sentInstructionSubmits, [true, false]);
    expect(client.sentKeys, [
      HarborTerminalKey.up,
      HarborTerminalKey.down,
      HarborTerminalKey.escape,
      HarborTerminalKey.ctrlC,
      HarborTerminalKey.space,
      HarborTerminalKey.tab,
      HarborTerminalKey.shiftTab,
    ]);
  });
}

class _FakeStore extends CredentialStore {
  _FakeStore(List<PairedDevice> initial) : devices = initial.toList();

  List<PairedDevice> devices;

  @override
  Future<List<PairedDevice>> loadAll() async => List.unmodifiable(devices);

  @override
  Future<void> upsert(PairedDevice device) async {
    devices.removeWhere(
      (item) => item.id == device.id || item.baseUrl == device.baseUrl,
    );
    devices.add(device);
  }

  @override
  Future<void> remove(String id) async {
    devices.removeWhere((device) => device.id == id);
  }
}

class _FakeClient extends HarborApiClient {
  _FakeClient({this.failSession = false});

  final bool failSession;
  int sessionChecks = 0;
  String? createdRoot;
  bool workspaceCreated = false;
  bool workspaceClosed = false;
  bool tabCreated = false;
  String? closedTabId;
  final List<String> sentInstructions = [];
  final List<bool> sentInstructionSubmits = [];
  final List<HarborTerminalKey> sentKeys = [];

  @override
  Future<HarborCredentials> pair(
    PairPayload payload, {
    String? deviceName,
  }) async {
    final credentials = HarborCredentials(
      baseUrl: payload.baseUrl,
      deviceToken: 'new-token',
    );
    setCredentials(credentials);
    return credentials;
  }

  @override
  Future<HarborSession> checkSession() async {
    sessionChecks += 1;
    if (failSession) throw HarborApiException('Mac is unavailable');
    return const HarborSession(
      version: '1',
      deviceName: 'Example MacBook Air',
      hostName: 'example-mac.local',
    );
  }

  @override
  Future<List<HarborWorkspace>> listWorkspaces() async => workspaceClosed
      ? const []
      : [
          HarborWorkspace(
            id: workspaceCreated ? 'workspace-2' : 'workspace-1',
            name: workspaceCreated ? 'new' : 'Project',
            activity: WorkspaceActivity.idle,
            selected: true,
          ),
        ];

  @override
  Future<HarborWorkspace> createWorkspace({String? root}) async {
    createdRoot = root;
    workspaceCreated = true;
    return const HarborWorkspace(
      id: 'workspace-2',
      name: 'new',
      activity: WorkspaceActivity.idle,
      selected: true,
    );
  }

  @override
  Future<List<HarborTab>> listTabs(String workspaceId) async => [
    const HarborTab(id: 'tab-1', title: 'shell', selected: true, paneCount: 1),
    if (tabCreated && closedTabId != 'tab-2')
      const HarborTab(
        id: 'tab-2',
        title: 'agent',
        selected: false,
        paneCount: 1,
      ),
  ];

  @override
  Future<void> createTab(String workspaceId) async => tabCreated = true;

  @override
  Future<void> closeTab(String workspaceId, String tabId) async {
    closedTabId = tabId;
  }

  @override
  Future<void> closeWorkspace(String workspaceId) async {
    workspaceClosed = true;
  }

  @override
  Future<void> sendInstruction(
    String id,
    String text, {
    bool submit = true,
  }) async {
    sentInstructions.add(text);
    sentInstructionSubmits.add(submit);
  }

  @override
  Future<void> sendKey(String id, HarborTerminalKey key) async {
    sentKeys.add(key);
  }
}
