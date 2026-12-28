import 'dart:io';

import 'package:ebook_reader/core/app_theme.dart';
import 'package:ebook_reader/data/app_database.dart';
import 'package:ebook_reader/data/book_repository.dart';
import 'package:ebook_reader/data/models/book.dart';
import 'package:ebook_reader/data/models/reader_settings.dart';
import 'package:ebook_reader/data/models/reading_progress.dart';
import 'package:ebook_reader/features/reader/reader_page.dart';
import 'package:ebook_reader/features/reader/txt/txt_paginator.dart';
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

  Future<Book> seedTxtBook(
    WidgetTester tester, {
    String? locator,
    double? percent,
    String? text,
  }) async {
    final content = text ?? buildLongText();
    late Book book;
    await tester.runAsync(() async {
      await File(p.join(booksDir.path, '测试小说.txt')).writeAsString(content);
      book = await repository.addBook(
        Book(
          title: '测试小说',
          format: BookFormat.txt,
          fileName: '测试小说.txt',
          fileSize: content.length,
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

  /// 当前渲染树中所有正文页文本（双页模式或翻页动画中可能多于一段）
  List<String> visiblePageTexts(WidgetTester tester, {String? marker}) {
    final needle = marker ?? '分页测试文本';
    return tester
        .widgetList<RichText>(find.byType(RichText))
        .map((rich) => rich.text.toPlainText())
        .where((plain) => plain.contains(needle))
        .toList();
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
    // 点击右侧区域翻到下一页（点击会播放卷页动画，动画结束后提交翻页）
    await tester.tapAt(const Offset(740, 300));
    await tester.pumpAndSettle();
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

  testWidgets('宽屏横向自动双页展示，翻页一次前进两页', (tester) async {
    final book = await seedTxtBook(tester);
    await openReader(tester, book);

    // 默认测试窗口 800x600 为宽屏：左右两列并排，列宽 (800-48-32)/2=360，页高 600-48=552
    final paginator = TxtPaginator(
      text: buildLongText(),
      textStyle: const TextStyle(fontSize: 20, height: 1.7),
      maxWidth: 360,
      maxHeight: 552,
    );
    final expected = <String>[];
    for (var i = 0; i < 3; i++) {
      final page = paginator.pageAt(i);
      expect(page, isNotNull);
      expected.add(paginator.pageDisplayText(page!));
    }

    final initial = visiblePageTexts(tester);
    expect(initial.length, 2);
    expect(initial[0], expected[0]);
    expect(initial[1], expected[1]);

    // 点击右侧翻页，双页模式一次前进两页
    await tester.tapAt(const Offset(740, 300));
    await tester.pumpAndSettle();
    final afterNext = visiblePageTexts(tester);
    expect(afterNext.length, 2);
    expect(afterNext[0], expected[2]);

    // 进度 locator 记录左页起始偏移
    await tester.pump(const Duration(milliseconds: 700));
    await settleAsync(tester, rounds: 4);
    final progress = await tester.runAsync(() => repository.getProgress(book.id!));
    expect(progress, isNotNull);
    expect(progress!.locator, '${paginator.pageAt(2)!.start}');

    // 点击左侧回到第一屏
    await tester.tapAt(const Offset(60, 300));
    await tester.pumpAndSettle();
    final afterPrev = visiblePageTexts(tester);
    expect(afterPrev.length, 2);
    expect(afterPrev[0], expected[0]);
    await tester.pump(const Duration(milliseconds: 700));
    await settleAsync(tester, rounds: 3);
  });

  testWidgets('窄屏保持单页阅读', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final book = await seedTxtBook(tester);
    await openReader(tester, book);

    // 竖屏窄屏：单列宽度 400-48=352，页高 800-48=752
    final paginator = TxtPaginator(
      text: buildLongText(),
      textStyle: const TextStyle(fontSize: 20, height: 1.7),
      maxWidth: 352,
      maxHeight: 752,
    );
    final first = paginator.pageDisplayText(paginator.pageAt(0)!);
    final second = paginator.pageDisplayText(paginator.pageAt(1)!);

    final initial = visiblePageTexts(tester);
    expect(initial.length, 1);
    expect(initial[0], first);

    await tester.tapAt(const Offset(340, 400));
    await tester.pumpAndSettle();
    final after = visiblePageTexts(tester);
    expect(after.length, 1);
    expect(after[0], second);

    await tester.pump(const Duration(milliseconds: 700));
    await settleAsync(tester, rounds: 3);
  });

  testWidgets('横向拖动时页面跟随卷起，松手后完成翻页', (tester) async {
    final book = await seedTxtBook(tester);
    await openReader(tester, book);

    final initial = visiblePageTexts(tester);
    expect(initial.length, 2);

    final gesture = await tester.startGesture(const Offset(760, 500));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump(const Duration(milliseconds: 40));
    await gesture.moveBy(const Offset(-300, 0));
    await tester.pump(const Duration(milliseconds: 40));

    // 拖动过程中：下层为下一屏内容，上层为被卷起的当前屏
    final dragging = visiblePageTexts(tester);
    expect(dragging.length, 4);

    await gesture.up();
    await tester.pumpAndSettle();
    final after = visiblePageTexts(tester);
    expect(after.length, 2);
    expect(after[0], isNot(equals(initial[0])));

    await tester.pump(const Duration(milliseconds: 700));
    await settleAsync(tester, rounds: 3);
  });

  testWidgets('打开 TXT 自动解析目录并可点击章节跳转', (tester) async {
    final buffer = StringBuffer();
    buffer.writeln('第一章 开端');
    for (var i = 0; i < 80; i++) {
      buffer.writeln('第一章的内容行 $i，用来填充足够的页面。');
    }
    buffer.writeln('第二章 转折');
    for (var i = 0; i < 80; i++) {
      buffer.writeln('第二章的内容行 $i，继续填充页面内容。');
    }
    buffer.writeln('第三章 结局');
    for (var i = 0; i < 40; i++) {
      buffer.writeln('第三章的内容行 $i，走向故事终点。');
    }
    final book = await seedTxtBook(tester, text: buffer.toString());
    await openReader(tester, book);

    // 目录在打开阅读器后自动后台解析
    await settleAsync(tester, rounds: 6);
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(400, 300));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reader-toc-button')));
    await tester.pumpAndSettle();

    expect(find.text('目录'), findsOneWidget);
    expect(find.text('第一章 开端'), findsOneWidget);
    expect(find.text('第二章 转折'), findsOneWidget);
    expect(find.text('第三章 结局'), findsOneWidget);

    // 点击第二章条目跳转
    await tester.tap(find.byKey(const Key('toc-entry-1')));
    await tester.pumpAndSettle();
    final afterJump = visiblePageTexts(tester, marker: '章').join('\n');
    expect(afterJump, contains('第二章 转折'));

    await tester.pump(const Duration(milliseconds: 700));
    await settleAsync(tester, rounds: 3);
  });

  testWidgets('工具栏缩放后翻页保持缩放比例与排版，重置后恢复原布局', (tester) async {
    final book = await seedTxtBook(tester);
    await openReader(tester, book);

    await tester.tapAt(const Offset(400, 300));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reader-zoom-in')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reader-zoom-in')));
    await tester.pumpAndSettle();

    expect(settingsController.settings.zoom, closeTo(1.2, 0.001));
    expect(find.text('120%'), findsOneWidget);

    // 字号 20 * 缩放 1.2 = 24
    final zoomedPaginator = TxtPaginator(
      text: buildLongText(),
      textStyle: const TextStyle(fontSize: 24, height: 1.7),
      maxWidth: 360,
      maxHeight: 552,
    );
    final expected = <String>[];
    for (var i = 0; i < 4; i++) {
      final page = zoomedPaginator.pageAt(i);
      expect(page, isNotNull);
      expected.add(zoomedPaginator.pageDisplayText(page!));
    }
    final afterZoom = visiblePageTexts(tester);
    expect(afterZoom.length, 2);
    expect(afterZoom[0], expected[0]);
    expect(afterZoom[1], expected[1]);

    // 翻页后缩放比例、页面尺寸与排版保持一致
    await tester.tapAt(const Offset(740, 300));
    await tester.pumpAndSettle();
    expect(settingsController.settings.zoom, closeTo(1.2, 0.001));
    final afterTurn = visiblePageTexts(tester);
    expect(afterTurn.length, 2);
    expect(afterTurn[0], expected[2]);
    expect(afterTurn[1], expected[3]);

    // 缩放值已持久化
    await tester.pump(const Duration(milliseconds: 700));
    await settleAsync(tester, rounds: 4);
    final persisted = await tester.runAsync(
      () => repository.getSetting(SettingsController.storageKey),
    );
    expect(persisted, contains('"zoom":1.2'));

    // 重置到 100% 后按新字号重新分页，但锚定在当前位置文本
    await tester.tap(find.byKey(const Key('reader-zoom-reset')));
    await tester.pumpAndSettle();
    expect(settingsController.settings.zoom, 1.0);
    expect(find.text('100%'), findsOneWidget);

    final normalPaginator = TxtPaginator(
      text: buildLongText(),
      textStyle: const TextStyle(fontSize: 20, height: 1.7),
      maxWidth: 360,
      maxHeight: 552,
    );
    final anchorOffset = zoomedPaginator.pageAt(2)!.start;
    final anchorIndex = normalPaginator.pageIndexOfOffset(anchorOffset);
    expect(
      visiblePageTexts(tester).first,
      normalPaginator.pageDisplayText(normalPaginator.pageAt(anchorIndex)!),
    );

    await tester.pump(const Duration(milliseconds: 700));
    await settleAsync(tester, rounds: 3);
  });
}
