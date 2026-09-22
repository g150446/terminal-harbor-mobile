import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:terminal_harbor_mobile/app.dart';
import 'package:terminal_harbor_mobile/core/api/client.dart';
import 'package:terminal_harbor_mobile/core/app_state.dart';
import 'package:terminal_harbor_mobile/core/models/harbor_tab.dart';
import 'package:terminal_harbor_mobile/core/models/screen.dart';
import 'package:terminal_harbor_mobile/core/models/workspace.dart';
import 'package:terminal_harbor_mobile/core/storage/credentials.dart';
import 'package:terminal_harbor_mobile/features/workspaces/workspace_detail_screen.dart';
import 'package:terminal_harbor_mobile/features/workspaces/workspace_list_screen.dart';

void main() {
  const textScaleChannel = MethodChannel('ai.terminalharbor/text_scale');
  const speechChannel = MethodChannel('ai.terminalharbor/speech');

  testWidgets('native volume-key updates scale all app text', (tester) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(textScaleChannel, (call) async {
      if (call.method == 'getTextScale') return 1.0;
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(textScaleChannel, null);
    });

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => HarborAppState(store: _FakeCredentialStore()),
        child: const TerminalHarborApp(),
      ),
    );
    await tester.pumpAndSettle();

    final label = find.text('No paired devices');
    expect(MediaQuery.textScalerOf(tester.element(label)).scale(10), 10);

    await messenger.handlePlatformMessage(
      textScaleChannel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('textScaleChanged', 1.3),
      ),
      (_) {},
    );
    await tester.pump();

    expect(MediaQuery.textScalerOf(tester.element(label)).scale(10), 13);
  });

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

  testWidgets('workspace rows match the Mac sidebar contract', (tester) async {
    final state = HarborAppState(store: _FakeCredentialStore())
      ..workspaces = const [
        HarborWorkspace(
          id: 'workspace-1',
          name: 'harbor',
          directory: 'terminal-harbor',
          activity: WorkspaceActivity.running,
          process: 'zsh',
          message: 'should-not-show',
          agent: 'Claude',
          summary: 'Fixing the parser',
          selected: true,
        ),
        HarborWorkspace(
          id: 'workspace-2',
          name: 'harbor 2',
          directory: 'dotfiles',
          activity: WorkspaceActivity.idle,
          process: 'zsh',
          selected: false,
        ),
      ];
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: WorkspaceListScreen()),
      ),
    );

    expect(find.text('●  terminal-harbor'), findsOneWidget);
    expect(find.text('  Claude\n  Fixing the parser'), findsOneWidget);
    expect(find.text('○  dotfiles'), findsOneWidget);
    expect(find.text('harbor'), findsNothing);
    expect(find.textContaining('zsh'), findsNothing);
    expect(find.text('Idle'), findsNothing);
    expect(find.text('Running'), findsNothing);
  });

  testWidgets('tab and workspace close actions require confirmation', (
    tester,
  ) async {
    final state =
        HarborAppState(
            client: _FakeWorkspaceClient(),
            store: _FakeCredentialStore(),
          )
          ..workspaces = const [
            HarborWorkspace(
              id: 'workspace-1',
              name: 'Project',
              activity: WorkspaceActivity.idle,
              selected: true,
            ),
          ];
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(
          home: WorkspaceDetailScreen(workspaceId: 'workspace-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Manage tabs'));
    await tester.pumpAndSettle();
    expect(find.text('shell'), findsOneWidget);
    expect(find.text('agent'), findsOneWidget);

    await tester.tap(find.byTooltip('Close tab').first);
    await tester.pumpAndSettle();
    expect(find.text('Close tab?'), findsOneWidget);
    expect(find.textContaining('terminate all processes'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close workspace'));
    await tester.pumpAndSettle();
    expect(find.text('Close workspace?'), findsOneWidget);
    expect(find.textContaining('This cannot be undone'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('empty send and arrow controls forward terminal keys', (
    tester,
  ) async {
    final client = _FakeWorkspaceClient();
    final state = HarborAppState(client: client, store: _FakeCredentialStore())
      ..workspaces = const [
        HarborWorkspace(
          id: 'workspace-1',
          name: 'Project',
          activity: WorkspaceActivity.idle,
          selected: true,
        ),
      ];
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(
          home: WorkspaceDetailScreen(workspaceId: 'workspace-1'),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('send-with-enter')));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byKey(const ValueKey('left-key')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('right-key')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('up-key')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('down-key')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('escape-key')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('ctrl-c-key')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('space-key')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('tab-key')));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.byKey(const ValueKey('shift-tab-key')));
    await tester.pump(const Duration(milliseconds: 200));

    expect(client.sentInstructions, ['']);
    expect(client.sentKeys, [
      HarborTerminalKey.left,
      HarborTerminalKey.right,
      HarborTerminalKey.up,
      HarborTerminalKey.down,
      HarborTerminalKey.escape,
      HarborTerminalKey.ctrlC,
      HarborTerminalKey.space,
      HarborTerminalKey.tab,
      HarborTerminalKey.shiftTab,
    ]);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('outlined send icon sends text without Enter', (tester) async {
    final client = _FakeWorkspaceClient();
    final state = HarborAppState(client: client, store: _FakeCredentialStore())
      ..workspaces = const [
        HarborWorkspace(
          id: 'workspace-1',
          name: 'Project',
          activity: WorkspaceActivity.idle,
          selected: true,
        ),
      ];
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(
          home: WorkspaceDetailScreen(workspaceId: 'workspace-1'),
        ),
      ),
    );
    await tester.pump();

    final button = find.byKey(const ValueKey('send-without-enter'));
    expect(client.lastRequestedScreenLines, 500);
    expect(
      tester.getBottomLeft(find.byType(TextField)).dy,
      lessThanOrEqualTo(tester.getTopLeft(button).dy),
    );
    expect(tester.widget<IconButton>(button).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'draft');
    await tester.pump();
    expect(tester.widget<IconButton>(button).onPressed, isNotNull);
    await tester.tap(button);
    await tester.pump(const Duration(milliseconds: 350));

    expect(client.sentInstructions, ['draft']);
    expect(client.sentInstructionSubmits, [false]);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('speech recognition inserts a reviewed draft without sending', (
    tester,
  ) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final secondResult = Completer<Map<String, Object>>();
    var startCount = 0;
    var stopCount = 0;
    messenger.setMockMethodCallHandler(speechChannel, (call) async {
      if (call.method == 'stopListening') {
        stopCount += 1;
        if (!secondResult.isCompleted) {
          secondResult.complete(<String, Object>{
            'transcript': '',
            'alternatives': <String>[],
            'confidences': <double>[],
          });
        }
        return null;
      }
      expect(call.method, 'startListening');
      startCount += 1;
      final arguments = call.arguments as Map<Object?, Object?>;
      expect(arguments['hints'], contains('client_test.dart'));
      if (startCount == 1) {
        return <String, Object>{
          'transcript': 'client_test.dartのテストを実行して',
          'alternatives': ['client_test.dartのテストを実行して'],
          'confidences': [0.95],
        };
      }
      return secondResult.future;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(speechChannel, null);
    });
    final client = _FakeWorkspaceClient();
    final state = HarborAppState(client: client, store: _FakeCredentialStore())
      ..workspaces = const [
        HarborWorkspace(
          id: 'workspace-1',
          name: 'Project',
          activity: WorkspaceActivity.idle,
          selected: true,
        ),
      ];
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(
          home: WorkspaceDetailScreen(workspaceId: 'workspace-1'),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('speech-input')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.minLines, 2);
    expect(field.maxLines, 2);
    expect(field.controller?.text, 'client_test.dartのテストを実行して');
    expect(client.sentInstructions, isEmpty);
    expect(startCount, 2);

    await tester.tap(find.byKey(const ValueKey('speech-input')));
    await tester.pump();
    expect(stopCount, 1);

    await tester.pumpWidget(const SizedBox());
  });
}

class _FakeCredentialStore extends CredentialStore {
  _FakeCredentialStore([this.devices = const []]);

  final List<PairedDevice> devices;

  @override
  Future<List<PairedDevice>> loadAll() async => devices;
}

class _FakeWorkspaceClient extends HarborApiClient {
  final List<String> sentInstructions = [];
  final List<bool> sentInstructionSubmits = [];
  final List<HarborTerminalKey> sentKeys = [];
  int? lastRequestedScreenLines;

  @override
  Future<List<HarborWorkspace>> listWorkspaces() async => const [
    HarborWorkspace(
      id: 'workspace-1',
      name: 'Project',
      activity: WorkspaceActivity.idle,
      selected: true,
    ),
  ];

  @override
  Future<List<HarborTab>> listTabs(String workspaceId) async => const [
    HarborTab(id: 'tab-1', title: 'shell', selected: true, paneCount: 1),
    HarborTab(id: 'tab-2', title: 'agent', selected: false, paneCount: 1),
  ];

  @override
  Future<WorkspaceScreen> fetchScreen(String id, {int lines = 60}) async {
    lastRequestedScreenLines = lines;
    return const WorkspaceScreen(text: '', lines: 0, altScreen: false);
  }

  @override
  Future<List<String>> fetchSpeechHints(String id) async => const [
    'Codex',
    'client_test.dart',
  ];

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
