import 'dart:io';

import 'package:ebook_reader/app.dart';
import 'package:ebook_reader/data/app_database.dart';
import 'package:ebook_reader/data/book_importer.dart';
import 'package:ebook_reader/data/book_repository.dart';
import 'package:ebook_reader/data/models/book.dart';
import 'package:ebook_reader/state/settings_controller.dart';
import 'package:ebook_reader/state/shelf_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late BookRepository repository;
  late SettingsController settingsController;
  late Directory workDir;
  late Directory booksDir;

  setUp(() async {
    workDir = await Directory.systemTemp.createTemp('ebook_shelf_widget_test');
    booksDir = Directory(p.join(workDir.path, 'books'));
    await booksDir.create();
    database = await AppDatabase.open(factory: databaseFactoryFfi, path: ':memory:');
    repository = BookRepository(database, booksDirectory: booksDir.path);
    settingsController = await SettingsController.load(repository);
  });

  tearDown(() async {
    await database.close();
    if (await workDir.exists()) {
      await workDir.delete(recursive: true);
    }
  });

  /// 让真实异步（文件 IO / ffi 数据库）在 FakeAsync 测试环境中推进若干轮
  Future<void> settleAsync(WidgetTester tester, {int rounds = 6, int ms = 80}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration(milliseconds: ms));
      });
      await tester.pump();
    }
  }

  Widget buildApp(ShelfController shelfController) {
    return EbookReaderApp(
      repository: repository,
      settingsController: settingsController,
      shelfController: shelfController,
    );
  }

  testWidgets('空书架展示空状态与导入入口', (tester) async {
    final shelfController = ShelfController(
      repository: repository,
      importer: BookImporter(repository: repository),
      picker: () async => const [],
    );
    await tester.pumpWidget(buildApp(shelfController));
    await settleAsync(tester);

    expect(find.text('书架还是空的'), findsOneWidget);
    expect(find.byKey(const Key('shelf-empty-import-button')), findsOneWidget);
    expect(find.byKey(const Key('shelf-import-button')), findsOneWidget);
    expect(shelfController.entries, isEmpty);
  });

  testWidgets('点击导入后书架展示书籍卡片与进度', (tester) async {
    final source = File(p.join(workDir.path, '示例书籍.txt'));
    await tester.runAsync(() async {
      await source.writeAsString('第一章\n这是示例内容。');
    });
    final shelfController = ShelfController(
      repository: repository,
      importer: BookImporter(repository: repository),
      picker: () async => [PickedLocalFile(path: source.path, name: '示例书籍.txt', size: 12)],
    );
    await tester.pumpWidget(buildApp(shelfController));
    await settleAsync(tester);

    await tester.tap(find.byKey(const Key('shelf-empty-import-button')));
    await tester.pump();
    await settleAsync(tester, rounds: 8);
    await tester.pump(const Duration(milliseconds: 300));

    expect(shelfController.entries.length, 1);
    expect(find.text('示例书籍'), findsWidgets);
    expect(find.text('未开始'), findsOneWidget);
    expect(find.text('TXT'), findsOneWidget);
    expect(find.text('已导入 1 本书'), findsOneWidget);

    // 让 SnackBar 计时器结束，避免测试结束时有挂起的计时器
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
  });

  testWidgets('长按书籍卡片确认后可删除', (tester) async {
    final stored = File(p.join(booksDir.path, '待删除.txt'));
    await tester.runAsync(() async {
      await stored.writeAsString('内容');
      await repository.addBook(
        Book(
          title: '待删除',
          format: BookFormat.txt,
          fileName: '待删除.txt',
          fileSize: 6,
          addedAt: 1000,
        ),
      );
    });
    final shelfController = ShelfController(
      repository: repository,
      importer: BookImporter(repository: repository),
      picker: () async => const [],
    );
    await tester.pumpWidget(buildApp(shelfController));
    await settleAsync(tester);
    expect(find.text('待删除'), findsWidgets);

    await tester.longPress(find.text('待删除').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('删除书籍'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pump();
    await settleAsync(tester, rounds: 8);
    await tester.pump(const Duration(milliseconds: 300));

    expect(shelfController.entries, isEmpty);
    expect(stored.existsSync(), isFalse);
    expect(find.text('书架还是空的'), findsOneWidget);
  });
}
