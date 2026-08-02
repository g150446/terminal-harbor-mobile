import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:terminal_harbor_mobile/app.dart';
import 'package:terminal_harbor_mobile/core/app_state.dart';
import 'package:terminal_harbor_mobile/core/models/workspace.dart';
import 'package:terminal_harbor_mobile/core/storage/credentials.dart';
import 'package:terminal_harbor_mobile/features/workspaces/workspace_list_screen.dart';

void main() {
  testWidgets('opens on the paired device list without searching', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => HarborAppState(store: _FakeCredentialStore()),
        child: const TerminalHarborApp(),
      ),
    );

    expect(find.text('Paired devices'), findsOneWidget);
    expect(find.text('Searching for a paired device…'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('No paired devices'), findsOneWidget);
  });

  testWidgets('shows device and host names for every paired Mac', (
    tester,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => HarborAppState(
          store: _FakeCredentialStore(const [
            PairedDevice(
              id: 'one',
              baseUrl: 'http://192.168.1.10:7780',
              deviceToken: 'one-token',
              deviceName: 'Office Mac',
              hostName: 'office-mac.local',
            ),
            PairedDevice(
              id: 'two',
              baseUrl: 'http://192.168.1.20:7780',
              deviceToken: 'two-token',
              deviceName: 'Home Mac',
              hostName: 'home-mac.local',
            ),
          ]),
        ),
        child: const TerminalHarborApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Office Mac'), findsOneWidget);
    expect(find.text('office-mac.local'), findsOneWidget);
    expect(find.text('Home Mac'), findsOneWidget);
    expect(find.text('home-mac.local'), findsOneWidget);
  });

  testWidgets('closing the new workspace dialog keeps input valid', (
    tester,
  ) async {
    final state = HarborAppState(store: _FakeCredentialStore())
      ..workspaces = const [
        HarborWorkspace(
          id: 'workspace-1',
          name: 'Project',
          root: '/Users/test/project',
          activity: WorkspaceActivity.idle,
          selected: true,
        ),
      ];
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: WorkspaceListScreen()),
      ),
    );

    await tester.tap(find.text('New workspace'));
    await tester.pumpAndSettle();
    expect(find.text('Folder on Mac'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('New workspace'), findsOneWidget);
  });
}

class _FakeCredentialStore extends CredentialStore {
  _FakeCredentialStore([this.devices = const []]);

  final List<PairedDevice> devices;

  @override
  Future<List<PairedDevice>> loadAll() async => devices;
}
