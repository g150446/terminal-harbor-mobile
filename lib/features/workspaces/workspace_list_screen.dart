import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import 'workspace_detail_screen.dart';

class WorkspaceListScreen extends StatelessWidget {
  const WorkspaceListScreen({super.key});

  Future<void> _createWorkspace(BuildContext context) async {
    final state = context.read<HarborAppState>();
    final selectedRoot = state.workspaces
        .where((workspace) => workspace.selected)
        .map((workspace) => workspace.root)
        .whereType<String>()
        .firstOrNull;
    var rootValue = selectedRoot ?? '';
    final root = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('New workspace'),
        content: TextFormField(
          initialValue: rootValue,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Folder on Mac',
            hintText: '/Users/name/projects/project',
            helperText: 'Leave blank to use the current workspace folder.',
          ),
          onChanged: (value) => rootValue = value,
          onFieldSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(rootValue),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (root == null || !context.mounted) return;
    try {
      final workspace = await state.createWorkspace(root: root);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Created ${workspace.name}')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<HarborAppState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Workspaces'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: state.busy
                ? null
                : () async {
                    try {
                      await state.refreshWorkspaces();
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(e.toString())));
                      }
                    }
                  },
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Switch device',
            onPressed: state.showDeviceList,
            icon: const Icon(Icons.devices),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => state.refreshWorkspaces(),
        child: state.workspaces.isEmpty
            ? ListView(
                children: [
                  const SizedBox(height: 120),
                  Center(
                    child: Text(
                      state.busy
                          ? 'Loading…'
                          : 'No workspaces yet.\nTap + to create one.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  if (state.error != null)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        state.error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              )
            : ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: state.workspaces.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final ws = state.workspaces[index];
                  final agent = ws.agentLabel;
                  final summary = ws.summaryLabel;
                  final detail = [
                    if (agent != null) '  $agent',
                    if (agent != null && summary != null) '  $summary',
                  ].join('\n');
                  return ListTile(
                    selected: ws.selected,
                    selectedTileColor: const Color(0xFF06292E),
                    title: Text(
                      '${ws.activity.glyph}  ${ws.displayTitle}',
                      style: TextStyle(
                        color: ws.selected
                            ? const Color(0xFF1FB8A3)
                            : const Color(0xFFD6E3E8),
                      ),
                    ),
                    subtitle: detail.isEmpty
                        ? null
                        : Text(
                            detail,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Color(0xFF6B808A)),
                          ),
                    trailing: ws.selected
                        ? const Icon(
                            Icons.check_circle,
                            color: Color(0xFF1FB8A3),
                          )
                        : const Icon(Icons.chevron_right),
                    onTap: () async {
                      try {
                        if (!ws.selected) {
                          await state.activate(ws);
                        }
                        if (!context.mounted) return;
                        final updated = state.workspaces.firstWhere(
                          (item) => item.id == ws.id,
                          orElse: () => ws,
                        );
                        await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                WorkspaceDetailScreen(workspaceId: updated.id),
                          ),
                        );
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(
                            context,
                          ).showSnackBar(SnackBar(content: Text(e.toString())));
                        }
                      }
                    },
                  );
                },
              ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: state.busy ? null : () => _createWorkspace(context),
        icon: const Icon(Icons.add),
        label: const Text('New workspace'),
      ),
    );
  }
}
