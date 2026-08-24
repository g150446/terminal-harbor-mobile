import 'package:flutter_test/flutter_test.dart';
import 'package:terminal_harbor_mobile/core/models/workspace.dart';

void main() {
  test('parses sidebar directory, agent, and summary', () {
    final workspace = HarborWorkspace.fromJson({
      'id': '11111111-1111-1111-1111-111111111111',
      'name': 'harbor',
      'directory': 'terminal-harbor',
      'activity': 'running',
      'process': 'zsh',
      'message': 'ignored-for-list',
      'agent': 'Claude',
      'summary': 'Running tests',
      'selected': true,
    });
    expect(workspace.displayTitle, 'terminal-harbor');
    expect(workspace.agentLabel, 'Claude');
    expect(workspace.summaryLabel, 'Running tests');
    expect(workspace.activity.glyph, '●');
    expect(workspace.process, 'zsh');
  });

  test('falls back to name when directory is absent', () {
    final workspace = HarborWorkspace.fromJson({
      'id': '11111111-1111-1111-1111-111111111111',
      'name': 'harbor',
      'activity': 'idle',
      'selected': false,
    });
    expect(workspace.displayTitle, 'harbor');
    expect(workspace.agentLabel, isNull);
    expect(workspace.summaryLabel, isNull);
    expect(workspace.activity.glyph, '○');
  });

  test('treats blank agent as no agent running', () {
    final workspace = HarborWorkspace.fromJson({
      'id': '11111111-1111-1111-1111-111111111111',
      'name': 'harbor',
      'directory': '  ',
      'agent': '  ',
      'summary': '',
      'activity': 'idle',
      'selected': false,
    });
    expect(workspace.displayTitle, 'harbor');
    expect(workspace.agentLabel, isNull);
    expect(workspace.summaryLabel, isNull);
  });
}
