class ScreenColorRun {
  const ScreenColorRun({required this.n, this.fg, this.bg});

  final int n;
  final String? fg;
  final String? bg;

  factory ScreenColorRun.fromJson(Map<String, dynamic> json) {
    return ScreenColorRun(
      n: json['n'] as int? ?? 0,
      fg: json['fg'] as String?,
      bg: json['bg'] as String?,
    );
  }
}

class ScreenRunSlice {
  const ScreenRunSlice({required this.text, this.fg, this.bg});

  final String text;
  final String? fg;
  final String? bg;
}

class WorkspaceScreen {
  const WorkspaceScreen({
    required this.text,
    required this.lines,
    required this.altScreen,
    this.foreground,
    this.background,
    this.runs = const [],
  });

  final String text;
  final int lines;
  final bool altScreen;
  final String? foreground;
  final String? background;
  final List<ScreenColorRun> runs;

  factory WorkspaceScreen.fromJson(Map<String, dynamic> json) {
    final rawRuns = json['runs'];
    return WorkspaceScreen(
      text: json['text'] as String? ?? '',
      lines: json['lines'] as int? ?? 0,
      altScreen: json['alt_screen'] as bool? ?? false,
      foreground: json['foreground'] as String?,
      background: json['background'] as String?,
      runs: [
        for (final item in rawRuns is List ? rawRuns : const [])
          if (item is Map)
            ScreenColorRun.fromJson(Map<String, dynamic>.from(item)),
      ].where((run) => run.n > 0).toList(),
    );
  }

  /// Split [text] into color slices. An empty [runs] list means the whole
  /// string uses the default colors (legacy desktops, or all-default text).
  List<ScreenRunSlice> styledSlices() {
    if (text.isEmpty) {
      return const [];
    }
    if (runs.isEmpty) {
      return [ScreenRunSlice(text: text, fg: foreground)];
    }
    final chars = text.runes.toList();
    var offset = 0;
    final slices = <ScreenRunSlice>[];
    for (final run in runs) {
      if (offset >= chars.length) {
        break;
      }
      final end = (offset + run.n).clamp(offset, chars.length);
      if (end <= offset) {
        continue;
      }
      slices.add(
        ScreenRunSlice(
          text: String.fromCharCodes(chars.sublist(offset, end)),
          fg: run.fg ?? foreground,
          bg: run.bg,
        ),
      );
      offset = end;
    }
    if (offset < chars.length) {
      slices.add(
        ScreenRunSlice(
          text: String.fromCharCodes(chars.sublist(offset)),
          fg: foreground,
        ),
      );
    }
    return slices;
  }
}

/// Parse `#rrggbb` / `#aarrggbb` into a 32-bit ARGB value. Returns null when
/// the string is missing or not a hex color.
int? parseCssColor(String? raw) {
  if (raw == null) {
    return null;
  }
  var hex = raw.trim();
  if (hex.startsWith('#')) {
    hex = hex.substring(1);
  }
  if (hex.length == 6) {
    hex = 'FF$hex';
  }
  if (hex.length != 8) {
    return null;
  }
  return int.tryParse(hex, radix: 16);
}
