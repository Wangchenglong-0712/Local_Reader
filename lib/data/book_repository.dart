import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'app_database.dart';
import 'models/book.dart';
import 'models/bookmark.dart';
import 'models/reading_progress.dart';

class ShelfEntry {
  const ShelfEntry({required this.book, this.percent});

  final Book book;

  /// 已读百分比；null 表示尚未开始阅读
  final double? percent;
}

class BookRepository {
  BookRepository(this._db, {required this.booksDirectory});

  final AppDatabase _db;
  final String booksDirectory;

  Database get _database => _db.db;

  File fileOf(Book book) => File(p.join(booksDirectory, book.fileName));

  Future<List<ShelfEntry>> listShelf() async {
    final rows = await _database.rawQuery('''
      SELECT b.*, r.percent AS progress_percent
      FROM books b
      LEFT JOIN reading_progress r ON r.book_id = b.id
      ORDER BY COALESCE(b.last_opened_at, b.added_at) DESC, b.id DESC
    ''');
    return rows.map((row) {
      final book = Book.fromMap(row);
      final percent = (row['progress_percent'] as num?)?.toDouble();
      return ShelfEntry(book: book, percent: percent);
    }).toList(growable: false);
  }

  Future<Book> addBook(Book book) async {
    final values = book.toMap()..remove('id');
    final id = await _database.insert('books', values);
    return Book.fromMap({...values, 'id': id});
  }

  Future<void> deleteBook(int bookId) async {
    await _database.delete('books', where: 'id = ?', whereArgs: [bookId]);
  }

  Future<void> touchOpened(int bookId, int now) async {
    await _database.update(
      'books',
      {'last_opened_at': now},
      where: 'id = ?',
      whereArgs: [bookId],
    );
  }

  Future<ReadingProgress?> getProgress(int bookId) async {
    final rows = await _database.query(
      'reading_progress',
      where: 'book_id = ?',
      whereArgs: [bookId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ReadingProgress.fromMap(rows.first);
  }

  Future<void> saveProgress(ReadingProgress progress) async {
    await _database.insert(
      'reading_progress',
      progress.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Bookmark>> listBookmarks(int bookId) async {
    final rows = await _database.query(
      'bookmarks',
      where: 'book_id = ?',
      whereArgs: [bookId],
      orderBy: 'created_at DESC, id DESC',
    );
    return rows.map(Bookmark.fromMap).toList(growable: false);
  }

  Future<Bookmark> addBookmark(Bookmark bookmark) async {
    final values = bookmark.toMap()..remove('id');
    final id = await _database.insert('bookmarks', values);
    return Bookmark.fromMap({...values, 'id': id});
  }

  Future<void> deleteBookmark(int bookmarkId) async {
    await _database.delete('bookmarks', where: 'id = ?', whereArgs: [bookmarkId]);
  }

  Future<String?> getSetting(String key) async {
    final rows = await _database.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) async {
    await _database.insert(
      'app_settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
