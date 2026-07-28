import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/models/workspace.dart';

class WorkspaceDetailScreen extends StatefulWidget {
  const WorkspaceDetailScreen({super.key, required this.workspaceId});

  final String workspaceId;

  @override
  State<WorkspaceDetailScreen> createState() => _WorkspaceDetailScreenState();
}

class _WorkspaceDetailScreenState extends State<WorkspaceDetailScreen> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  HarborWorkspace? _find(HarborAppState state) {
    for (final ws in state.workspaces) {
      if (ws.id == widget.workspaceId) return ws;
    }
    return null;
  }

  Future<void> _send(HarborAppState state, HarborWorkspace workspace) async {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    try {
      await state.sendInstruction(workspace, text);
      _controller.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Instruction sent')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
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
                      if (workspace.root != null) workspace.root!,
                      if (workspace.process != null) 'Agent: ${workspace.process}',
                      if (workspace.message != null) workspace.message!,
                    ].join('\n'),
                  ),
                  isThreeLine: true,
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Send an instruction to the active pane in this workspace '
                    '(for AI agents waiting for input).',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      controller: _controller,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      decoration: const InputDecoration(
                        hintText: 'Type instruction…',
                        border: OutlineInputBorder(),
                        alignLabelWithHint: true,
                      ),
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: state.busy
                                ? null
                                : () => _send(state, workspace),
                            icon: const Icon(Icons.send),
                            label: const Text('Send'),
                          ),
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
