import 'dart:async';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show MemoryImage;
import 'package:pdfx/pdfx.dart';

class _PdfPageEntry {
  _PdfPageEntry({required this.bytes, required this.box});

  final Uint8List bytes;
  final Size box;
}

/// PDF 页面渲染缓存。
///
/// PDF 原生渲染在 Android 上不支持并行，所有渲染请求都通过内部队列串行执行；
/// 页面按 LRU 顺序缓存，超出上限后淘汰最久未使用的页面并释放图片缓存。
class PdfPageCache extends ChangeNotifier {
  PdfPageCache(this._document, {this.maxEntries = 8});

  final PdfDocument _document;
  final int maxEntries;
  final Map<int, _PdfPageEntry> _entries = {};
  final Map<int, Size> _inFlight = {};
  final Set<int> _errors = {};
  Future<void> _queue = Future<void>.value();
  bool _disposed = false;

  /// 获取已渲染页面的图片字节（同时刷新 LRU 顺序），未渲染完成返回 null。
  Uint8List? bytesOf(int index) {
    final entry = _entries.remove(index);
    if (entry == null) return null;
    _entries[index] = entry;
    return entry.bytes;
  }

  bool hasError(int index) => _errors.contains(index);

  /// 请求以 [box] 的像素尺寸渲染第 [index] 页（从 0 开始）。
  void request(int index, Size box) {
    if (_disposed || index < 0 || index >= _document.pagesCount) return;
    if (box.width <= 0 || box.height <= 0) return;
    final existing = _entries[index];
    if (existing != null && existing.box == box) {
      bytesOf(index);
      return;
    }
    if (_inFlight[index] == box) return;
    _inFlight[index] = box;
    _enqueue(() => _render(index, box));
  }

  Future<void> _enqueue(Future<void> Function() task) {
    final next = _queue.then((_) => task());
    _queue = next.catchError((_) {});
    return next;
  }

  Future<void> _render(int index, Size box) async {
    try {
      if (_disposed || _inFlight[index] != box) return;
      final page = await _document.getPage(index + 1);
      try {
        if (_disposed) return;
        final aspect = page.width / page.height;
        var renderWidth = box.width;
        var renderHeight = box.height;
        if (renderWidth / renderHeight > aspect) {
          renderWidth = renderHeight * aspect;
        } else {
          renderHeight = renderWidth / aspect;
        }
        final image = await page.render(
          width: renderWidth,
          height: renderHeight,
          format: PdfPageImageFormat.png,
          backgroundColor: '#FFFFFF',
        );
        if (image == null || image.bytes.isEmpty) {
          throw StateError('empty page image');
        }
        if (_disposed) return;
        final old = _entries.remove(index);
        if (old != null) {
          unawaited(MemoryImage(old.bytes).evict());
        }
        _entries[index] = _PdfPageEntry(bytes: image.bytes, box: box);
        _errors.remove(index);
        _evictIfNeeded();
        notifyListeners();
      } finally {
        await page.close();
      }
    } catch (_) {
      if (!_disposed) {
        _errors.add(index);
        notifyListeners();
      }
    } finally {
      if (_inFlight[index] == box) _inFlight.remove(index);
    }
  }

  void _evictIfNeeded() {
    while (_entries.length > maxEntries) {
      final oldestKey = _entries.keys.first;
      final removed = _entries.remove(oldestKey);
      if (removed != null) {
        unawaited(MemoryImage(removed.bytes).evict());
      }
    }
  }

  void clear() {
    for (final entry in _entries.values) {
      unawaited(MemoryImage(entry.bytes).evict());
    }
    _entries.clear();
    _errors.clear();
    _inFlight.clear();
  }

  @override
  void dispose() {
    _disposed = true;
    clear();
    super.dispose();
  }
}
