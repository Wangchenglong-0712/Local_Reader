import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// 本地回环 HTTP 服务：仅监听 127.0.0.1，为 EPUB 阅读页提供静态资源和书籍文件，全程离线。
class EpubServer {
  EpubServer._(this._server, this._bookFilePath);

  final HttpServer _server;
  final String _bookFilePath;

  static final RegExp _safeAssetName = RegExp(r'^[A-Za-z0-9_.\-]+$');

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  static Future<EpubServer> start(String bookFilePath) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final instance = EpubServer._(server, bookFilePath);
    server.listen(instance._handle, onError: (_) {});
    return instance;
  }

  String readerUrl({String? startCfi}) {
    final params = <String, String>{
      'book': '/book.epub',
      if (startCfi != null && startCfi.isNotEmpty) 'start': startCfi,
    };
    final query = params.entries
        .map((e) =>
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
    return '$baseUrl/reader/index.html?$query';
  }

  Future<void> close() async {
    await _server.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        await response.close();
        return;
      }
      final path = request.uri.path;
      if (path == '/reader/index.html' || path.startsWith('/reader/')) {
        await _serveAsset(path.substring('/reader/'.length), request, response);
        return;
      }
      if (path == '/book.epub') {
        await _serveBook(request, response);
        return;
      }
      response.statusCode = HttpStatus.notFound;
      await response.close();
    } catch (_) {
      try {
        response.statusCode = HttpStatus.internalServerError;
        await response.close();
      } catch (_) {
        // 连接可能已断开
      }
    }
  }

  Future<void> _serveAsset(
    String name,
    HttpRequest request,
    HttpResponse response,
  ) async {
    final assetName = name.isEmpty ? 'index.html' : name;
    if (!_safeAssetName.hasMatch(assetName)) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    try {
      final data = await rootBundle.load('assets/epub_reader/$assetName');
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      response.headers.set(HttpHeaders.contentTypeHeader, _contentType(assetName));
      response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      response.contentLength = bytes.length;
      if (request.method != 'HEAD') {
        response.add(bytes);
      }
      await response.close();
    } catch (_) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
    }
  }

  Future<void> _serveBook(
    HttpRequest request,
    HttpResponse response,
  ) async {
    final file = File(_bookFilePath);
    if (!await file.exists()) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    final total = await file.length();
    response.headers.set(HttpHeaders.contentTypeHeader, 'application/epub+zip');
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');

    var start = 0;
    var end = total - 1;
    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final spec = rangeHeader.substring('bytes='.length).split('-');
      if (spec.length == 2) {
        final rawStart = spec[0].trim();
        final rawEnd = spec[1].trim();
        final parsedStart = rawStart.isEmpty ? null : int.tryParse(rawStart);
        final parsedEnd = rawEnd.isEmpty ? null : int.tryParse(rawEnd);
        if (parsedStart != null) {
          start = parsedStart;
          if (parsedEnd != null && parsedEnd < total) {
            end = parsedEnd;
          }
        } else if (parsedEnd != null) {
          start = (total - parsedEnd).clamp(0, total);
        }
      }
      if (start < 0 || start >= total || end < start) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
        await response.close();
        return;
      }
      response.statusCode = HttpStatus.partialContent;
      response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$total');
    }

    final length = total == 0 ? 0 : end - start + 1;
    response.contentLength = length;
    if (request.method == 'HEAD' || length == 0) {
      await response.close();
      return;
    }
    await response.addStream(file.openRead(start, end + 1));
    await response.close();
  }

  String _contentType(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.html') || lower.endsWith('.htm')) {
      return 'text/html; charset=utf-8';
    }
    if (lower.endsWith('.js')) return 'application/javascript; charset=utf-8';
    if (lower.endsWith('.css')) return 'text/css; charset=utf-8';
    if (lower.endsWith('.json')) return 'application/json; charset=utf-8';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.svg')) return 'image/svg+xml';
    return 'application/octet-stream';
  }
}
