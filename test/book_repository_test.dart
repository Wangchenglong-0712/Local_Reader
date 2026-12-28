import 'dart:io';

import 'package:ebook_reader/data/app_database.dart';
import 'package:ebook_reader/data/book_repository.dart';
import 'package:ebook_reader/data/models/book.dart';
import 'package:ebook_reader/data/models/bookmark.dart';
import 'package:ebook_reader/data/models/reading_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late BookRepository repository;
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ebook_reader_repo_test');
    database = await AppDatabase.open(
      factory: databaseFactoryFfi,
      path: ':memory:',
    );
    repository = BookRepository(database, booksDirectory: tempDir.path);
  });

  tearDown(() async {
    await database.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Book sampleBook({String title = '测试书籍', BookFormat format = BookFormat.txt}) {
    return Book(
      title: title,
      format: format,
      fileName: '$title.${format.extension}',
      fileSize: 10,
      addedAt: 1000,
    );
  }

  test('添加、列出、删除书籍', () async {
    final book = await repository.addBook(sampleBook());
    expect(book.id, isNotNull);
    var shelf = await repository.listShelf();
    expect(shelf.length, 1);
    expect(shelf.first.book.title, '测试书籍');
    expect(shelf.first.percent, isNull);

    await repository.deleteBook(book.id!);
    expect(await repository.listShelf(), isEmpty);
  });

  test('保存与读取阅读进度', () async {
    final book = await repository.addBook(sampleBook());
    await repository.saveProgress(
      ReadingProgress(bookId: book.id!, locator: '123', percent: 0.25, updatedAt: 2000),
    );
    final progress = await repository.getProgress(book.id!);
    expect(progress, isNotNull);
    expect(progress!.locator, '123');
    expect(progress.percent, 0.25);

    await repository.saveProgress(
      ReadingProgress(bookId: book.id!, locator: '456', percent: 0.5, updatedAt: 3000),
    );
    expect((await repository.getProgress(book.id!))!.locator, '456');

    final shelf = await repository.listShelf();
    expect(shelf.first.percent, 0.5);
  });

  test('书签增删与级联删除', () async {
    final book = await repository.addBook(sampleBook());
    final first = await repository.addBookmark(
      Bookmark(bookId: book.id!, locator: '10', percent: 0.1, preview: '预览一', createdAt: 100),
    );
    await repository.addBookmark(
      Bookmark(bookId: book.id!, locator: '20', percent: 0.2, preview: '预览二', createdAt: 200),
    );
    expect(first.id, isNotNull);
    expect((await repository.listBookmarks(book.id!)).length, 2);
    expect((await repository.listBookmarks(book.id!)).first.preview, '预览二');

    await repository.deleteBookmark(first.id!);
    expect((await repository.listBookmarks(book.id!)).length, 1);

    await repository.saveProgress(
      ReadingProgress(bookId: book.id!, locator: '1', percent: 0.1, updatedAt: 1),
    );
    await repository.deleteBook(book.id!);
    expect(await repository.getProgress(book.id!), isNull);
    expect(await repository.listBookmarks(book.id!), isEmpty);
  });

  test('应用设置读写', () async {
    expect(await repository.getSetting('k'), isNull);
    await repository.setSetting('k', 'v1');
    await repository.setSetting('k', 'v2');
    expect(await repository.getSetting('k'), 'v2');
  });

  test('最近打开的书籍排在前面', () async {
    final a = await repository.addBook(sampleBook(title: 'A'));
    final b = await repository.addBook(sampleBook(title: 'B'));
    expect(b.id, isNotNull);
    await repository.touchOpened(a.id!, 5000);
    final shelf = await repository.listShelf();
    expect(shelf.first.book.title, 'A');
    expect(shelf.last.book.title, 'B');
  });
}
