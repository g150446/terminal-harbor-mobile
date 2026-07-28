import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/app_state.dart';
import 'features/onboarding/pair_screen.dart';
import 'features/workspaces/workspace_list_screen.dart';

class TerminalHarborApp extends StatelessWidget {
  const TerminalHarborApp({super.key});

  static const _seed = Color(0xFF1EB8A4);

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
      home: const _Root(),
    );
  }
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
      case AppPhase.loading:
        return const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        );
      case AppPhase.needsPairing:
        return const PairScreen();
      case AppPhase.ready:
        return const WorkspaceListScreen();
    }
  }
}
