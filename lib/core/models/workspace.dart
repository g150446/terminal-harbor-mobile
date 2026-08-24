enum WorkspaceActivity {
  error,
  waiting,
  running,
  unread,
  done,
  idle;

  static WorkspaceActivity parse(String? raw) {
    switch (raw) {
      case 'error':
        return WorkspaceActivity.error;
      case 'waiting':
        return WorkspaceActivity.waiting;
      case 'running':
        return WorkspaceActivity.running;
      case 'unread':
        return WorkspaceActivity.unread;
      case 'done':
        return WorkspaceActivity.done;
      default:
        return WorkspaceActivity.idle;
    }
  }

  /// Matches `WorkspaceActivity::glyph` on the desktop sidebar.
  String get glyph {
    switch (this) {
      case WorkspaceActivity.error:
        return '!';
      case WorkspaceActivity.waiting:
        return '?';
      case WorkspaceActivity.running:
        return '●';
      case WorkspaceActivity.unread:
        return '•';
      case WorkspaceActivity.done:
        return '✓';
      case WorkspaceActivity.idle:
        return '○';
    }
  }

  String get label {
    switch (this) {
      case WorkspaceActivity.error:
        return 'Error';
      case WorkspaceActivity.waiting:
        return 'Waiting';
      case WorkspaceActivity.running:
        return 'Running';
      case WorkspaceActivity.unread:
        return 'Unread';
      case WorkspaceActivity.done:
        return 'Done';
      case WorkspaceActivity.idle:
        return 'Idle';
    }
  }
}

class HarborWorkspace {
  const HarborWorkspace({
    required this.id,
    required this.name,
    required this.activity,
    required this.selected,
    this.directory,
    this.root,
    this.muxWorkspace,
    this.process,
    this.message,
    this.agent,
    this.summary,
  });

  final String id;
  final String name;
  final WorkspaceActivity activity;
  final bool selected;
  final String? directory;
  final String? root;
  final String? muxWorkspace;
  final String? process;
  final String? message;
  final String? agent;
  final String? summary;

  /// Live directory basename shown in the Mac sidebar; `name` is only a fallback
  /// for older desktops that omit `directory`.
  String get displayTitle {
    final dir = directory?.trim();
    if (dir != null && dir.isNotEmpty) {
      return dir;
    }
    return name;
  }

  String? get agentLabel {
    final value = agent?.trim();
    if (value == null || value.isEmpty) {
      return null;
    }
    return value;
  }

  String? get summaryLabel {
    final value = summary?.trim();
    if (value == null || value.isEmpty) {
      return null;
    }
    return value;
  }

  factory HarborWorkspace.fromJson(Map<String, dynamic> json) {
    return HarborWorkspace(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Workspace',
      directory: json['directory'] as String?,
      root: json['root'] as String?,
      muxWorkspace: json['mux_workspace'] as String?,
      activity: WorkspaceActivity.parse(json['activity'] as String?),
      process: json['process'] as String?,
      message: json['message'] as String?,
      agent: json['agent'] as String?,
      summary: json['summary'] as String?,
      selected: json['selected'] as bool? ?? false,
    );
  }
}
