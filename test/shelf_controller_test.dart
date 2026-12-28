import 'dart:io';

import 'package:ebook_reader/data/app_database.dart';
import 'package:ebook_reader/data/book_importer.dart';
import 'package:ebook_reader/data/book_repository.dart';
import 'package:ebook_reader/state/shelf_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late BookRepository repository;
  late BookImporter importer;
  late Directory workDir;
  late Directory booksDir;
  late Directory sourceDir;

  setUp(() async {
    workDir = await Directory.systemTemp.createTemp('ebook_shelf_test');
    booksDir = Directory(p.join(workDir.path, 'books'));
    sourceDir = Directory(p.join(workDir.path, 'src'));
    await booksDir.create();
    await sourceDir.create();
    database = await AppDatabase.open(factory: databaseFactoryFfi, path: ':memory:');
    repository = BookRepository(database, booksDirectory: booksDir.path);
    importer = BookImporter(repository: repository);
  });

  tearDown(() async {
    await database.close();
    if (await workDir.exists()) {
      await workDir.delete(recursive: true);
    }
  });

  test('导入后刷新书架，删除时同时清理文件', () async {
    final source = File(p.join(sourceDir.path, '示例.txt'));
    await source.writeAsString('示例内容');
    final controller = ShelfController(
      repository: repository,
      importer: importer,
      picker: () async => [PickedLocalFile(path: source.path, name: '示例.txt', size: 12)],
    );

    await controller.load();
    expect(controller.entries, isEmpty);
    expect(controller.loading, isFalse);

    final summary = await controller.importBooks();
    expect(summary, isNotNull);
    expect(summary!.importedCount, 1);
    expect(controller.entries.length, 1);
    expect(controller.importing, isFalse);

    final book = controller.entries.single.book;
    final stored = File(p.join(booksDir.path, book.fileName));
    expect(await stored.exists(), isTrue);

    await controller.deleteBook(book);
    expect(controller.entries, isEmpty);
    expect(await stored.exists(), isFalse);
  });

  test('用户取消选择时返回 null 且不改变书架', () async {
    final controller = ShelfController(
      repository: repository,
      importer: importer,
      picker: () async => const [],
    );
    await controller.load();
    expect(await controller.importBooks(), isNull);
    expect(controller.entries, isEmpty);
    expect(controller.importing, isFalse);
  });
}
