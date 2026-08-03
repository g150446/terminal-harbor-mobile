import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api/client.dart';
import '../../core/app_state.dart';
import '../../core/models/harbor_tab.dart';
import '../../core/models/screen.dart';
import '../../core/models/workspace.dart';

class WorkspaceDetailScreen extends StatefulWidget {
  const WorkspaceDetailScreen({super.key, required this.workspaceId});

  final String workspaceId;

  @override
  State<WorkspaceDetailScreen> createState() => _WorkspaceDetailScreenState();
}

class _WorkspaceDetailScreenState extends State<WorkspaceDetailScreen> {
  static const _pollInterval = Duration(seconds: 1);

  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _pollTimer;
  WorkspaceScreen? _screen;
  String? _screenError;
  List<HarborTab> _tabs = const [];
  bool _closingWorkspace = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshScreen();
      _refreshTabs();
      _pollTimer = Timer.periodic(_pollInterval, (_) => _refreshScreen());
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  HarborWorkspace? _find(HarborAppState state) {
    for (final ws in state.workspaces) {
      if (ws.id == widget.workspaceId) return ws;
    }
    return null;
  }

  Future<void> _refreshScreen() async {
    if (!mounted || _closingWorkspace) return;
    final state = context.read<HarborAppState>();
    try {
      final screen = await state.fetchScreen(widget.workspaceId);
      if (!mounted) return;
      setState(() {
        _screen = screen;
        _screenError = null;
      });
      _maybeScrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() => _screenError = e.toString());
    }
  }

  Future<void> _refreshTabs() async {
    if (!mounted || _closingWorkspace) return;
    final state = context.read<HarborAppState>();
    try {
      final tabs = await state.listTabs(widget.workspaceId);
      if (mounted) setState(() => _tabs = tabs);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _createTab(HarborAppState state) async {
    try {
      final tabs = await state.createTab(widget.workspaceId);
      if (!mounted) return;
      setState(() => _tabs = tabs);
      await _refreshScreen();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<bool> _confirmCloseTab(HarborTab tab) async {
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Close tab?'),
            content: Text(
              'Close "${tab.title}" and terminate all processes in its '
              '${tab.paneCount == 1 ? 'pane' : '${tab.paneCount} panes'}?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Close tab'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _closeTab(HarborAppState state, HarborTab tab) async {
    if (!await _confirmCloseTab(tab) || !mounted) return;
    try {
      final tabs = await state.closeTab(widget.workspaceId, tab.id);
      if (!mounted) return;
      setState(() => _tabs = tabs);
      await _refreshScreen();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _activateTab(HarborAppState state, HarborTab tab) async {
    if (tab.selected) return;
    try {
      final tabs = await state.activateTab(widget.workspaceId, tab.id);
      if (!mounted) return;
      setState(() => _tabs = tabs);
      await _refreshScreen();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _showTabs(HarborAppState state) async {
    await _refreshTabs();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: SizedBox(
            height: 420,
            child: Column(
              children: [
                ListTile(
                  title: const Text('Tabs'),
                  trailing: FilledButton.icon(
                    onPressed: state.busy
                        ? null
                        : () async {
                            await _createTab(state);
                            if (sheetContext.mounted) setSheetState(() {});
                          },
                    icon: const Icon(Icons.add),
                    label: const Text('New tab'),
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.builder(
                    itemCount: _tabs.length,
                    itemBuilder: (context, index) {
                      final tab = _tabs[index];
                      return ListTile(
                        leading: Icon(
                          tab.selected
                              ? Icons.check_circle
                              : Icons.tab_outlined,
                        ),
                        title: Text(tab.title),
                        subtitle: Text(
                          '${tab.paneCount} ${tab.paneCount == 1 ? 'pane' : 'panes'}',
                        ),
                        onTap: () async {
                          await _activateTab(state, tab);
                          if (sheetContext.mounted) setSheetState(() {});
                        },
                        trailing: IconButton(
                          tooltip: _tabs.length == 1
                              ? 'Close the workspace to close its last tab'
                              : 'Close tab',
                          onPressed: state.busy || _tabs.length == 1
                              ? null
                              : () async {
                                  await _closeTab(state, tab);
                                  if (sheetContext.mounted) {
                                    setSheetState(() {});
                                  }
                                },
                          icon: const Icon(Icons.close),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _closeWorkspace(
    HarborAppState state,
    HarborWorkspace workspace,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Close workspace?'),
        content: Text(
          'Close "${workspace.name}", all ${_tabs.length} tabs, and terminate '
          'every process in this workspace? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Close workspace'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _closingWorkspace = true);
    try {
      await state.closeWorkspace(widget.workspaceId);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _closingWorkspace = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  /// Keep the view pinned to the bottom only when the user is already near
  /// the bottom, so manual scrolling up is not yanked away on each poll.
  void _maybeScrollToBottom() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final distanceFromBottom = position.maxScrollExtent - position.pixels;
    if (distanceFromBottom > 120) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send(
    HarborAppState state,
    HarborWorkspace workspace, {
    required bool submit,
  }) async {
    final text = _controller.text;
    if (text.trim().isEmpty && !submit) return;
    try {
      await state.sendInstruction(workspace, text, submit: submit);
      _controller.clear();
      // Give the pane a moment to echo the command before refreshing.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await _refreshScreen();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _sendKey(
    HarborAppState state,
    HarborWorkspace workspace,
    HarborTerminalKey key,
  ) async {
    try {
      await state.sendKey(workspace, key);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await _refreshScreen();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Widget _buildTerminalView() {
    final text = _screen?.text;
    final Widget child;
    if (text == null) {
      child = Text(
        _screenError ?? 'Loading…',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: 'monospace',
          color: _screenError != null ? Colors.redAccent : Colors.white54,
        ),
      );
    } else if (text.isEmpty) {
      child = const Text(
        '(no output yet)',
        textAlign: TextAlign.center,
        style: TextStyle(fontFamily: 'monospace', color: Colors.white54),
      );
    } else {
      return SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.all(8),
        child: SizedBox(
          width: double.infinity,
          child: Text(
            text,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              height: 1.25,
              color: Color(0xFFE6E6E6),
            ),
          ),
        ),
      );
    }
    return Center(child: child);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<HarborAppState>();
    final workspace = _find(state);

    return Scaffold(
      appBar: AppBar(
        title: Text(workspace?.name ?? 'Workspace'),
        actions: [
          IconButton(
            tooltip: 'New tab',
            onPressed: state.busy ? null : () => _createTab(state),
            icon: const Icon(Icons.add_box_outlined),
          ),
          IconButton(
            tooltip: 'Manage tabs',
            onPressed: state.busy ? null : () => _showTabs(state),
            icon: Badge(
              label: Text('${_tabs.length}'),
              child: const Icon(Icons.tab),
            ),
          ),
          IconButton(
            onPressed: state.busy
                ? null
                : () async {
                    try {
                      await state.refreshWorkspaces();
                    } catch (_) {}
                  },
            icon: const Icon(Icons.refresh),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'close' && workspace != null) {
                _closeWorkspace(state, workspace);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'close',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.delete_outline),
                  title: Text('Close workspace'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: workspace == null
          ? const Center(child: Text('Workspace not found'))
          : Column(
              children: [
                ListTile(
                  title: Text(workspace.name),
                  subtitle: Text(
                    [
                      'Status: ${workspace.activity.label}',
                      if (workspace.process != null)
                        'Agent: ${workspace.process}',
                      if (workspace.message != null) workspace.message!,
                    ].join('\n'),
                  ),
                  dense: true,
                ),
                const Divider(height: 1),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    color: Colors.black,
                    child: _buildTerminalView(),
                  ),
                ),
                const Divider(height: 1),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Focus(
                          onKeyEvent: (node, event) {
                            if (event is! KeyDownEvent ||
                                (event.logicalKey != LogicalKeyboardKey.enter &&
                                    event.logicalKey !=
                                        LogicalKeyboardKey.numpadEnter)) {
                              return KeyEventResult.ignored;
                            }
                            // While the IME is composing (e.g. Japanese
                            // conversion), let Enter confirm the composition
                            // instead of sending.
                            final composing = _controller.value.composing;
                            if (composing.isValid && !composing.isCollapsed) {
                              return KeyEventResult.ignored;
                            }
                            _send(state, workspace, submit: true);
                            return KeyEventResult.handled;
                          },
                          child: TextField(
                            controller: _controller,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) =>
                                _send(state, workspace, submit: true),
                            decoration: const InputDecoration(
                              hintText: 'Type instruction…',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            IconButton.filledTonal(
                              key: const ValueKey('up-key'),
                              onPressed: state.busy
                                  ? null
                                  : () => _sendKey(
                                      state,
                                      workspace,
                                      HarborTerminalKey.up,
                                    ),
                              icon: const Icon(Icons.keyboard_arrow_up),
                            ),
                            IconButton.filledTonal(
                              key: const ValueKey('down-key'),
                              onPressed: state.busy
                                  ? null
                                  : () => _sendKey(
                                      state,
                                      workspace,
                                      HarborTerminalKey.down,
                                    ),
                              icon: const Icon(Icons.keyboard_arrow_down),
                            ),
                            const Spacer(),
                            ValueListenableBuilder<TextEditingValue>(
                              valueListenable: _controller,
                              builder: (context, value, _) => IconButton(
                                key: const ValueKey('send-without-enter'),
                                onPressed:
                                    state.busy || value.text.trim().isEmpty
                                    ? null
                                    : () => _send(
                                        state,
                                        workspace,
                                        submit: false,
                                      ),
                                icon: const Icon(Icons.send_outlined),
                              ),
                            ),
                            IconButton.filled(
                              key: const ValueKey('send-with-enter'),
                              onPressed: state.busy
                                  ? null
                                  : () => _send(state, workspace, submit: true),
                              icon: const Icon(Icons.keyboard_return),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
