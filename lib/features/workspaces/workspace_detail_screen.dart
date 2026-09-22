import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api/client.dart';
import '../../core/app_state.dart';
import '../../core/models/harbor_tab.dart';
import '../../core/models/screen.dart';
import '../../core/models/workspace.dart';
import '../../core/speech/harbor_speech_recognizer.dart';

class WorkspaceDetailScreen extends StatefulWidget {
  const WorkspaceDetailScreen({
    super.key,
    required this.workspaceId,
    this.speechRecognizer = const HarborSpeechRecognizer(),
  });

  final String workspaceId;
  final HarborSpeechRecognizer speechRecognizer;

  @override
  State<WorkspaceDetailScreen> createState() => _WorkspaceDetailScreenState();
}

class _WorkspaceDetailScreenState extends State<WorkspaceDetailScreen> {
  static const _pollInterval = Duration(seconds: 1);
  // Live tail. This is re-fetched every second, so it stays small enough that
  // the repeated payload is cheap on a phone connection while still covering
  // more than a screenful.
  static const _livePollLines = 500;
  // Deep history, fetched only when the reader scrolls up. A full-screen
  // program emits many wrapped rows per message, so reaching real history
  // needs a window far larger than anything worth polling every second.
  static const _deepHistoryLines = 17500;
  // Distance from the bottom under which the reader counts as tailing the
  // live output rather than reading back through history.
  static const _bottomAnchorPixels = 120.0;

  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _pollTimer;
  WorkspaceScreen? _screen;
  String? _screenError;
  List<HarborTab> _tabs = const [];
  bool _closingWorkspace = false;
  bool _speechActive = false;
  bool _speechRecognizerStarted = false;
  bool _speechStopRequested = false;
  // While the reader is scrolled up, polling is paused so the text under their
  // finger stays still, and the deep window is loaded once instead.
  bool _readingHistory = false;
  bool _deepFetchInFlight = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshScreen();
      _refreshTabs();
      _pollTimer = Timer.periodic(_pollInterval, (_) {
        // A paused poll keeps both the payload and the scroll position stable
        // for as long as the reader is looking at older output.
        if (_readingHistory) return;
        _refreshScreen();
      });
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _scrollController.removeListener(_onScroll);
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _closingWorkspace) return;
    final position = _scrollController.position;
    final distanceFromBottom = position.maxScrollExtent - position.pixels;
    final tailing = distanceFromBottom <= _bottomAnchorPixels;
    if (!_readingHistory && !tailing) {
      _readingHistory = true;
      _loadDeepHistory();
    } else if (_readingHistory && tailing) {
      _readingHistory = false;
      _refreshScreen();
    }
  }

  /// Page in the desktop's full scrollback once the reader leaves the live
  /// tail. The extra rows are all older, so they land above the current view:
  /// holding the distance to the bottom leaves the reader on the same line.
  Future<void> _loadDeepHistory() async {
    if (_deepFetchInFlight || !mounted || _closingWorkspace) return;
    _deepFetchInFlight = true;
    final anchorFromBottom = _scrollController.hasClients
        ? _scrollController.position.maxScrollExtent -
              _scrollController.position.pixels
        : 0.0;
    try {
      final state = context.read<HarborAppState>();
      final screen = await state.fetchScreen(
        widget.workspaceId,
        lines: _deepHistoryLines,
      );
      if (!mounted) return;
      setState(() {
        _screen = screen;
        _screenError = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        final max = _scrollController.position.maxScrollExtent;
        _scrollController.jumpTo((max - anchorFromBottom).clamp(0.0, max));
      });
    } catch (e) {
      if (mounted) setState(() => _screenError = e.toString());
    } finally {
      _deepFetchInFlight = false;
    }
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
      final screen = await state.fetchScreen(
        widget.workspaceId,
        lines: _livePollLines,
      );
      if (!mounted) return;
      // On the first successful load the view is anchored at the top, so the
      // latest output (at the bottom of the expanded history) would be off
      // screen and the pane looks blank. Force the initial view to the bottom;
      // later polls only follow when the user is already near the bottom.
      final isInitialLoad = _screen == null;
      setState(() {
        _screen = screen;
        _screenError = null;
      });
      if (isInitialLoad) {
        _scrollToBottom();
      } else {
        _maybeScrollToBottom();
      }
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

  /// Jump to the newest output. Used on the initial load so the latest prompt
  /// is visible instead of the top of the scrollback history. The scroll view
  /// is created in the same frame as the first screen, so it may not be
  /// attached on the first post-frame callback; retry once on the next frame.
  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        return;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    });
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

  Future<void> _toggleSpeech(HarborAppState state) async {
    if (_speechActive) {
      if (_speechStopRequested) return;
      setState(() => _speechStopRequested = true);
      if (_speechRecognizerStarted) {
        try {
          await widget.speechRecognizer.stopListening();
        } on PlatformException {
          // The recognizer may already have ended between the tap and call.
        }
      }
      return;
    }

    setState(() {
      _speechActive = true;
      _speechRecognizerStarted = false;
      _speechStopRequested = false;
    });
    try {
      List<String> hints;
      try {
        hints = await state.fetchSpeechHints(widget.workspaceId);
      } catch (_) {
        // Speech remains useful with an older bridge or a temporarily
        // unavailable context endpoint; only contextual biasing is omitted.
        hints = const [];
      }
      if (!mounted || !_speechActive || _speechStopRequested) return;
      // Speech should follow the device language, not the app UI locale.
      // WidgetsApp defaults to en-US when no localization configuration is
      // supplied, even on a Japanese device.
      final locale = WidgetsBinding.instance.platformDispatcher.locale;
      while (mounted && _speechActive && !_speechStopRequested) {
        _speechRecognizerStarted = true;
        try {
          final result = await widget.speechRecognizer.startListening(
            hints: hints,
            languageTag: locale.toLanguageTag(),
          );
          _speechRecognizerStarted = false;
          if (!mounted) return;
          final transcript = result.transcript.trim();
          if (transcript.isNotEmpty) {
            _insertSpeechTranscript(transcript);
          }
        } on PlatformException catch (error) {
          _speechRecognizerStarted = false;
          if (!mounted || _speechStopRequested) return;
          if (_isRecoverableSpeechBoundary(error.code)) {
            await Future<void>.delayed(const Duration(milliseconds: 250));
            continue;
          }
          rethrow;
        }
        if (_speechStopRequested) break;
        // Android SpeechRecognizer ends each request after an utterance. Start
        // another request so the visible session continues until Stop is tapped.
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    } on PlatformException catch (error) {
      if (!mounted || _speechStopRequested) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message ?? 'Speech recognition failed')),
      );
    } catch (error) {
      if (!mounted || _speechStopRequested) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() {
          _speechActive = false;
          _speechRecognizerStarted = false;
          _speechStopRequested = false;
        });
      }
    }
  }

  bool _isRecoverableSpeechBoundary(String code) {
    return code == 'speech_error_6' || code == 'speech_error_7';
  }

  void _insertSpeechTranscript(String transcript) {
    final value = _controller.value;
    final selection = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    final start = selection.start.clamp(0, value.text.length).toInt();
    final end = selection.end.clamp(0, value.text.length).toInt();
    final text = value.text.replaceRange(start, end, transcript);
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + transcript.length),
    );
  }

  static const _legacyForeground = Color(0xFFE6E6E6);

  Color _terminalForeground(WorkspaceScreen screen) {
    final value = parseCssColor(screen.foreground);
    return value != null ? Color(value) : _legacyForeground;
  }

  Color _terminalBackground(WorkspaceScreen screen) {
    final value = parseCssColor(screen.background);
    return value != null ? Color(value) : Colors.black;
  }

  TextSpan _terminalSpans(WorkspaceScreen screen) {
    const base = TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.25);
    final defaultFg = _terminalForeground(screen);
    final slices = screen.styledSlices();
    if (slices.isEmpty) {
      return TextSpan(
        style: base.copyWith(color: defaultFg),
        text: screen.text,
      );
    }
    return TextSpan(
      style: base.copyWith(color: defaultFg),
      children: [
        for (final slice in slices)
          TextSpan(
            text: slice.text,
            style: TextStyle(
              color: _colorOr(slice.fg, defaultFg),
              backgroundColor: _colorOrNull(slice.bg),
            ),
          ),
      ],
    );
  }

  Color _colorOr(String? raw, Color fallback) {
    final value = parseCssColor(raw);
    return value != null ? Color(value) : fallback;
  }

  Color? _colorOrNull(String? raw) {
    final value = parseCssColor(raw);
    return value != null ? Color(value) : null;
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
          child: Text.rich(_terminalSpans(_screen!)),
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
        title: Text(workspace?.displayTitle ?? 'Workspace'),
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
                Expanded(
                  child: Container(
                    width: double.infinity,
                    color: _screen != null
                        ? _terminalBackground(_screen!)
                        : Colors.black,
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
                            minLines: 2,
                            maxLines: 2,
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
                            Expanded(
                              child: Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  IconButton.filledTonal(
                                    key: const ValueKey('left-key'),
                                    onPressed: state.busy
                                        ? null
                                        : () => _sendKey(
                                            state,
                                            workspace,
                                            HarborTerminalKey.left,
                                          ),
                                    icon: const Icon(Icons.keyboard_arrow_left),
                                  ),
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
                                  IconButton.filledTonal(
                                    key: const ValueKey('right-key'),
                                    onPressed: state.busy
                                        ? null
                                        : () => _sendKey(
                                            state,
                                            workspace,
                                            HarborTerminalKey.right,
                                          ),
                                    icon: const Icon(
                                      Icons.keyboard_arrow_right,
                                    ),
                                  ),
                                  IconButton.filledTonal(
                                    key: const ValueKey('escape-key'),
                                    tooltip: 'Send Escape',
                                    onPressed: state.busy
                                        ? null
                                        : () => _sendKey(
                                            state,
                                            workspace,
                                            HarborTerminalKey.escape,
                                          ),
                                    icon: const Text(
                                      'ESC',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  IconButton.filledTonal(
                                    key: const ValueKey('ctrl-c-key'),
                                    tooltip: 'Send Ctrl-C',
                                    onPressed: state.busy
                                        ? null
                                        : () => _sendKey(
                                            state,
                                            workspace,
                                            HarborTerminalKey.ctrlC,
                                          ),
                                    icon: const Text(
                                      '^C',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  IconButton.filledTonal(
                                    key: const ValueKey('space-key'),
                                    tooltip: 'Send Space',
                                    onPressed: state.busy
                                        ? null
                                        : () => _sendKey(
                                            state,
                                            workspace,
                                            HarborTerminalKey.space,
                                          ),
                                    icon: const Text(
                                      'SPC',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  IconButton.filledTonal(
                                    key: const ValueKey('tab-key'),
                                    tooltip: 'Send Tab',
                                    onPressed: state.busy
                                        ? null
                                        : () => _sendKey(
                                            state,
                                            workspace,
                                            HarborTerminalKey.tab,
                                          ),
                                    icon: const Text(
                                      'Tab',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  IconButton.filledTonal(
                                    key: const ValueKey('shift-tab-key'),
                                    tooltip: 'Send Shift+Tab',
                                    onPressed: state.busy
                                        ? null
                                        : () => _sendKey(
                                            state,
                                            workspace,
                                            HarborTerminalKey.shiftTab,
                                          ),
                                    icon: const Text(
                                      '⇧⇥',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  IconButton.filled(
                                    key: const ValueKey('speech-input'),
                                    tooltip: _speechStopRequested
                                        ? 'Finishing speech input'
                                        : _speechActive
                                        ? 'Stop listening'
                                        : 'Speak instruction',
                                    onPressed:
                                        state.busy || _speechStopRequested
                                        ? null
                                        : () => _toggleSpeech(state),
                                    style: _speechActive
                                        ? IconButton.styleFrom(
                                            backgroundColor: Colors.redAccent,
                                            foregroundColor: Colors.white,
                                          )
                                        : null,
                                    icon: Icon(
                                      _speechStopRequested
                                          ? Icons.hourglass_top
                                          : _speechActive
                                          ? Icons.stop
                                          : Icons.mic_none,
                                    ),
                                  ),
                                ],
                              ),
                            ),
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
