import 'dart:io';

import 'package:ebook_reader/data/app_database.dart';
import 'package:ebook_reader/data/book_importer.dart';
import 'package:ebook_reader/data/book_repository.dart';
import 'package:ebook_reader/data/models/book.dart';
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
    workDir = await Directory.systemTemp.createTemp('ebook_importer_test');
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

  test('导入支持的格式并复制文件', () async {
    final txt = File(p.join(sourceDir.path, '我的书.txt'));
    await txt.writeAsString('内容');
    final summary = await importer.importFiles([
      PickedLocalFile(path: txt.path, name: '我的书.txt', size: 2),
    ]);
    expect(summary.importedCount, 1);
    expect(summary.errors, isEmpty);
    final shelf = await repository.listShelf();
    expect(shelf.single.book.title, '我的书');
    expect(shelf.single.book.format, BookFormat.txt);
    expect(await File(p.join(booksDir.path, '我的书.txt')).exists(), isTrue);
  });

  test('过滤不支持的格式与不存在的文件', () async {
    final other = File(p.join(sourceDir.path, 'a.docx'));
    await other.writeAsString('x');
    final summary = await importer.importFiles([
      PickedLocalFile(path: other.path, name: 'a.docx', size: 1),
      const PickedLocalFile(path: 'C:/not/exists/b.txt', name: 'b.txt', size: 1),
    ]);
    expect(summary.importedCount, 0);
    expect(summary.errors.length, 2);
    expect(await repository.listShelf(), isEmpty);
  });

  test('同名书籍自动重命名不覆盖', () async {
    final file = File(p.join(sourceDir.path, '同名.txt'));
    await file.writeAsString('第一本');
    final first = await importer.importFiles([
      PickedLocalFile(path: file.path, name: '同名.txt', size: 9),
    ]);
    await file.writeAsString('第二本');
    final second = await importer.importFiles([
      PickedLocalFile(path: file.path, name: '同名.txt', size: 9),
    ]);
    expect(first.importedCount, 1);
    expect(second.importedCount, 1);
    final files = booksDir.listSync().map((e) => p.basename(e.path)).toList()..sort();
    expect(files, ['同名.txt', '同名_1.txt']);
  });

  test('删除书籍文件', () async {
    final file = File(p.join(sourceDir.path, '待删.epub'));
    await file.writeAsString('epub');
    await importer.importFiles([
      PickedLocalFile(path: file.path, name: '待删.epub', size: 4),
    ]);
    final book = (await repository.listShelf()).single.book;
    await importer.deleteBookFile(book);
    expect(await File(p.join(booksDir.path, '待删.epub')).exists(), isFalse);
  });
}
