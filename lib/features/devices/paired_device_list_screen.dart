import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';
import '../../core/storage/credentials.dart';

class PairedDeviceListScreen extends StatelessWidget {
  const PairedDeviceListScreen({super.key});

  Future<void> _confirmRemove(BuildContext context, PairedDevice device) async {
    final state = context.read<HarborAppState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove paired device?'),
        content: Text(
          'Remove ${device.displayName} from this phone? '
          'You will need to scan a new QR code to add it again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await state.removeDevice(device);
    }
  }

  Future<bool> _confirmLanFallback(
    BuildContext context,
    PairedDevice device,
  ) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Connect over local network?'),
          content: Text(
            '${device.displayName} is unavailable through Tailscale. '
            'The local-network connection uses plain HTTP, so nearby '
            'devices may be able to read its contents.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Connect and remember'),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<HarborAppState>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Paired devices'),
        actions: [
          IconButton(
            tooltip: 'Add device',
            onPressed: state.loadingDevices ? null : state.showPairing,
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: SafeArea(
        child: state.loadingDevices
            ? const Center(child: CircularProgressIndicator())
            : state.pairedDevices.isEmpty
            ? _EmptyDevices(onAdd: state.showPairing, error: state.error)
            : ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: state.pairedDevices.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final device = state.pairedDevices[index];
                  final deviceError = state.deviceErrors[device.id];
                  return ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.computer)),
                    title: Text(device.displayName),
                    subtitle: Text(
                      [device.displayHost, ?deviceError].join('\n'),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: deviceError == null
                          ? null
                          : TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                    ),
                    onTap: () => state.connectToDevice(
                      device,
                      confirmLanFallback: () =>
                          _confirmLanFallback(context, device),
                    ),
                    trailing: PopupMenuButton<String>(
                      tooltip: 'Device actions',
                      onSelected: (value) {
                        if (value == 'remove') {
                          _confirmRemove(context, device);
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'remove', child: Text('Remove')),
                      ],
                    ),
                  );
                },
              ),
      ),
      floatingActionButton: state.loadingDevices || state.pairedDevices.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: state.showPairing,
              icon: const Icon(Icons.add),
              label: const Text('Add device'),
            ),
    );
  }
}

class _EmptyDevices extends StatelessWidget {
  const _EmptyDevices({required this.onAdd, this.error});

  final VoidCallback onAdd;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.devices, size: 64),
            const SizedBox(height: 20),
            const Text(
              'No paired devices',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            const Text(
              'Add a Mac running Terminal Harbor to get started.',
              textAlign: TextAlign.center,
            ),
            if (error != null) ...[
              const SizedBox(height: 16),
              Text(
                error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Add device'),
            ),
          ],
        ),
      ),
    );
  }
}
