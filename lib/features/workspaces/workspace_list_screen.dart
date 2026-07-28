import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/models/workspace.dart';
import 'workspace_detail_screen.dart';

class WorkspaceListScreen extends StatelessWidget {
  const WorkspaceListScreen({super.key});

  Color _activityColor(BuildContext context, WorkspaceActivity activity) {
    final scheme = Theme.of(context).colorScheme;
    switch (activity) {
      case WorkspaceActivity.error:
        return scheme.error;
      case WorkspaceActivity.waiting:
        return Colors.amber.shade700;
      case WorkspaceActivity.running:
        return const Color(0xFF1EB8A4);
      case WorkspaceActivity.unread:
        return scheme.primary;
      case WorkspaceActivity.done:
        return Colors.green.shade600;
      case WorkspaceActivity.idle:
        return scheme.outline;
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
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(e.toString())),
                        );
                      }
                    }
                  },
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Disconnect',
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Disconnect?'),
                  content: const Text(
                    'This removes the pairing token from the phone. '
                    'Scan a new QR code to reconnect.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Disconnect'),
                    ),
                  ],
                ),
              );
              if (ok == true) {
                await state.disconnect();
              }
            },
            icon: const Icon(Icons.link_off),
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
                          : 'No workspaces yet.\nOpen Terminal Harbor on your desktop.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  if (state.error != null)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        state.error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                  final color = _activityColor(context, ws.activity);
                  return ListTile(
                    leading: CircleAvatar(
                      backgroundColor: color.withValues(alpha: 0.15),
                      child: Icon(Icons.circle, size: 14, color: color),
                    ),
                    title: Text(ws.name),
                    subtitle: Text(
                      [
                        ws.activity.label,
                        if (ws.process != null && ws.process!.isNotEmpty) ws.process!,
                        if (ws.message != null && ws.message!.isNotEmpty) ws.message!,
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: ws.selected
                        ? const Icon(Icons.check_circle, color: Color(0xFF1EB8A4))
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
                            builder: (_) => WorkspaceDetailScreen(workspaceId: updated.id),
                          ),
                        );
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(e.toString())),
                          );
                        }
                      }
                    },
                  );
                },
              ),
      ),
    );
  }
}
