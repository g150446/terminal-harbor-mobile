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
    this.root,
    this.muxWorkspace,
    this.process,
    this.message,
  });

  final String id;
  final String name;
  final WorkspaceActivity activity;
  final bool selected;
  final String? root;
  final String? muxWorkspace;
  final String? process;
  final String? message;

  factory HarborWorkspace.fromJson(Map<String, dynamic> json) {
    return HarborWorkspace(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Workspace',
      root: json['root'] as String?,
      muxWorkspace: json['mux_workspace'] as String?,
      activity: WorkspaceActivity.parse(json['activity'] as String?),
      process: json['process'] as String?,
      message: json['message'] as String?,
      selected: json['selected'] as bool? ?? false,
    );
  }
}
