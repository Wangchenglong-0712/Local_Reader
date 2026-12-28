import 'dart:math' as math;

import 'package:flutter/widgets.dart';

class TxtPage {
  const TxtPage({required this.start, required this.end});

  final int start;
  final int end;

  int get length => end - start;
}

/// 基于 TextPainter 行度量的懒分页器。
///
/// 分页按需推进：只有访问到的页才会排版，避免打开大文件时一次性全文计算。
/// 页与页之间以字符偏移为边界，同一份文本在相同排版参数下分页结果稳定。
class TxtPaginator {
  TxtPaginator({
    required this.text,
    required this.textStyle,
    required this.maxWidth,
    required this.maxHeight,
    this.textScaler = TextScaler.noScaling,
  }) : assert(maxWidth > 0 && maxHeight > 0);

  final String text;
  final TextStyle textStyle;
  final double maxWidth;
  final double maxHeight;
  final TextScaler textScaler;

  final List<int> _pageStarts = [0];
  bool _complete = false;
  int _guess = 400;

  bool get isComplete => _complete;

  /// 总页数（会触发全量分页，大文件有开销，界面展示进度请优先使用百分比）
  int get pageCount {
    while (!_complete) {
      _paginateNext();
    }
    return _pageStarts.length;
  }

  /// 获取第 [index] 页，越界返回 null
  TxtPage? pageAt(int index) {
    if (index < 0) return null;
    // 需要确保存在第 index 页，且知道它的结束位置（下一页起点或全文结束）
    while (!_complete && index >= _pageStarts.length - 1) {
      final before = _pageStarts.length;
      _paginateNext();
      if (_pageStarts.length == before && _complete) break;
    }
    if (index >= _pageStarts.length) return null;
    final start = _pageStarts[index];
    final int end;
    if (index + 1 < _pageStarts.length) {
      end = _pageStarts[index + 1];
    } else if (_complete) {
      end = text.length;
    } else {
      return null;
    }
    return TxtPage(start: start, end: end);
  }

  bool hasNext(int index) => pageAt(index + 1) != null;

  /// 页面实际渲染的文本：去掉末尾的换行符，避免独立排版时多出空行导致越界
  String pageDisplayText(TxtPage page) {
    var end = page.end;
    while (end > page.start && text.codeUnitAt(end - 1) == 0x0A) {
      end--;
    }
    return text.substring(page.start, end);
  }

  /// 返回 [offset] 所在页的页码（会把分页推进到覆盖该偏移的位置）
  int pageIndexOfOffset(int offset) {
    final target = offset.clamp(0, text.length);
    while (!_complete && _pageStarts.last <= target) {
      _paginateNext();
    }
    var low = 0;
    var high = _pageStarts.length - 1;
    while (low < high) {
      final mid = (low + high + 1) ~/ 2;
      if (_pageStarts[mid] <= target) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return low;
  }

  void _paginateNext() {
    if (_complete) return;
    final start = _pageStarts.last;
    if (start >= text.length) {
      _complete = true;
      return;
    }

    final maxGuess = math.max(32, text.length - start);
    var guess = _guess.clamp(32, maxGuess).toInt();

    while (true) {
      final limit = math.min(text.length, start + guess);
      final slice = text.substring(start, limit);
      final painter = TextPainter(
        text: TextSpan(text: slice, style: textStyle),
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
        maxLines: null,
      )..layout(maxWidth: maxWidth);
      final lines = painter.computeLineMetrics();
      final reachedEnd = limit >= text.length;

      // 计算能完整放进本页高度的行数
      var fit = 0;
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final top = line.baseline - line.ascent;
        final lineBottom = top + line.height;
        if (lineBottom <= maxHeight + 0.5) {
          fit = i + 1;
        } else {
          break;
        }
      }

      if (reachedEnd) {
        if (lines.isEmpty || fit >= lines.length) {
          _complete = true;
          return;
        }
        final nextStart = _offsetAtLineStart(painter, lines, fit, start);
        if (nextStart <= start || nextStart >= text.length) {
          _complete = true;
          return;
        }
        _pageStarts.add(nextStart);
        _guess = math.max(64, nextStart - start + 24);
        return;
      }

      // 分块被截断时最后一行可能是残行，不能当作完整行处理
      final usable = lines.length - 1;
      if (fit >= usable) {
        guess = math.min(text.length - start, guess * 2);
        continue;
      }

      final cutLine = math.max(1, fit);
      final nextStart = _offsetAtLineStart(painter, lines, cutLine, start);
      if (nextStart <= start || nextStart >= text.length) {
        // 零宽字符等极端情况：强制前进一个字符，避免死循环
        _pageStarts.add(start + 1);
        _guess = 64;
        return;
      }
      _pageStarts.add(nextStart);
      _guess = math.max(64, nextStart - start + 24);
      return;
    }
  }

  int _offsetAtLineStart(
    TextPainter painter,
    List<LineMetrics> lines,
    int lineIndex,
    int pageStart,
  ) {
    final line = lines[lineIndex];
    final midY = line.baseline - line.ascent + line.height / 2;
    final position = painter.getPositionForOffset(Offset(0, midY));
    var offset = pageStart + position.offset;
    // 若落点停在上一行的换行符上，推进到下一行首字符，避免新页以空行开头导致越界
    while (offset < text.length && text.codeUnitAt(offset) == 0x0A) {
      offset++;
    }
    return offset;
  }
}
