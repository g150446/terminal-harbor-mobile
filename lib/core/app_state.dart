import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'api/client.dart';
import 'discovery/harbor_discovery.dart';
import 'models/screen.dart';
import 'models/harbor_tab.dart';
import 'models/workspace.dart';
import 'pairing/pair_uri.dart';
import 'storage/credentials.dart';

enum AppPhase { deviceList, pairing, connecting, ready }

class HarborAppState extends ChangeNotifier {
  HarborAppState({
    HarborApiClient? client,
    CredentialStore? store,
    HarborDiscovery? discovery,
  }) : _client = client ?? HarborApiClient(),
       _store = store ?? CredentialStore(),
       _discovery = discovery ?? const HarborDiscovery();

  final HarborApiClient _client;
  final CredentialStore _store;
  final HarborDiscovery _discovery;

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
          .where(
            (device) =>
                (creds.serverId != null && device.serverId == creds.serverId) ||
                device.baseUrl == creds.baseUrl,
          )
          .firstOrNull;
      final endpoints = <HarborEndpoint>{
        ...payload.endpoints,
        ...creds.endpoints,
        HarborEndpoint(
          kind:
              payload.endpoints
                  .where((endpoint) => endpoint.url == creds.baseUrl)
                  .map((endpoint) => endpoint.kind)
                  .firstOrNull ??
              EndpointKind.legacy,
          url: creds.baseUrl,
        ),
      }.toList(growable: false);
      var device = PairedDevice(
        id: existing?.id ?? const Uuid().v4(),
        baseUrl: creds.baseUrl,
        deviceToken: creds.deviceToken,
        serverId: creds.serverId,
        clientId: creds.clientId,
        authMode: creds.authMode,
        endpoints: endpoints,
        lastSuccessfulEndpoint: endpoints
            .where((endpoint) => endpoint.url == creds.baseUrl)
            .firstOrNull,
        allowLanFallback: endpoints
            .where((endpoint) => endpoint.url == creds.baseUrl)
            .any(
              (endpoint) =>
                  endpoint.kind == EndpointKind.lan ||
                  endpoint.kind == EndpointKind.legacy,
            ),
        deviceName: existing?.deviceName,
        hostName: existing?.hostName,
      );
      await _store.upsert(device);
      _replaceDevice(device);

