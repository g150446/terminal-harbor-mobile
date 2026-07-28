class WorkspaceScreen {
  const WorkspaceScreen({
    required this.text,
    required this.lines,
    required this.altScreen,
  });

  final String text;
  final int lines;
  final bool altScreen;

  factory WorkspaceScreen.fromJson(Map<String, dynamic> json) {
    return WorkspaceScreen(
      text: json['text'] as String? ?? '',
      lines: json['lines'] as int? ?? 0,
      altScreen: json['alt_screen'] as bool? ?? false,
    );
  }
}
