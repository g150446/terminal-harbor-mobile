import 'package:flutter_test/flutter_test.dart';
import 'package:terminal_harbor_mobile/core/models/screen.dart';

void main() {
  test('parses screen json', () {
    final screen = WorkspaceScreen.fromJson({
      'text': 'hello\nworld',
      'lines': 60,
      'alt_screen': true,
    });
    expect(screen.text, 'hello\nworld');
    expect(screen.lines, 60);
    expect(screen.altScreen, isTrue);
  });

  test('tolerates missing fields', () {
    final screen = WorkspaceScreen.fromJson(const {});
    expect(screen.text, isEmpty);
    expect(screen.lines, 0);
    expect(screen.altScreen, isFalse);
  });
}
