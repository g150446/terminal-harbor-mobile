class HarborTab {
  const HarborTab({
    required this.id,
    required this.title,
    required this.selected,
    required this.paneCount,
  });

  final String id;
  final String title;
  final bool selected;
  final int paneCount;

  factory HarborTab.fromJson(Map<String, dynamic> json) => HarborTab(
    id: json['id'] as String,
    title: json['title'] as String? ?? 'Tab',
    selected: json['selected'] as bool? ?? false,
    paneCount: json['pane_count'] as int? ?? 1,
  );
}
