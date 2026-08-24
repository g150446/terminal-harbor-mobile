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
    expect(screen.runs, isEmpty);
    expect(screen.foreground, isNull);
  });

  test('tolerates missing fields', () {
    final screen = WorkspaceScreen.fromJson(const {});
    expect(screen.text, isEmpty);
    expect(screen.lines, 0);
    expect(screen.altScreen, isFalse);
    expect(screen.styledSlices(), isEmpty);
  });

  test('parses palette defaults and color runs', () {
    final screen = WorkspaceScreen.fromJson({
      'text': 'ok later',
      'lines': 60,
      'alt_screen': false,
      'foreground': '#b2b2b2',
      'background': '#000000',
      'runs': [
        {'n': 2, 'fg': '#55cc55'},
        {'n': 6},
      ],
    });
    expect(screen.foreground, '#b2b2b2');
    expect(screen.background, '#000000');
    final slices = screen.styledSlices();
    expect(slices, hasLength(2));
    expect(slices[0].text, 'ok');
    expect(slices[0].fg, '#55cc55');
    expect(slices[1].text, ' later');
    expect(slices[1].fg, '#b2b2b2');
  });

  test('legacy screens without runs use a single default-colored slice', () {
    final screen = WorkspaceScreen.fromJson({
      'text': 'plain',
      'lines': 60,
      'alt_screen': false,
    });
    final slices = screen.styledSlices();
    expect(slices, hasLength(1));
    expect(slices.single.text, 'plain');
    expect(slices.single.fg, isNull);
  });

  test('parseCssColor reads hex rgb', () {
    expect(parseCssColor('#55cc55'), 0xFF55CC55);
    expect(parseCssColor('b2b2b2'), 0xFFB2B2B2);
    expect(parseCssColor(null), isNull);
    expect(parseCssColor('nope'), isNull);
  });
}
