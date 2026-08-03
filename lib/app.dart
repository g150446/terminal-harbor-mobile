import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'core/app_state.dart';
import 'features/devices/paired_device_list_screen.dart';
import 'features/onboarding/pair_screen.dart';
import 'features/workspaces/workspace_list_screen.dart';

class TerminalHarborApp extends StatefulWidget {
  const TerminalHarborApp({super.key});

  @override
  State<TerminalHarborApp> createState() => _TerminalHarborAppState();
}

class _TerminalHarborAppState extends State<TerminalHarborApp> {
  static const _textScaleChannel = MethodChannel(
    'ai.terminalharbor/text_scale',
  );

  static const _seed = Color(0xFF1EB8A4);
  double _textScale = 1;

  @override
  void initState() {
    super.initState();
    _textScaleChannel.setMethodCallHandler(_handleNativeCall);
    _loadTextScale();
  }

  Future<void> _loadTextScale() async {
    try {
      final scale = await _textScaleChannel.invokeMethod<num>('getTextScale');
      if (scale != null && mounted) {
        setState(() => _textScale = scale.toDouble());
      }
    } on MissingPluginException {
      // Volume-key scaling is Android-only.
    } on PlatformException {
      // Keep the default scale if the Android host cannot load its preference.
    }
  }

  Future<void> _handleNativeCall(MethodCall call) async {
    if (call.method != 'textScaleChanged' || !mounted) return;
    final scale = call.arguments;
    if (scale is num) {
      setState(() => _textScale = scale.toDouble());
    }
  }

  @override
  void dispose() {
    _textScaleChannel.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Terminal Harbor',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _seed,
          brightness: Brightness.dark,
          surface: const Color(0xFF0A1018),
        ),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF070B10),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0A1018),
          foregroundColor: Color(0xFFD6E3E6),
        ),
      ),
      builder: (context, child) {
        final mediaQuery = MediaQuery.of(context);
        return MediaQuery(
          data: mediaQuery.copyWith(
            textScaler: _MultipliedTextScaler(
              mediaQuery.textScaler,
              _textScale,
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const _Root(),
    );
  }
}

class _MultipliedTextScaler extends TextScaler {
  const _MultipliedTextScaler(this.base, this.multiplier);

  final TextScaler base;
  final double multiplier;

  @override
  double scale(double fontSize) => base.scale(fontSize) * multiplier;

  @override
  double get textScaleFactor => scale(1);
}

class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<HarborAppState>().bootstrap();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<HarborAppState>();
    switch (state.phase) {
      case AppPhase.deviceList:
        return const PairedDeviceListScreen();
      case AppPhase.pairing:
        return const PairScreen();
      case AppPhase.connecting:
        return Scaffold(
          body: SafeArea(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 20),
                  Text(
                    'Connecting to ${state.activeDevice?.displayName ?? 'device'}…',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        );
      case AppPhase.ready:
        return const WorkspaceListScreen();
    }
  }
}
