import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' hide ZLibEncoder, ZLibDecoder;
import 'package:ebook_reader/data/models/book.dart';
import 'package:ebook_reader/features/reader/toc/book_toc_service.dart';
import 'package:ebook_reader/features/reader/toc/epub_toc_parser.dart';
import 'package:ebook_reader/features/reader/toc/pdf_outline_parser.dart';
import 'package:ebook_reader/features/reader/toc/txt_toc_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('TXT 目录解析', () {
    const sample = '''
这是一本测试书。

前言
本书讲述了一个关于阅读器的故事。

第一卷 风起云涌
第一章 初入江湖
正文第一段，没有章节标题。
第二章：暗流涌动
正文第二段。
第3章 新的开始
正文第三段。

第二卷 天下大势
第1节 小节标题
小节正文。
Chapter 4 The Turning Point
English content here.
Part II Finale
Final content.

番外一 后日谈
番外内容。
''';

    test('识别卷、章、节、特殊章节、英文与番外并保留层级', () {
      final entries = TxtTocParser.parse(sample);
      final titles = entries.map((e) => e.title).toList();
      expect(titles, [
        '前言',
        '第一卷 风起云涌',
        '第一章 初入江湖',
        '第二章：暗流涌动',
        '第3章 新的开始',
        '第二卷 天下大势',
        '第1节 小节标题',
        'Chapter 4 The Turning Point',
        'Part II Finale',
        '番外一 后日谈',
      ]);
      // 最小层级为卷(0)，章节与特殊章节为 1，节为 2
      expect(entries[0].level, 1);
      expect(entries[1].level, 0);
      expect(entries[2].level, 1);
      expect(entries[6].level, 2);
      expect(entries[7].level, 1);
      expect(entries[8].level, 0);
      expect(entries[9].level, 1);

      // 偏移可精确定位
      for (final entry in entries) {
        final offset = int.parse(entry.locator!);
        expect(sample.startsWith(entry.title, offset), isTrue,
            reason: '${entry.title} offset=$offset');
      }
      expect(entries.first.percent!, lessThan(0.2));
      expect(entries.last.percent!, closeTo(1.0, 0.2));
    });

    test('避免把正文句子、带页码的目录行识别为章节', () {
      const tricky = '''
第一章讲述了主角
第二章讲述了很多故事。
第三章 目录行 ........ 12
第四章 正常标题
正文内容。
''';
      final entries = TxtTocParser.parse(tricky);
      expect(entries.map((e) => e.title).toList(), ['第四章 正常标题']);
    });

    test('Markdown 标题按 # 数量分级', () {
      const md = '# 第一部分\n正文\n## 第一章 开始\n正文\n### 小节\n正文\n';
      final entries = TxtTocParser.parse(md);
      expect(entries.map((e) => e.title).toList(), ['第一部分', '第一章 开始', '小节']);
      expect(entries.map((e) => e.level).toList(), [0, 1, 2]);
    });

    test('无强章节标题时回退到编号标题', () {
      const numbered = '1、起程\n正文内容。\n2. 远行\n更多正文。\n3．归来\n结束。\n';
      final entries = TxtTocParser.parse(numbered);
      expect(entries.map((e) => e.title).toList(), ['1、起程', '2. 远行', '3．归来']);
    });
  });

  group('EPUB 目录解析', () {
    Uint8List buildEpub(Map<String, String> files) {
      final archive = Archive();
      files.forEach((name, content) {
        archive.addFile(ArchiveFile.string(name, content));
      });
      return ZipEncoder().encodeBytes(archive);
    }

    String containerXml(String opfPath) => '''
<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="$opfPath" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
''';

    test('解析 EPUB2 NCX 层级目录并转换为 OPF 相对路径', () {
      final bytes = buildEpub({
        'mimetype': 'application/epub+zip',
        'META-INF/container.xml': containerXml('OEBPS/content.opf'),
        'OEBPS/content.opf': '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0">
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="c1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine toc="ncx"><itemref idref="c1"/></spine>
</package>
''',
        'OEBPS/toc.ncx': '''
<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <navMap>
    <navPoint id="v1" playOrder="1">
      <navLabel><text>第一卷 出发</text></navLabel>
      <content src="text/ch1.xhtml"/>
      <navPoint id="c1" playOrder="2">
        <navLabel><text>第一章 启程</text></navLabel>
        <content src="text/ch1.xhtml#c1"/>
        <navPoint id="s1" playOrder="3">
          <navLabel><text>第一节 清晨</text></navLabel>
          <content src="text/ch1.xhtml#s1"/>
        </navPoint>
      </navPoint>
      <navPoint id="c2" playOrder="4">
        <navLabel><text>第二章 远方</text></navLabel>
        <content src="text/ch2.xhtml"/>
      </navPoint>
    </navPoint>
    <navPoint id="after" playOrder="5">
      <navLabel><text>后记</text></navLabel>
      <content src="text/ch3.xhtml"/>
    </navPoint>
  </navMap>
</ncx>
''',
      });
      final toc = EpubTocParser.parseBytes(bytes);
      expect(toc.error, isNull);
      expect(toc.entries.map((e) => e.title).toList(), [
        '第一卷 出发',
        '第一章 启程',
        '第一节 清晨',
        '第二章 远方',
        '后记',
      ]);
      expect(toc.entries.map((e) => e.level).toList(), [0, 1, 2, 1, 0]);
      expect(toc.entries.map((e) => e.href).toList(), [
        'text/ch1.xhtml',
        'text/ch1.xhtml#c1',
        'text/ch1.xhtml#s1',
        'text/ch2.xhtml',
        'text/ch3.xhtml',
      ]);
      expect(toc.entries.every((e) => e.canJump), isTrue);
    });

    test('优先解析 EPUB3 nav 并保留无链接分组标题', () {
      final bytes = buildEpub({
        'mimetype': 'application/epub+zip',
        'META-INF/container.xml': containerXml('OEBPS/content.opf'),
        'OEBPS/content.opf': '''
<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="c1" href="Text/ch1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine><itemref idref="c1"/></spine>
</package>
''',
        'OEBPS/nav.xhtml': '''
<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<body>
  <nav epub:type="toc">
    <ol>
      <li>
        <a href="Text/ch1.xhtml">第一章 开篇</a>
        <ol>
          <li><a href="Text/ch1.xhtml#s1">第一节 细节</a></li>
        </ol>
      </li>
      <li>
        <span>第二卷</span>
        <ol>
          <li><a href="Text/ch2.xhtml">第二章 继续</a></li>
        </ol>
      </li>
    </ol>
  </nav>
</body>
</html>
''',
      });
      final toc = EpubTocParser.parseBytes(bytes);
      expect(toc.error, isNull);
      expect(toc.entries.map((e) => e.title).toList(), [
        '第一章 开篇',
        '第一节 细节',
        '第二卷',
        '第二章 继续',
      ]);
      expect(toc.entries.map((e) => e.level).toList(), [0, 1, 0, 1]);
      expect(toc.entries.map((e) => e.href).toList(), [
        'Text/ch1.xhtml',
        'Text/ch1.xhtml#s1',
        null,
        'Text/ch2.xhtml',
      ]);
      expect(toc.entries[2].canJump, isFalse);
    });

    test('损坏的 EPUB 返回错误而不是抛异常', () {
      final toc = EpubTocParser.parseBytes(Uint8List.fromList([1, 2, 3, 4]));
      expect(toc.error, isNotNull);
      expect(toc.entries, isEmpty);
    });
  });

  group('PDF 目录解析', () {
    String utf16Hex(String text) {
      final codes = <int>[0xFE, 0xFF];
      for (final unit in text.codeUnits) {
        codes
          ..add((unit >> 8) & 0xFF)
          ..add(unit & 0xFF);
      }
      return '<${codes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}>';
    }

    Uint8List buildClassicPdf() {
      final objects = <int, String>{
        1: '<< /Type /Catalog /Pages 2 0 R /Outlines 3 0 R /Names << /Dests 8 0 R >> >>',
        2: '<< /Type /Pages /Kids [4 0 R 5 0 R 6 0 R] /Count 3 >>',
        3: '<< /Type /Outlines /First 9 0 R /Last 12 0 R /Count 4 >>',
        4: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 400] >>',
        5: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 400] >>',
        6: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 400] >>',
        7: '<< /Length 0 >>\nstream\n\nendstream',
        8: '<< /Names [(named2) [5 0 R /Fit]] >>',
        9: '<< /Title ${utf16Hex('第一卷 出发')} /Parent 3 0 R /First 10 0 R /Next 12 0 R /Dest [4 0 R /Fit] >>',
        10: '<< /Title (Chapter 1 The Beginning) /Parent 9 0 R /First 11 0 R /A << /S /GoTo /D (named2) >> >>',
        11: '<< /Title ${utf16Hex('1.1 细节')} /Parent 10 0 R /Dest [6 0 R /Fit] >>',
        12: '<< /Title (Chapter 2 Encore) /Parent 3 0 R /Prev 9 0 R /A << /S /GoTo /D [6 0 R /Fit] >> >>',
      };
      final buffer = StringBuffer('%PDF-1.4\n');
      final offsets = <int, int>{};
      for (var num = 1; num <= 12; num++) {
        offsets[num] = latin1.encode(buffer.toString()).length;
        buffer.write('$num 0 obj\n${objects[num]}\nendobj\n');
      }
      final xrefOffset = latin1.encode(buffer.toString()).length;
      buffer.write('xref\n0 13\n0000000000 65535 f \n');
      for (var num = 1; num <= 12; num++) {
        buffer.write('${offsets[num]!.toString().padLeft(10, '0')} 00000 n \n');
      }
      buffer.write('trailer\n<< /Size 13 /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n');
      return Uint8List.fromList(latin1.encode(buffer.toString()));
    }

    Uint8List buildModernPdfWithObjectStream() {
      // 1..7 放入对象流 8；交叉引用流 9（Flate + PNG Up 预测器）
      final bodies = <int, String>{
        1: '<< /Type /Catalog /Pages 2 0 R /Outlines 5 0 R >>',
        2: '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>',
        3: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 400] >>',
        4: '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 400] >>',
        5: '<< /Type /Outlines /First 6 0 R /Last 7 0 R /Count 2 >>',
        6: '<< /Title ${utf16Hex('封面')} /Parent 5 0 R /Next 7 0 R /Dest [3 0 R /Fit] >>',
        7: '<< /Title (Chapter 1 Start) /Parent 5 0 R /Prev 6 0 R /Dest [4 0 R /Fit] >>',
      };
      // 先计算正文偏移（固定宽度头部，先占位后回填）
      final offsets = <int, int>{};
      var cursor = 0;
      final header = StringBuffer();
      for (var num = 1; num <= 7; num++) {
        offsets[num] = cursor;
        final body = bodies[num]!;
        cursor += body.length;
      }
      // 头部宽度固定后重新计算偏移
      final tempHeader = StringBuffer();
      for (var num = 1; num <= 7; num++) {
        tempHeader.write('$num ${offsets[num]!.toString().padLeft(6, '0')} ');
      }
      final headerLength = tempHeader.length;
      cursor = 0;
      for (var num = 1; num <= 7; num++) {
        offsets[num] = cursor;
        cursor += bodies[num]!.length;
      }
      header.clear();
      for (var num = 1; num <= 7; num++) {
        header.write('$num ${offsets[num]!.toString().padLeft(6, '0')} ');
      }
      expect(header.length, headerLength);
      final objStmPlain = utf8.encode('$header${bodies.values.join()}');
      final objStmCompressed = Uint8List.fromList(ZLibEncoder().convert(objStmPlain));

      final bytes = BytesBuilder();
      void addAscii(String s) => bytes.add(latin1.encode(s));
      addAscii('%PDF-1.5\n%\xE2\xE3\xCF\xD3\n');

      final offset8 = bytes.length;
      addAscii(
        '8 0 obj\n<< /Type /ObjStm /N 7 /First $headerLength /Filter /FlateDecode '
        '/Length ${objStmCompressed.length} >>\nstream\n',
      );
      bytes.add(objStmCompressed);
      addAscii('\nendstream\nendobj\n');

      final offset9 = bytes.length;
      // W=[1 2 1]，共 10 条记录（对象 0..9）
      final rows = <List<int>>[];
      rows.add([0, 0, 0, 0]);
      for (var num = 1; num <= 7; num++) {
        rows.add([2, 0, 8, num - 1]);
      }
      rows.add([1, (offset8 >> 8) & 0xFF, offset8 & 0xFF, 0]);
      rows.add([1, (offset9 >> 8) & 0xFF, offset9 & 0xFF, 0]);

      // PNG Up 预测器编码
      final predictor = <int>[];
      var previous = [0, 0, 0, 0];
      for (final row in rows) {
        predictor.add(2);
        for (var i = 0; i < 4; i++) {
          predictor.add((row[i] - previous[i]) & 0xFF);
        }
        previous = row;
      }
      final xrefCompressed = Uint8List.fromList(ZLibEncoder().convert(predictor));
      addAscii(
        '9 0 obj\n<< /Type /XRef /Size 10 /W [1 2 1] /Index [0 10] /Root 1 0 R '
        '/Filter /FlateDecode /DecodeParms << /Predictor 12 /Columns 4 >> '
        '/Length ${xrefCompressed.length} >>\nstream\n',
      );
      bytes.add(xrefCompressed);
      addAscii('\nendstream\nendobj\n');
      addAscii('startxref\n$offset9\n%%EOF\n');
      return bytes.toBytes();
    }

    test('经典 PDF：解析层级大纲、UTF-16 标题与命名目标', () {
      final result = PdfOutlineParser.parse(buildClassicPdf());
      expect(result.pageCount, 3);
      expect(result.hasOutline, isTrue);
      final items = result.outline;
      expect(items.map((e) => e.title).toList(), [
        '第一卷 出发',
        'Chapter 1 The Beginning',
        '1.1 细节',
        'Chapter 2 Encore',
      ]);
      expect(items.map((e) => e.level).toList(), [0, 1, 2, 0]);
      expect(items.map((e) => e.pageIndex).toList(), [0, 1, 2, 2]);
    });

    test('PDF 1.5：解析压缩对象流与交叉引用流', () {
      final result = PdfOutlineParser.parse(buildModernPdfWithObjectStream());
      expect(result.pageCount, 2);
      expect(result.outline.map((e) => e.title).toList(), ['封面', 'Chapter 1 Start']);
      expect(result.outline.map((e) => e.pageIndex).toList(), [0, 1]);
      expect(result.outline.map((e) => e.level).toList(), [0, 0]);
    });

    test('无大纲 PDF 返回空大纲但正确统计页数', () {
      final bytes = buildClassicPdf();
      final text = latin1.decode(bytes).replaceAll('/Outlines 3 0 R', '');
      final result = PdfOutlineParser.parse(Uint8List.fromList(latin1.encode(text)));
      expect(result.outline, isEmpty);
      expect(result.pageCount, 3);
    });

    test('解析准确率统计：目录条目与页码全部命中（≥95%）', () {
      final result = PdfOutlineParser.parse(buildClassicPdf());
      final expected = [
        ('第一卷 出发', 0),
        ('Chapter 1 The Beginning', 1),
        ('1.1 细节', 2),
        ('Chapter 2 Encore', 2),
      ];
      var matched = 0;
      for (final item in expected) {
        final found = result.outline.any(
          (entry) => entry.title == item.$1 && entry.pageIndex == item.$2,
        );
        if (found) matched++;
      }
      final accuracy = matched / expected.length;
      expect(accuracy, greaterThanOrEqualTo(0.95));
    });
  });

  group('BookTocService 统一加载', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ebook_toc_service_test');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('TXT 文件自动解析出章节', () async {
      final file = File(p.join(tempDir.path, 'book.txt'));
      await file.writeAsString('第一章 开始\n内容内容\n第二章 继续\n更多内容\n');
      final toc = await BookTocService.load(BookFormat.txt, file.path);
      expect(toc.error, isNull);
      expect(toc.entries.map((e) => e.title).toList(), ['第一章 开始', '第二章 继续']);
    });

    test('PDF 无大纲时按页生成兜底目录', () async {
      final file = File(p.join(tempDir.path, 'book.pdf'));
      // 构造一个仅含 2 页、无大纲的 PDF
      const body = '''%PDF-1.4
1 0 obj
<< /Type /Catalog /Pages 2 0 R >>
endobj
2 0 obj
<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 >>
endobj
3 0 obj
<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 400] >>
endobj
4 0 obj
<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 400] >>
endobj
''';
      final offsets = <int>[0];
      final buffer = StringBuffer();
      // 逐对象写入并记录偏移
      final header = '%PDF-1.4\n';
      buffer.write(header);
      final objects = body.split(RegExp(r'(?=\d+ 0 obj)')).skip(1).toList();
      for (final obj in objects) {
        offsets.add(latin1.encode(buffer.toString()).length);
        buffer.write(obj);
      }
      final xrefOffset = latin1.encode(buffer.toString()).length;
      buffer.write('xref\n0 ${offsets.length}\n0000000000 65535 f \n');
      for (var i = 1; i < offsets.length; i++) {
        buffer.write('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
      }
      buffer.write(
        'trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n',
      );
      await file.writeAsBytes(latin1.encode(buffer.toString()), flush: true);

      final toc = await BookTocService.load(BookFormat.pdf, file.path);
      expect(toc.error, isNull);
      expect(toc.entries.length, 2);
      expect(toc.entries.map((e) => e.title).toList(), ['第 1 页', '第 2 页']);
      expect(toc.entries.map((e) => e.locator).toList(), ['0', '1']);
      expect(toc.notice, isNotNull);
    });

    test('EPUB 文件自动解析', () async {
      final archive = Archive();
      void add(String name, String content) {
        archive.addFile(ArchiveFile.string(name, content));
      }

      add('mimetype', 'application/epub+zip');
      add('META-INF/container.xml', '''
<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
<rootfiles><rootfile full-path="content.opf" media-type="application/oebps-package+xml"/></rootfiles>
</container>''');
      add('content.opf', '''
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
<manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/></manifest>
<spine></spine></package>''');
      add('nav.xhtml', '''
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<body><nav epub:type="toc"><ol><li><a href="ch1.xhtml">第一章</a></li></ol></nav></body></html>''');
      final file = File(p.join(tempDir.path, 'book.epub'));
      await file.writeAsBytes(ZipEncoder().encodeBytes(archive), flush: true);

      final toc = await BookTocService.load(BookFormat.epub, file.path);
      expect(toc.error, isNull);
      expect(toc.entries.single.title, '第一章');
      expect(toc.entries.single.href, 'ch1.xhtml');
    });
  });
}
