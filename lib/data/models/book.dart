enum BookFormat {
  txt('txt', 'TXT'),
  epub('epub', 'EPUB'),
  pdf('pdf', 'PDF');

  const BookFormat(this.extension, this.label);

  final String extension;
  final String label;

  static BookFormat? fromExtension(String ext) {
    final lower = ext.toLowerCase();
    for (final format in BookFormat.values) {
      if (format.extension == lower) return format;
    }
    return null;
  }

  static BookFormat fromName(String name) {
    for (final format in BookFormat.values) {
      if (format.name == name) return format;
    }
    return BookFormat.txt;
  }
}

class Book {
  const Book({
    this.id,
    required this.title,
    this.author = '',
    required this.format,
    required this.fileName,
    required this.fileSize,
    required this.addedAt,
    this.lastOpenedAt,
  });

  final int? id;
  final String title;
  final String author;
  final BookFormat format;

  /// 应用私有目录 books/ 下的文件名
  final String fileName;
  final int fileSize;
  final int addedAt;
  final int? lastOpenedAt;

  Book copyWith({int? lastOpenedAt}) {
    return Book(
      id: id,
      title: title,
      author: author,
      format: format,
      fileName: fileName,
      fileSize: fileSize,
      addedAt: addedAt,
      lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
    );
  }

  Map<String, Object?> toMap() {
    return {
      'id': id,
      'title': title,
      'author': author,
      'format': format.name,
      'file_name': fileName,
      'file_size': fileSize,
      'added_at': addedAt,
      'last_opened_at': lastOpenedAt,
    };
  }

  factory Book.fromMap(Map<String, Object?> map) {
    return Book(
      id: map['id'] as int?,
      title: map['title'] as String? ?? '未命名',
      author: map['author'] as String? ?? '',
      format: BookFormat.fromName(map['format'] as String? ?? 'txt'),
      fileName: map['file_name'] as String? ?? '',
      fileSize: map['file_size'] as int? ?? 0,
      addedAt: map['added_at'] as int? ?? 0,
      lastOpenedAt: map['last_opened_at'] as int?,
    );
  }
}
