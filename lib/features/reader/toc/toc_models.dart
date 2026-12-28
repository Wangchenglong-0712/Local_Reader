/// 目录条目：标题 + 层级 + 跳转定位信息。
class TocEntry {
  const TocEntry({
    required this.title,
    required this.level,
    this.locator,
    this.href,
    this.percent,
  });

  final String title;

  /// 缩进层级，从 0 开始
  final int level;

  /// TXT 为字符偏移；PDF 为 0 基页码
  final String? locator;

  /// EPUB 章节路径（相对 OPF 目录，可能包含 #anchor）
  final String? href;

  /// 全书进度占比（0~1），未知时为 null
  final double? percent;

  bool get canJump =>
      (locator != null && locator!.isNotEmpty) || (href != null && href!.isNotEmpty);

  String? get target => locator ?? href;

  @override
  String toString() =>
      'TocEntry(title: $title, level: $level, locator: $locator, href: $href, percent: $percent)';
}

/// 一本书的解析结果。
class BookToc {
  const BookToc({
    this.entries = const [],
    this.notice,
    this.error,
  });

  final List<TocEntry> entries;

  /// 非错误提示，例如 PDF 无内置大纲时按页生成的说明
  final String? notice;

  /// 解析失败时的错误信息
  final String? error;

  bool get isEmpty => entries.isEmpty;
}
