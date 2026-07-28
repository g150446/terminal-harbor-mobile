import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshScreen();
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
    if (!mounted) return;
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

  Future<void> _send(HarborAppState state, HarborWorkspace workspace) async {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    try {
      await state.sendInstruction(workspace, text);
      _controller.clear();
      // Give the pane a moment to echo the command before refreshing.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await _refreshScreen();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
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
            onPressed: state.busy
                ? null
                : () async {
                    try {
                      await state.refreshWorkspaces();
                    } catch (_) {}
                  },
            icon: const Icon(Icons.refresh),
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
                    child: Row(
                      children: [
                        Expanded(
                          child: Focus(
                            onKeyEvent: (node, event) {
                              if (event is! KeyDownEvent ||
                                  (event.logicalKey !=
                                          LogicalKeyboardKey.enter &&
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
                              _send(state, workspace);
                              return KeyEventResult.handled;
                            },
                            child: TextField(
                              controller: _controller,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _send(state, workspace),
                              decoration: const InputDecoration(
                                hintText: 'Type instruction…',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          onPressed: state.busy
                              ? null
                              : () => _send(state, workspace),
                          icon: const Icon(Icons.send),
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
