import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'api/client.dart';
import 'models/screen.dart';
import 'models/workspace.dart';
import 'pairing/pair_uri.dart';
import 'storage/credentials.dart';

enum AppPhase { deviceList, pairing, connecting, ready }

class HarborAppState extends ChangeNotifier {
  HarborAppState({HarborApiClient? client, CredentialStore? store})
    : _client = client ?? HarborApiClient(),
      _store = store ?? CredentialStore();

  final HarborApiClient _client;
  final CredentialStore _store;

  AppPhase phase = AppPhase.deviceList;
  List<PairedDevice> pairedDevices = const [];
  PairedDevice? activeDevice;
  List<HarborWorkspace> workspaces = const [];
  String? error;
  final Map<String, String> deviceErrors = {};
  bool loadingDevices = true;
  bool busy = false;

  Future<void> bootstrap() async {
    phase = AppPhase.deviceList;
    loadingDevices = true;
    error = null;
    notifyListeners();
    try {
      pairedDevices = await _store.loadAll();
    } catch (e) {
      error = e.toString();
    } finally {
      loadingDevices = false;
      notifyListeners();
    }
  }

  void showPairing() {
    error = null;
    phase = AppPhase.pairing;
    notifyListeners();
  }

  void showDeviceList() {
    _client.setCredentials(null);
    activeDevice = null;
    workspaces = const [];
    error = null;
    busy = false;
    phase = AppPhase.deviceList;
    notifyListeners();
  }

  Future<void> pairWithUri(String raw, {String? deviceName}) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      final payload = PairPayload.parse(raw);
      final creds = await _client.pair(payload, deviceName: deviceName);
      final existing = pairedDevices
          .where((device) => device.baseUrl == creds.baseUrl)
          .firstOrNull;
      var device = PairedDevice(
        id: existing?.id ?? const Uuid().v4(),
        baseUrl: creds.baseUrl,
        deviceToken: creds.deviceToken,
        deviceName: existing?.deviceName,
        hostName: existing?.hostName,
      );
      await _store.upsert(device);
      _replaceDevice(device);

      final session = await _client.checkSession();
      device = device.copyWith(
        deviceName: session.deviceName,
        hostName: session.hostName,
      );
      await _store.upsert(device);
      _replaceDevice(device);
      activeDevice = device;
      await refreshWorkspaces();
      phase = AppPhase.ready;
    } catch (e) {
      error = e.toString();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> connectToDevice(PairedDevice device) async {
    activeDevice = device;
    phase = AppPhase.connecting;
    error = null;
    deviceErrors.remove(device.id);
    _client.setCredentials(device.credentials);
    notifyListeners();
    try {
      final session = await _client.checkSession();
      final updated = device.copyWith(
        deviceName: session.deviceName,
        hostName: session.hostName,
      );
      await _store.upsert(updated);
      _replaceDevice(updated);
      activeDevice = updated;
      await refreshWorkspaces();
      phase = AppPhase.ready;
    } catch (e) {
      final message = e.toString();
      error = message;
      deviceErrors[device.id] = message;
      _client.setCredentials(null);
      activeDevice = null;
      workspaces = const [];
      phase = AppPhase.deviceList;
    }
    notifyListeners();
  }

  Future<void> removeDevice(PairedDevice device) async {
    await _store.remove(device.id);
    pairedDevices = pairedDevices
        .where((item) => item.id != device.id)
        .toList(growable: false);
    deviceErrors.remove(device.id);
    notifyListeners();
  }

  Future<void> refreshWorkspaces() async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      workspaces = await _client.listWorkspaces();
    } catch (e) {
      error = e.toString();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> activate(HarborWorkspace workspace) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _client.activateWorkspace(workspace.id);
      await refreshWorkspaces();
    } catch (e) {
      error = e.toString();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> sendInstruction(HarborWorkspace workspace, String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _client.sendInstruction(workspace.id, trimmed);
      await refreshWorkspaces();
    } catch (e) {
      error = e.toString();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Fetch the workspace's terminal screen. Does not toggle [busy] so it can
  /// be used for background polling.
  Future<WorkspaceScreen> fetchScreen(String workspaceId, {int lines = 60}) {
    return _client.fetchScreen(workspaceId, lines: lines);
  }

  void _replaceDevice(PairedDevice device) {
    final devices = pairedDevices
        .where((item) => item.id != device.id && item.baseUrl != device.baseUrl)
        .toList();
    devices.add(device);
    pairedDevices = List.unmodifiable(devices);
  }
}
