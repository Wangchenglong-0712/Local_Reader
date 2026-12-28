class Bookmark {
  const Bookmark({
    this.id,
    required this.bookId,
    required this.locator,
    required this.percent,
    this.preview = '',
    required this.createdAt,
  });

  final int? id;
  final int bookId;
  final String locator;
  final double percent;

  /// 书签位置的简短预览文本
  final String preview;
  final int createdAt;

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'book_id': bookId,
      'locator': locator,
      'percent': percent,
      'preview': preview,
      'created_at': createdAt,
    };
  }

  factory Bookmark.fromMap(Map<String, Object?> map) {
    return Bookmark(
      id: map['id'] as int?,
      bookId: map['book_id'] as int,
      locator: map['locator'] as String? ?? '',
      percent: (map['percent'] as num?)?.toDouble() ?? 0,
      preview: map['preview'] as String? ?? '',
      createdAt: map['created_at'] as int? ?? 0,
    );
  }
}
