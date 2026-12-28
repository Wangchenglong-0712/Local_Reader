import 'dart:io';
import 'dart:typed_data';

import 'package:pdfx/pdfx.dart';

import '../../../core/text_decode.dart';
import '../../../data/models/book.dart';
import 'epub_toc_parser.dart';
import 'pdf_outline_parser.dart';
import 'toc_models.dart';
import 'txt_toc_parser.dart';

/// 统一扫描并解析书籍目录。
class BookTocService {
  BookTocService._();

  static Future<BookToc> load(BookFormat format, String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      return const BookToc(error: '书籍文件不存在，无法解析目录');
    }
    try {
      switch (format) {
        case BookFormat.txt:
          final bytes = await file.readAsBytes();
          final text = decodeBookBytes(bytes);
          final entries = TxtTocParser.parse(text);
          if (entries.isEmpty) {
            return const BookToc(notice: '未识别到章节标题');
          }
          return BookToc(entries: entries);
        case BookFormat.epub:
          final bytes = await file.readAsBytes();
          return EpubTocParser.parseBytes(bytes);
        case BookFormat.pdf:
          final bytes = await file.readAsBytes();
          return await _loadPdf(filePath, bytes);
      }
    } catch (e) {
      return BookToc(error: '目录解析失败：$e');
    }
  }

  static Future<BookToc> _loadPdf(String filePath, Uint8List bytes) async {
    final result = PdfOutlineParser.parse(bytes);
    var pageCount = result.pageCount;
    if (pageCount <= 0) {
      pageCount = await _probePdfPageCount(filePath);
    }

    if (result.outline.isNotEmpty) {
      var minLevel = result.outline.first.level;
      for (final item in result.outline) {
        if (item.level < minLevel) minLevel = item.level;
      }
      final entries = <TocEntry>[];
      for (final item in result.outline) {
        final pageIndex = item.pageIndex;
        double? percent;
        if (pageIndex != null && pageCount > 0) {
          percent = ((pageIndex + 1) / pageCount).clamp(0.0, 1.0);
        }
        entries.add(
          TocEntry(
            title: item.title,
            level: (item.level - minLevel).clamp(0, 5),
            locator: pageIndex?.toString(),
            percent: percent,
          ),
        );
      }
      return BookToc(entries: entries);
    }

    if (pageCount > 0) {
      final entries = <TocEntry>[
        for (var i = 0; i < pageCount; i++)
          TocEntry(
            title: '第 ${i + 1} 页',
            level: 0,
            locator: '$i',
            percent: ((i + 1) / pageCount).clamp(0.0, 1.0),
          ),
      ];
      return BookToc(
        entries: entries,
        notice: '未发现内置目录大纲，已按页生成章节导航',
      );
    }
    return const BookToc(notice: '未能解析该 PDF 的目录结构');
  }

  /// 解析器无法得到页数时的兜底：用 pdfx 打开文档读取页数
  static Future<int> _probePdfPageCount(String filePath) async {
    PdfDocument? document;
    try {
      document = await PdfDocument.openFile(filePath);
      return document.pagesCount;
    } catch (_) {
      return 0;
    } finally {
      try {
        await document?.close();
      } catch (_) {}
    }
  }
}
