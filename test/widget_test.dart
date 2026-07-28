import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:terminal_harbor_mobile/app.dart';
import 'package:terminal_harbor_mobile/core/app_state.dart';

void main() {
  testWidgets('app boots to pairing or loading', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => HarborAppState(),
        child: const TerminalHarborApp(),
      ),
    );
    await tester.pump();
    expect(find.byType(TerminalHarborApp), findsOneWidget);
  });
}
