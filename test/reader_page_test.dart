import 'dart:io';

import 'package:ebook_reader/core/app_theme.dart';
import 'package:ebook_reader/data/app_database.dart';
import 'package:ebook_reader/data/book_repository.dart';
import 'package:ebook_reader/data/models/book.dart';
import 'package:ebook_reader/data/models/reader_settings.dart';
import 'package:ebook_reader/data/models/reading_progress.dart';
import 'package:ebook_reader/features/reader/reader_page.dart';
import 'package:ebook_reader/state/settings_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late BookRepository repository;
  late SettingsController settingsController;
  late Directory workDir;
  late Directory booksDir;

  setUp(() async {
    workDir = await Directory.systemTemp.createTemp('ebook_reader_widget_test');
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

  String buildLongText() {
    return List.generate(200, (i) => '第${i + 1}行 本地电子阅读器的分页测试文本内容。').join('\n');
  }

  Future<Book> seedTxtBook(WidgetTester tester, {String? locator, double? percent}) async {
    final text = buildLongText();
    late Book book;
    await tester.runAsync(() async {
      await File(p.join(booksDir.path, '测试小说.txt')).writeAsString(text);
      book = await repository.addBook(
        Book(
          title: '测试小说',
          format: BookFormat.txt,
          fileName: '测试小说.txt',
          fileSize: text.length,
          addedAt: 1000,
        ),
      );
      if (locator != null) {
        await repository.saveProgress(
          ReadingProgress(
            bookId: book.id!,
            locator: locator,
            percent: percent ?? 0,
            updatedAt: 2000,
          ),
        );
      }
    });
    return book;
  }

  Widget buildReaderApp(Book book) {
    return MultiProvider(
      providers: [
        Provider<BookRepository>.value(value: repository),
        ChangeNotifierProvider<SettingsController>.value(value: settingsController),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: ReaderPage(book: book),
      ),
    );
  }

  /// 让真实异步（文件 IO / ffi 数据库）在 FakeAsync 测试环境中推进若干轮
  Future<void> settleAsync(WidgetTester tester, {int rounds = 6, int ms = 80}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration(milliseconds: ms));
      });
      await tester.pump();
    }
  }

  Future<void> openReader(WidgetTester tester, Book book) async {
    await tester.pumpWidget(buildReaderApp(book));
    await settleAsync(tester, rounds: 10);
    await tester.pumpAndSettle();
  }

  String currentPageText(WidgetTester tester) {
    final richTexts = tester.widgetList<RichText>(find.byType(RichText));
    for (final rich in richTexts) {
      final plain = rich.text.toPlainText();
      if (plain.contains('分页测试文本')) {
        return plain;
      }
    }
    return '';
  }

  double overlayOpacity(WidgetTester tester) {
    final bars = tester
        .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
        .where((w) => w.duration == const Duration(milliseconds: 180))
        .toList();
    expect(bars, isNotEmpty);
    return bars.first.opacity;
  }

  testWidgets('打开 TXT 书籍展示正文，点击中间区域切换菜单', (tester) async {
    final book = await seedTxtBook(tester);
    await openReader(tester, book);

    final firstPage = currentPageText(tester);
    expect(firstPage, isNotEmpty);
    expect(firstPage, contains('第1行'));
    expect(overlayOpacity(tester), 0);

    // 点击中间区域显示菜单栏
    await tester.tapAt(const Offset(400, 300));
    await tester.pumpAndSettle();
    expect(overlayOpacity(tester), 1);
    expect(find.byKey(const Key('reader-settings-button')), findsOneWidget);
    expect(find.textContaining('已读'), findsOneWidget);

    // 再次点击隐藏菜单栏
    await tester.tapAt(const Offset(400, 420));
    await tester.pumpAndSettle();
    expect(overlayOpacity(tester), 0);
  });

  testWidgets('翻页后保存阅读进度，返回重开可恢复位置', (tester) async {
    final book = await seedTxtBook(tester);
    await openReader(tester, book);

    final firstPage = currentPageText(tester);
    // 点击右侧区域翻到下一页
    await tester.tapAt(const Offset(740, 300));
    await tester.pump();
    final secondPage = currentPageText(tester);
    expect(secondPage, isNotEmpty);
    expect(secondPage, isNot(equals(firstPage)));

    // 等待防抖计时器触发保存
    await tester.pump(const Duration(milliseconds: 700));
    await settleAsync(tester, rounds: 4);

    final progress = await tester.runAsync(() => repository.getProgress(book.id!));
    expect(progress, isNotNull);
    expect(progress!.locator, isNot('0'));
    expect(progress.percent, greaterThan(0));

    // 模拟重新打开：卸载后再次进入，应从上次位置继续
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await openReader(tester, book);
    final restoredPage = currentPageText(tester);
    expect(restoredPage, isNot(equals(firstPage)));
    expect(restoredPage, equals(secondPage));

    await tester.pump(const Duration(milliseconds: 700));
    await settleAsync(tester, rounds: 3);
  });

  testWidgets('阅读设置可修改字号与主题并持久化', (tester) async {
    final book = await seedTxtBook(tester);
    await openReader(tester, book);

    await tester.tapAt(const Offset(400, 300));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reader-settings-button')));
    await tester.pumpAndSettle();
    expect(find.text('阅读设置'), findsOneWidget);

    await tester.tap(find.byKey(const Key('theme-dark')));
    await tester.pumpAndSettle();
    expect(settingsController.settings.themeId, ReaderThemeId.dark);

    final slider = tester.widget<Slider>(find.byKey(const Key('font-size-slider')));
    slider.onChanged!(24.0);
    await tester.pumpAndSettle();
    expect(settingsController.settings.fontSize, 24);
    await settleAsync(tester, rounds: 4);

    final persisted = await tester.runAsync(
      () => repository.getSetting(SettingsController.storageKey),
    );
    expect(persisted, contains('"theme":"dark"'));
    expect(persisted, contains('"fontSize":24.0'));

    // 点击遮罩关闭设置面板
    await tester.tapAt(const Offset(400, 60));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    await settleAsync(tester, rounds: 2);
  });

  testWidgets('添加书签并在书签列表中展示与删除', (tester) async {
    final book = await seedTxtBook(tester);
    await openReader(tester, book);

    await tester.tapAt(const Offset(400, 300));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reader-bookmark-toggle')));
    await tester.pump();
    await settleAsync(tester, rounds: 6);

    final bookmarks = await tester.runAsync(() => repository.listBookmarks(book.id!));
    expect(bookmarks, isNotNull);
    expect(bookmarks!.length, 1);
    expect(bookmarks.first.preview, contains('第1行'));

    await tester.tap(find.byKey(const Key('reader-bookmarks-button')));
    await tester.pumpAndSettle();
    expect(find.text('书签'), findsOneWidget);
    expect(find.textContaining('第1行'), findsOneWidget);

    await tester.tap(find.byTooltip('删除书签'));
    await tester.pump();
    await settleAsync(tester, rounds: 6);
    final remaining = await tester.runAsync(() => repository.listBookmarks(book.id!));
    expect(remaining, isEmpty);

    // 关闭书签面板
    await tester.tapAt(const Offset(400, 60));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 700));
    await settleAsync(tester, rounds: 3);
  });
}
