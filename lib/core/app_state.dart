import 'package:flutter/foundation.dart';

import 'api/client.dart';
import 'models/screen.dart';
import 'models/workspace.dart';
import 'pairing/pair_uri.dart';
import 'storage/credentials.dart';

enum AppPhase { loading, needsPairing, ready }

class HarborAppState extends ChangeNotifier {
  HarborAppState({
    HarborApiClient? client,
    CredentialStore? store,
  })  : _client = client ?? HarborApiClient(),
        _store = store ?? CredentialStore();

  final HarborApiClient _client;
  final CredentialStore _store;

  AppPhase phase = AppPhase.loading;
  List<HarborWorkspace> workspaces = const [];
  String? error;
  bool busy = false;

  Future<void> bootstrap() async {
    phase = AppPhase.loading;
    error = null;
    notifyListeners();
    try {
      final creds = await _store.load();
      if (creds == null) {
        phase = AppPhase.needsPairing;
        notifyListeners();
        return;
      }
      _client.setCredentials(creds);
      await _client.checkSession();
      await refreshWorkspaces();
      phase = AppPhase.ready;
    } catch (e) {
      error = e.toString();
      phase = AppPhase.needsPairing;
    }
    notifyListeners();
  }

  Future<void> pairWithUri(String raw, {String? deviceName}) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      final payload = PairPayload.parse(raw);
      final creds = await _client.pair(payload, deviceName: deviceName);
      await _store.save(creds);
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

  Future<void> disconnect() async {
    await _store.clear();
    _client.setCredentials(null);
    workspaces = const [];
    phase = AppPhase.needsPairing;
    error = null;
    notifyListeners();
  }
}
