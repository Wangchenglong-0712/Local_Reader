import 'package:ebook_reader/features/reader/txt/txt_paginator.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  TxtPaginator build(
    String text, {
    double fontSize = 20,
    double lineHeight = 1.6,
    double width = 300,
    double height = 300,
  }) {
    return TxtPaginator(
      text: text,
      textStyle: TextStyle(fontSize: fontSize, height: lineHeight),
      maxWidth: width,
      maxHeight: height,
    );
  }

  String pageText(TxtPaginator paginator, TxtPage page) => paginator.pageDisplayText(page);

  test('分页完整覆盖全文且不重叠', () {
    final text = List.generate(120, (i) => '第$i行的中文内容用于测试分页是否正确。').join('\n');
    final paginator = build(text);
    final pages = <TxtPage>[];
    var index = 0;
    while (true) {
      final page = paginator.pageAt(index);
      if (page == null) break;
      pages.add(page);
      index++;
    }
    expect(pages.length, greaterThan(1));
    expect(pages.first.start, 0);
    expect(pages.last.end, text.length);
    for (var i = 0; i < pages.length; i++) {
      expect(pages[i].end, greaterThan(pages[i].start));
      if (i + 1 < pages.length) {
        expect(pages[i].end, pages[i + 1].start);
      }
    }
    expect(paginator.isComplete, isTrue);
    expect(paginator.pageCount, pages.length);
  });

  test('每页内容排版高度不超过页面高度', () {
    final text = List.generate(
      80,
      (i) => '分页高度检查：一段足够长的中文文本，用来确保每一页都完全容纳在页面内。',
    ).join('\n');
    final paginator = build(text, width: 320, height: 260);
    const style = TextStyle(fontSize: 20, height: 1.6);
    var index = 0;
    TxtPage? page;
    while ((page = paginator.pageAt(index)) != null) {
      final painter = TextPainter(
        text: TextSpan(text: pageText(paginator, page!), style: style),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 320);
      expect(painter.height, lessThanOrEqualTo(261));
      index++;
    }
    expect(index, greaterThan(1));
  });

  test('offset 定位到包含该偏移的页', () {
    final text = List.generate(60, (i) => '定位测试行 $i 的文本内容。').join('\n');
    final paginator = build(text, width: 300, height: 240);
    for (final offset in [0, text.length ~/ 2, text.length - 1]) {
      final index = paginator.pageIndexOfOffset(offset);
      final page = paginator.pageAt(index);
      expect(page, isNotNull);
      expect(page!.start <= offset && offset < page.end, isTrue,
          reason: 'offset=$offset index=$index page=${page.start}-${page.end}');
    }
  });

  test('字号变大后页数增加', () {
    final text = List.generate(100, (i) => '字号与分页的关系测试，文本要足够长。').join('\n');
    final small = build(text, fontSize: 14);
    final large = build(text, fontSize: 26);
    expect(large.pageCount, greaterThan(small.pageCount));
  });

  test('空文本返回唯一的空页', () {
    final paginator = build('');
    final page = paginator.pageAt(0);
    expect(page, isNotNull);
    expect(page!.start, 0);
    expect(page.end, 0);
    expect(paginator.pageAt(1), isNull);
  });

  test('仅当存在下一页时 hasNext 为真', () {
    final text = List.generate(60, (i) => '翻页判断测试行 $i。').join('\n');
    final paginator = build(text, width: 300, height: 240);
    var index = 0;
    while (paginator.hasNext(index)) {
      index++;
    }
    final lastPage = paginator.pageAt(index);
    expect(lastPage, isNotNull);
    expect(lastPage!.end, text.length);
  });
}
