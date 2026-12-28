import 'dart:convert';
import 'dart:io';

import 'package:ebook_reader/features/reader/epub/epub_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late File bookFile;
  late EpubServer server;

  setUp(() async {
    // 测试框架默认会把 HttpClient 请求替换为 400，这里恢复真实本机回环请求
    HttpOverrides.global = null;
    tempDir = await Directory.systemTemp.createTemp('epub_server_test');
    bookFile = File(p.join(tempDir.path, 'book.epub'));
    await bookFile.writeAsBytes(List.generate(1000, (i) => i % 251));
    server = await EpubServer.start(bookFile.path);
  });

  tearDown(() async {
    await server.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('readerUrl 携带书籍路径与起始 CFI', () {
    final url = server.readerUrl(startCfi: 'epubcfi(/6/4!/4/2/2/1:0)');
    expect(url, startsWith('${server.baseUrl}/reader/index.html?'));
    final uri = Uri.parse(url);
    expect(uri.queryParameters['book'], '/book.epub');
    expect(uri.queryParameters['start'], 'epubcfi(/6/4!/4/2/2/1:0)');
  });

  test('提供阅读页静态资源', () async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse('${server.baseUrl}/reader/index.html'));
      final response = await request.close();
      expect(response.statusCode, 200);
      expect(response.headers.contentType?.mimeType, 'text/html');
      final body = utf8.decode(
        await response.fold<List<int>>(<int>[], (acc, chunk) => acc..addAll(chunk)),
      );
      expect(body, contains('epub.min.js'));

      final jsResponse = await (await client.getUrl(
        Uri.parse('${server.baseUrl}/reader/epub.min.js'),
      ))
          .close();
      expect(jsResponse.statusCode, 200);
      await jsResponse.drain<void>();
    } finally {
      client.close();
    }
  });

  test('返回书籍文件并支持 Range 请求', () async {
    final client = HttpClient();
    try {
      final full = await (await client.getUrl(Uri.parse('${server.baseUrl}/book.epub'))).close();
      expect(full.statusCode, 200);
      final bytes = await full.fold<List<int>>(<int>[], (acc, chunk) => acc..addAll(chunk));
      expect(bytes.length, 1000);

      final rangeRequest = await client.getUrl(Uri.parse('${server.baseUrl}/book.epub'));
      rangeRequest.headers.set(HttpHeaders.rangeHeader, 'bytes=100-199');
      final rangeResponse = await rangeRequest.close();
      expect(rangeResponse.statusCode, 206);
      expect(rangeResponse.headers.value(HttpHeaders.contentRangeHeader), 'bytes 100-199/1000');
      final part = await rangeResponse.fold<List<int>>(<int>[], (acc, chunk) => acc..addAll(chunk));
      expect(part.length, 100);
      expect(part.first, 100 % 251);
    } finally {
      client.close();
    }
  });

  test('未知路径与路径穿越返回 404', () async {
    final client = HttpClient();
    try {
      final notFound = await (await client.getUrl(Uri.parse('${server.baseUrl}/nope'))).close();
      expect(notFound.statusCode, 404);
      await notFound.drain<void>();

      final traversal = await (await client.getUrl(
        Uri.parse('${server.baseUrl}/reader/..%2Fsecret.txt'),
      ))
          .close();
      expect(traversal.statusCode, 404);
      await traversal.drain<void>();
    } finally {
      client.close();
    }
  });
}
