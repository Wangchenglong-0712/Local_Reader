class ReadingProgress {
  const ReadingProgress({
    required this.bookId,
    required this.locator,
    required this.percent,
    required this.updatedAt,
  });

  final int bookId;

  /// TXT：当前页起始字符偏移；EPUB：CFI；PDF：页码（从 0 开始）
  final String locator;
  final double percent;
  final int updatedAt;

  Map<String, Object?> toMap() {
    return {
      'book_id': bookId,
      'locator': locator,
      'percent': percent,
      'updated_at': updatedAt,
    };
  }

  factory ReadingProgress.fromMap(Map<String, Object?> map) {
    return ReadingProgress(
      bookId: map['book_id'] as int,
      locator: map['locator'] as String? ?? '',
      percent: (map['percent'] as num?)?.toDouble() ?? 0,
      updatedAt: map['updated_at'] as int? ?? 0,
    );
  }
}