      final session = await _client.checkSession();
      device = device.copyWith(
        deviceName: session.deviceName,
        hostName: session.hostName,
        serverId: session.serverId,
        clientId: session.clientId,
        endpoints: session.endpoints.isEmpty
            ? device.endpoints
            : session.endpoints,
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

  Future<void> connectToDevice(
    PairedDevice device, {
    Future<bool> Function()? confirmLanFallback,
  }) async {
    activeDevice = device;
    phase = AppPhase.connecting;
    error = null;
    deviceErrors.remove(device.id);
    notifyListeners();
    try {
      Object? lastError;
      HarborSession? session;
      HarborEndpoint? connectedEndpoint;
      bool? lanAllowed;
      Future<void> tryCandidates(List<HarborEndpoint> candidates) async {
        for (final endpoint in candidates) {
          if (session != null) return;
          final isLan = endpoint.kind == EndpointKind.lan;
          if (isLan && !device.allowLanFallback) {
            lanAllowed ??= await confirmLanFallback?.call() ?? false;
            if (lanAllowed != true) continue;
          }
          try {
            _client.setCredentials(device.credentialsFor(endpoint));
            if (device.authMode == HarborAuthMode.hmac) {
              final identity = await _client.checkIdentity().timeout(
                const Duration(seconds: 2),
              );
              if (identity.serverId != device.serverId) {
                throw HarborApiException('Mac identity did not match');
              }
            }
            session = await _client.checkSession().timeout(
              const Duration(seconds: 2),
            );
            connectedEndpoint = endpoint;
            break;
          } catch (e) {
            lastError = e;
            _client.setCredentials(null);
          }
        }
      }

      final savedCandidates = device.effectiveEndpoints;
      await tryCandidates(
        savedCandidates
            .where(
              (endpoint) =>
                  endpoint.kind == EndpointKind.tailscaleHttps ||
                  endpoint.kind == EndpointKind.tailscaleDirect,
            )
            .toList(),
      );
      final lastSuccessful = device.lastSuccessfulEndpoint;
      if (session == null &&
          lastSuccessful != null &&
          (lastSuccessful.kind == EndpointKind.lan ||
              lastSuccessful.kind == EndpointKind.legacy)) {
        await tryCandidates([lastSuccessful]);
      }
      if (session == null && device.serverId != null) {
        try {
          final discovered = await _discovery.findServer(device.serverId!);
          await tryCandidates(discovered);
        } catch (e) {
          lastError = e;
        }
      }
      if (session == null) {
        await tryCandidates(
          savedCandidates
              .where(
                (endpoint) =>
                    endpoint.kind == EndpointKind.lan ||
                    endpoint.kind == EndpointKind.legacy,
              )
              .where((endpoint) => endpoint != lastSuccessful)
              .toList(),
        );
      }
      if (session == null || connectedEndpoint == null) {
        throw lastError ?? HarborApiException('Mac is unavailable');
      }
      final connectedSession = session!;
      final successfulEndpoint = connectedEndpoint!;
      var updated = device.copyWith(
        deviceName: connectedSession.deviceName,
        hostName: connectedSession.hostName,
        serverId: connectedSession.serverId,
        clientId: connectedSession.clientId,
        endpoints: connectedSession.endpoints.isEmpty
            ? device.endpoints
            : connectedSession.endpoints,
        lastSuccessfulEndpoint: successfulEndpoint,
        allowLanFallback:
            device.allowLanFallback ||
            successfulEndpoint.kind == EndpointKind.lan,
      );
      if (updated.authMode == HarborAuthMode.legacyBearer &&
          connectedSession.serverId != null &&
          connectedSession.clientId != null) {
        updated = updated.copyWith(authMode: HarborAuthMode.hmac);
        _client.setCredentials(updated.credentialsFor(successfulEndpoint));
      }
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

  Future<HarborWorkspace> createWorkspace({String? root}) async {
    final normalizedRoot = root?.trim();
    busy = true;
    error = null;
    notifyListeners();
    try {
      final workspace = await _client.createWorkspace(
        root: normalizedRoot == null || normalizedRoot.isEmpty
            ? null
            : normalizedRoot,
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      workspaces = await _client.listWorkspaces();
      return workspaces.where((item) => item.id == workspace.id).firstOrNull ??
          workspace;
    } catch (e) {
      error = e.toString();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<List<HarborTab>> listTabs(String workspaceId) =>
      _client.listTabs(workspaceId);

  Future<List<HarborTab>> createTab(String workspaceId) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _client.createTab(workspaceId);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await refreshWorkspaces();
      return await _client.listTabs(workspaceId);
    } catch (e) {
      error = e.toString();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<List<HarborTab>> activateTab(String workspaceId, String tabId) async {
    await _client.activateTab(workspaceId, tabId);
    await refreshWorkspaces();
    return _client.listTabs(workspaceId);
  }

  Future<List<HarborTab>> closeTab(String workspaceId, String tabId) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _client.closeTab(workspaceId, tabId);
      await refreshWorkspaces();
      return await _client.listTabs(workspaceId);
    } catch (e) {
      error = e.toString();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> closeWorkspace(String workspaceId) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _client.closeWorkspace(workspaceId);
      workspaces = workspaces
          .where((workspace) => workspace.id != workspaceId)
          .toList(growable: false);
      try {
        workspaces = await _client.listWorkspaces();
      } catch (_) {
        // The last workspace may close the final desktop window. Keep the
        // confirmed local removal visible even if the bridge disappears.
      }
    } catch (e) {
      error = e.toString();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> sendInstruction(
    HarborWorkspace workspace,
    String text, {
    bool submit = true,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty && !submit) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _client.sendInstruction(workspace.id, trimmed, submit: submit);
      await refreshWorkspaces();
    } catch (e) {
      error = e.toString();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> sendKey(HarborWorkspace workspace, HarborTerminalKey key) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _client.sendKey(workspace.id, key);
    } catch (e) {
      error = e.toString();
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<List<String>> fetchSpeechHints(String workspaceId) {
    return _client.fetchSpeechHints(workspaceId);
  }

  /// Fetch the workspace's terminal screen. Does not toggle [busy] so it can
  /// be used for background polling.
  Future<WorkspaceScreen> fetchScreen(String workspaceId, {int lines = 60}) {
    return _client.fetchScreen(workspaceId, lines: lines);
  }

  void _replaceDevice(PairedDevice device) {
    final devices = pairedDevices
        .where(
          (item) =>
              item.id != device.id &&
              (device.serverId == null || item.serverId != device.serverId) &&
              (device.serverId != null || item.baseUrl != device.baseUrl),
        )
        .toList();
    devices.add(device);
    pairedDevices = List.unmodifiable(devices);
  }
}
