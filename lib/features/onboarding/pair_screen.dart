import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../../core/app_state.dart';

class PairScreen extends StatefulWidget {
  const PairScreen({super.key});

  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  final _manualController = TextEditingController();
  final _scannerController = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
  );
  bool _handling = false;
  bool _showManual = false;

  @override
  void dispose() {
    _manualController.dispose();
    _scannerController.dispose();
    super.dispose();
  }

  Future<void> _handleRaw(String raw) async {
    if (_handling) return;
    final text = raw.trim();
    if (text.isEmpty) return;
    setState(() => _handling = true);
    final state = context.read<HarborAppState>();
    try {
      await _scannerController.stop();
      await state.pairWithUri(text, deviceName: 'Android');
      if (!mounted) return;
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.toString())));
      await _scannerController.start();
    } finally {
      if (mounted) setState(() => _handling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<HarborAppState>();
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back to devices',
          onPressed: state.busy ? null : state.showDeviceList,
          icon: const Icon(Icons.arrow_back),
        ),
        title: const Text('Pair Terminal Harbor'),
        actions: [
          TextButton(
            onPressed: () => setState(() => _showManual = !_showManual),
            child: Text(_showManual ? 'Camera' : 'Manual'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: Text(
                'Scan the QR code shown in the Terminal Harbor sidebar '
                '(Pair mobile). Connect through Tailscale or the same local '
                'network as the desktop.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 4,
                ),
                child: Text(
                  state.error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Expanded(child: _showManual ? _buildManual() : _buildScanner()),
            if (_handling || state.busy)
              const LinearProgressIndicator(minHeight: 2),
          ],
        ),
      ),
    );
  }

  Widget _buildScanner() {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: MobileScanner(
          controller: _scannerController,
          onDetect: (capture) {
            final barcode = capture.barcodes.isEmpty
                ? null
                : capture.barcodes.first;
            final raw = barcode?.rawValue;
            if (raw != null) {
              _handleRaw(raw);
            }
          },
        ),
      ),
    );
  }

  Widget _buildManual() {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _manualController,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Pairing URI',
              hintText: 'harbor://pair?v=1&host=...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _handling
                ? null
                : () => _handleRaw(_manualController.text),
            child: const Text('Pair'),
          ),
        ],
      ),
    );
  }
}
