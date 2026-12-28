import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:charset/charset.dart';

/// PDF 内置书签（大纲）条目。
class PdfTocItem {
  const PdfTocItem({
    required this.title,
    required this.level,
    this.pageIndex,
  });

  final String title;
  final int level;

  /// 目标页面的 0 基索引，无法解析时为 null
  final int? pageIndex;
}

class PdfOutlineResult {
  const PdfOutlineResult({
    this.outline = const [],
    this.pageCount = 0,
  });

  final List<PdfTocItem> outline;
  final int pageCount;

  bool get hasOutline => outline.isNotEmpty;
}

/// 纯 Dart 的 PDF 大纲解析器。
///
/// 支持经典 xref 表与 PDF 1.5+ 的交叉引用流/对象流（FlateDecode + PNG 预测器），
/// 解析 Catalog -> Outlines 层级树，并将目标解析为 0 基页码；
/// 加密 PDF 仅尝试统计页数，不解析大纲。
class PdfOutlineParser {
  PdfOutlineParser._();

  static PdfOutlineResult parse(Uint8List bytes) {
    if (bytes.isEmpty) return const PdfOutlineResult();
    try {
      final doc = _PdfDoc(bytes);
      doc.load();
      final pageCount = doc.pageCount;
      if (doc.encrypted) {
        return PdfOutlineResult(pageCount: pageCount);
      }
      final outline = doc.extractOutline();
      return PdfOutlineResult(outline: outline, pageCount: pageCount);
    } catch (_) {
      return const PdfOutlineResult();
    }
  }
}

class _PdfName {
  const _PdfName(this.value);
  final String value;
}

class _PdfString {
  const _PdfString(this.bytes);
  final Uint8List bytes;
}

class _PdfRef {
  const _PdfRef(this.num, this.gen);
  final int num;
  final int gen;
}

class _PdfStream {
  const _PdfStream(this.dict, this.raw);
  final Map<String, dynamic> dict;
  final Uint8List raw;
}

class _XrefEntry {
  const _XrefEntry({this.offset, this.objStm, this.index});
  final int? offset;
  final int? objStm;
  final int? index;
}

class _ParsedIndirect {
  const _ParsedIndirect(this.num, this.object);
  final int num;
  final dynamic object;
}

class _PdfDoc {
  _PdfDoc(this.bytes);

  final Uint8List bytes;
  final Map<int, _XrefEntry> _xref = {};
  final Map<String, dynamic> _trailer = {};
  final Map<int, dynamic> _cache = {};
  final Set<int> _resolving = {};
  final Map<int, Uint8List> _objStmDataCache = {};
  final Map<int, List<int>> _objStmIndexCache = {};
  final Map<int, int> _pageIndexByObj = {};
  Map<String, dynamic>? _namedDests;
  int _pageCount = 0;
  bool _loaded = false;
  bool encrypted = false;

  int get pageCount => _pageCount;

  void load() {
    if (_loaded) return;
    _loaded = true;
    final start = _findStartXref();
    if (start != null) {
      try {
        _parseXrefChainAt(start, 0);
      } catch (_) {
        // 交叉引用损坏时尝试全文件扫描
      }
    }
    if (_trailer['Root'] == null) {
      _fallbackScan();
    }
    if (_trailer['Encrypt'] != null) encrypted = true;
    _resolveRootFallback();
    _buildPageIndex();
  }

  // ---------------------------------------------------------------- xref

  int? _findStartXref() {
    const token = 'startxref';
    final tokenBytes = token.codeUnits;
    for (var i = bytes.length - tokenBytes.length; i >= 0; i--) {
      var matched = true;
      for (var j = 0; j < tokenBytes.length; j++) {
        if (bytes[i + j] != tokenBytes[j]) {
          matched = false;
          break;
        }
      }
      if (!matched) continue;
      final parser = _PdfParser(bytes, i + tokenBytes.length);
      final value = parser.parseObject();
      if (value is int && value > 0 && value < bytes.length) return value;
      return null;
    }
    return null;
  }

  void _parseXrefChainAt(int offset, int depth) {
    if (depth > 20 || offset < 0 || offset >= bytes.length) return;
    final parser = _PdfParser(bytes, offset);
    parser.skipWhitespace();
    if (parser.consumeKeyword('xref')) {
      _parseClassicXref(parser, depth);
      return;
    }
    final parsed = _parseIndirectAt(offset);
    if (parsed != null && parsed.object is _PdfStream) {
      _parseXrefStream(parsed.object as _PdfStream, depth);
    }
  }

  void _parseClassicXref(_PdfParser parser, int depth) {
    while (parser.pos < bytes.length) {
      parser.skipWhitespace();
      if (parser.pos >= bytes.length) return;
      if (parser.consumeKeyword('trailer')) {
        final dict = parser.parseObject();
        if (dict is Map) {
          _mergeTrailer(dict.cast<String, dynamic>());
          final xrefStm = _asInt(dict['XRefStm']);
          if (xrefStm != null) {
            try {
              _parseXrefChainAt(xrefStm, depth + 1);
            } catch (_) {}
          }
          final prev = _asInt(dict['Prev']);
          if (prev != null) {
            _parseXrefChainAt(prev, depth + 1);
          }
        }
        return;
      }
      final start = parser.parseObject();
      final count = parser.parseObject();
      if (start is! int || count is! int || count < 0 || count > 5000000) return;
      for (var i = 0; i < count; i++) {
        parser.skipWhitespace();
        if (parser.pos >= bytes.length) return;
        final entryOffset = parser.parseObject();
        final gen = parser.parseObject();
        final type = parser.readToken();
        if (entryOffset is! int || gen is! int || type.isEmpty) return;
        if (type == 'n') {
          final num = start + i;
          _xref.putIfAbsent(num, () => _XrefEntry(offset: entryOffset));
        } else if (type != 'f') {
          return;
        }
      }
    }
  }

  void _parseXrefStream(_PdfStream stream, int depth) {
    final dict = stream.dict;
    _mergeTrailer(dict);
    if (dict['Encrypt'] != null) encrypted = true;
    final w = dict['W'];
    if (w is! List || w.length < 3) return;
    final w0 = _asInt(w[0]) ?? 0;
    final w1 = _asInt(w[1]) ?? 0;
    final w2 = _asInt(w[2]) ?? 0;
    final entryWidth = w0 + w1 + w2;
    if (entryWidth <= 0) return;

    Uint8List data;
    try {
      data = _decodeStreamData(dict, stream.raw, allowResolve: false, hintColumns: entryWidth);
    } catch (_) {
      data = stream.raw;
      if (_filterNames(dict['Filter'], resolveValues: false).isNotEmpty) return;
    }

    final size = _asInt(dict['Size']) ?? 0;
    final ranges = <int>[];
    final index = dict['Index'];
    if (index is List) {
      for (final value in index) {
        final intValue = _asInt(value);
        if (intValue != null) ranges.add(intValue);
      }
    }
    if (ranges.isEmpty || ranges.length.isOdd) {
      ranges
        ..clear()
        ..add(0)
        ..add(size);
    }

    var pos = 0;
    for (var r = 0; r + 1 < ranges.length; r += 2) {
      final start = ranges[r];
      final count = ranges[r + 1];
      for (var i = 0; i < count; i++) {
        if (pos + entryWidth > data.length) break;
        final typeValue = w0 == 0 ? 1 : _readBigEndian(data, pos, w0);
        final field1 = _readBigEndian(data, pos + w0, w1);
        final field2 = _readBigEndian(data, pos + w0 + w1, w2);
        pos += entryWidth;
        final num = start + i;
        if (typeValue == 1) {
          _xref.putIfAbsent(num, () => _XrefEntry(offset: field1));
        } else if (typeValue == 2) {
          _xref.putIfAbsent(num, () => _XrefEntry(objStm: field1, index: field2));
        }
      }
    }

    final prev = _asInt(dict['Prev']);
    if (prev != null) {
      _parseXrefChainAt(prev, depth + 1);
    }
  }

  void _mergeTrailer(Map<String, dynamic> dict) {
    for (final entry in dict.entries) {
      if (entry.key == 'Prev' || entry.key == 'XRefStm' || entry.key == 'Length') continue;
      _trailer.putIfAbsent(entry.key, () => entry.value);
    }
  }

  void _fallbackScan() {
    final String latin;
    try {
      latin = latin1.decode(bytes);
    } catch (_) {
      return;
    }
    final objRe = RegExp(r'(\d{1,10})\s+(\d{1,5})\s+obj\b');
    for (final match in objRe.allMatches(latin)) {
      final num = int.tryParse(match.group(1)!);
      if (num == null) continue;
      _xref.putIfAbsent(num, () => _XrefEntry(offset: match.start));
    }
    final trailerRe = RegExp(r'trailer\s*<<');
    for (final match in trailerRe.allMatches(latin)) {
      final parser = _PdfParser(bytes, match.end - 2);
      final dict = parser.parseObject();
      if (dict is Map) {
        _mergeTrailer(dict.cast<String, dynamic>());
      }
    }
    if (_trailer['Root'] == null) {
      final catalogRe = RegExp(r'/Type\s*/Catalog\b');
      final match = catalogRe.firstMatch(latin);
      if (match != null) {
        final before = latin.substring(0, match.start);
        final objMatches = objRe.allMatches(before).toList();
        if (objMatches.isNotEmpty) {
          final last = objMatches.last;
          final num = int.tryParse(last.group(1)!);
          if (num != null) {
            _xref.putIfAbsent(num, () => _XrefEntry(offset: last.start));
            _trailer['Root'] = _PdfRef(num, 0);
          }
        }
      }
    }
  }

  void _resolveRootFallback() {
    if (_asMap(resolve(_trailer['Root'])) != null) return;
    if (_xref.isEmpty || _xref.length > 8000) return;
    for (final num in _xref.keys.toList()) {
      try {
        final dict = _asMap(getObject(num));
        if (dict == null) continue;
        final type = _nameOf(dict['Type']);
        if (type == 'Catalog' && dict.containsKey('Pages')) {
          _trailer['Root'] = _PdfRef(num, 0);
          return;
        }
      } catch (_) {
        continue;
      }
    }
  }

  // ---------------------------------------------------------------- objects

  dynamic resolve(dynamic value) {
    if (value is _PdfRef) return getObject(value.num);
    return value;
  }

  dynamic getObject(int num) {
    if (_cache.containsKey(num)) return _cache[num];
    if (!_resolving.add(num)) return null;
    try {
      dynamic result;
      final entry = _xref[num];
      if (entry != null) {
        if (entry.offset != null) {
          final parsed = _parseIndirectAt(entry.offset!);
          result = parsed?.object;
        } else if (entry.objStm != null) {
          result = _readFromObjectStream(entry.objStm!, entry.index ?? 0, num);
        }
      }
      _cache[num] = result;
      return result;
    } catch (_) {
      _cache[num] = null;
      return null;
    } finally {
      _resolving.remove(num);
    }
  }

  _ParsedIndirect? _parseIndirectAt(int offset) {
    if (offset < 0 || offset >= bytes.length) return null;
    final parser = _PdfParser(bytes, offset);
    parser.skipWhitespace();
    final num = parser.parseObject();
    final gen = parser.parseObject();
    if (num is! int || gen is! int) return null;
    if (!parser.consumeKeyword('obj')) return null;
    final obj = parser.parseObject();
    if (obj is Map && parser.consumeKeyword('stream')) {
      var dataStart = parser.pos;
      if (dataStart < bytes.length && bytes[dataStart] == 0x0D) dataStart++;
      if (dataStart < bytes.length && bytes[dataStart] == 0x0A) dataStart++;
      int? length;
      final lengthValue = obj['Length'];
      if (lengthValue is int) {
        length = lengthValue;
      } else if (lengthValue is _PdfRef) {
        final resolved = getObject(lengthValue.num);
        if (resolved is int) length = resolved;
      }
      Uint8List raw;
      if (length != null && length >= 0 && dataStart + length <= bytes.length) {
        raw = Uint8List.sublistView(bytes, dataStart, dataStart + length);
      } else {
        var end = _indexOfBytes(bytes, _endstreamBytes, dataStart);
        if (end == -1) end = bytes.length;
        if (end > dataStart && bytes[end - 1] == 0x0A) end--;
        if (end > dataStart && bytes[end - 1] == 0x0D) end--;
        raw = Uint8List.sublistView(bytes, dataStart, end);
      }
      return _ParsedIndirect(num, _PdfStream(obj.cast<String, dynamic>(), raw));
    }
    return _ParsedIndirect(num, obj);
  }

  dynamic _readFromObjectStream(int streamNum, int index, int targetNum) {
    var data = _objStmDataCache[streamNum];
    var offsets = _objStmIndexCache[streamNum];
    if (data == null || offsets == null) {
      final stream = getObject(streamNum);
      if (stream is! _PdfStream) return null;
      data = _decodeStreamData(stream.dict, stream.raw, allowResolve: true);
      final count = _asInt(resolve(stream.dict['N'])) ?? 0;
      final first = _asInt(resolve(stream.dict['First'])) ?? 0;
      final parser = _PdfParser(data, 0);
      offsets = [];
      for (var i = 0; i < count; i++) {
        final pairNum = parser.parseObject();
        final pairOffset = parser.parseObject();
        if (pairNum is int && pairOffset is int) {
          offsets.add(pairNum);
          offsets.add(pairOffset);
        }
      }
      // 保存解析后的索引：数字 + 相对 first 的偏移
      offsets = [first, ...offsets];
      _objStmDataCache[streamNum] = data;
      _objStmIndexCache[streamNum] = offsets;
    }
    final first = offsets.first;
    for (var i = 1; i + 1 < offsets.length; i += 2) {
      if (offsets[i] == targetNum) {
        final offset = first + offsets[i + 1];
        if (offset < 0 || offset >= data.length) return null;
        final parser = _PdfParser(data, offset);
        return parser.parseObject();
      }
    }
    return null;
  }

  Uint8List _decodeStreamData(
    Map<String, dynamic> dict,
    Uint8List raw, {
    required bool allowResolve,
    int? hintColumns,
  }) {
    final filters = _filterNames(dict['Filter'], resolveValues: allowResolve);
    dynamic parms = dict['DecodeParms'];
    if (allowResolve) parms = resolve(parms);
    if (parms is List) {
      for (final item in parms) {
        final resolvedItem = allowResolve ? resolve(item) : item;
        if (resolvedItem is Map) {
          parms = resolvedItem;
          break;
        }
      }
    }
    var data = raw;
    for (final filter in filters) {
      if (filter == 'FlateDecode' || filter == 'Fl') {
        data = _inflate(data);
        data = _applyPredictor(parms, data, hintColumns);
      } else if (filter == 'ASCIIHexDecode' || filter == 'AHx') {
        data = _asciiHexDecode(data);
      } else {
        throw UnsupportedError('unsupported filter: $filter');
      }
    }
    return data;
  }

  List<String> _filterNames(dynamic value, {required bool resolveValues}) {
    dynamic raw = value;
    if (resolveValues) raw = resolve(raw);
    if (raw is _PdfName) return [raw.value];
    if (raw is List) {
      final out = <String>[];
      for (final item in raw) {
        final resolved = resolveValues ? resolve(item) : item;
        if (resolved is _PdfName) out.add(resolved.value);
      }
      return out;
    }
    return const [];
  }

  // ---------------------------------------------------------------- pages

  void _buildPageIndex() {
    final catalog = _asMap(resolve(_trailer['Root']));
    if (catalog == null) {
      encrypted = encrypted || _trailer['Encrypt'] != null;
      return;
    }
    final pagesRoot = catalog['Pages'];
    final order = <int>[];
    final visited = <int>{};

    void walk(dynamic node, int depth) {
      if (depth > 64) return;
      int? objNum;
      if (node is _PdfRef) {
        objNum = node.num;
        if (!visited.add(objNum)) return;
      }
      final dict = _asMap(resolve(node));
      if (dict == null) return;
      final kids = resolve(dict['Kids']);
      if (kids is List) {
        for (final kid in kids) {
          walk(kid, depth + 1);
        }
      } else {
        if (objNum != null) {
          _pageIndexByObj[objNum] = order.length;
        }
        order.add(objNum ?? -1);
      }
    }

    walk(pagesRoot, 0);
    if (order.isEmpty) {
      final pagesDict = _asMap(resolve(pagesRoot));
      final count = _asInt(pagesDict == null ? null : resolve(pagesDict['Count']));
      _pageCount = count != null && count > 0 ? count : 0;
    } else {
      _pageCount = order.length;
    }
  }

  // ---------------------------------------------------------------- outline

  List<PdfTocItem> extractOutline() {
    final catalog = _asMap(resolve(_trailer['Root']));
    if (catalog == null) return const [];
    final outlines = _asMap(resolve(catalog['Outlines']));
    if (outlines == null) return const [];
    final first = outlines['First'];
    if (first == null) return const [];

    final entries = <PdfTocItem>[];
    final visited = <int>{};

    void walk(dynamic start, int level, int depth) {
      if (depth > 12 || entries.length >= 5000) return;
      dynamic current = start;
      var guard = 0;
      while (current != null && guard++ < 10000 && entries.length < 5000) {
        if (current is _PdfRef) {
          if (!visited.add(current.num)) break;
        }
        final item = _asMap(resolve(current));
        if (item == null) break;
        final title = _decodePdfText(_asPdfString(resolve(item['Title'])));
        if (title != null) {
          final cleaned = _cleanTitle(title);
          if (cleaned.isNotEmpty) {
            entries.add(
              PdfTocItem(
                title: cleaned,
                level: level,
                pageIndex: _pageIndexForItem(item),
              ),
            );
          }
        }
        final childFirst = item['First'];
        if (childFirst != null) {
          walk(childFirst, level + 1, depth + 1);
        }
        current = item['Next'];
      }
    }

    walk(first, 0, 0);
    return entries;
  }

  int? _pageIndexForItem(Map<String, dynamic> item) {
    if (item.containsKey('Dest')) {
      return _pageIndexFromDest(item['Dest']);
    }
    final action = _asMap(resolve(item['A']));
    if (action != null) {
      final name = _nameOf(action['S']);
      if (name == 'GoTo' && action.containsKey('D')) {
        return _pageIndexFromDest(action['D']);
      }
    }
    return null;
  }

  int? _pageIndexFromDest(dynamic dest) {
    dynamic current = dest;
    for (var hop = 0; hop < 6; hop++) {
      final resolved = resolve(current);
      if (resolved is List) {
        if (resolved.isEmpty) return null;
        final first = resolved.first;
        if (first is _PdfRef) {
          return _pageIndexByObj[first.num];
        }
        if (first is int) {
          return first >= 0 && first < _pageCount ? first : null;
        }
        return null;
      }
      if (resolved is Map) {
        if (resolved.containsKey('D')) {
          current = resolved['D'];
          continue;
        }
        return null;
      }
      if (resolved is _PdfName) {
        _ensureNamedDests();
        final target = _namedDests?[resolved.value];
        if (target == null) return null;
        current = target;
        continue;
      }
      if (resolved is _PdfString) {
        _ensureNamedDests();
        final target = _namedDests?[_stringKey(resolved)];
        if (target == null) return null;
        current = target;
        continue;
      }
      return null;
    }
    return null;
  }

  void _ensureNamedDests() {
    if (_namedDests != null) return;
    final map = <String, dynamic>{};
    _namedDests = map;
    final catalog = _asMap(resolve(_trailer['Root']));
    if (catalog == null) return;
    final dests = _asMap(resolve(catalog['Dests']));
    if (dests != null) {
      for (final entry in dests.entries) {
        map[entry.key] = entry.value;
      }
    }
    final names = _asMap(resolve(catalog['Names']));
    if (names != null) {
      _collectNameTree(names['Dests'], map, 0);
    }
  }

  void _collectNameTree(dynamic node, Map<String, dynamic> out, int depth) {
    if (depth > 32) return;
    final dict = _asMap(resolve(node));
    if (dict == null) return;
    final names = resolve(dict['Names']);
    if (names is List) {
      for (var i = 0; i + 1 < names.length; i += 2) {
        final key = _nameKey(resolve(names[i]));
        if (key != null) out.putIfAbsent(key, () => names[i + 1]);
      }
    }
    final kids = resolve(dict['Kids']);
    if (kids is List) {
      for (final kid in kids) {
        _collectNameTree(kid, out, depth + 1);
      }
    }
  }

  String? _nameKey(dynamic value) {
    if (value is _PdfName) return value.value;
    if (value is _PdfString) return _stringKey(value);
    return null;
  }
}

const List<int> _endstreamBytes = [
  0x65, 0x6E, 0x64, 0x73, 0x74, 0x72, 0x65, 0x61, 0x6D, // endstream
];

int _indexOfBytes(Uint8List data, List<int> pattern, int start) {
  if (pattern.isEmpty) return -1;
  final limit = data.length - pattern.length;
  for (var i = start; i <= limit; i++) {
    var matched = true;
    for (var j = 0; j < pattern.length; j++) {
      if (data[i + j] != pattern[j]) {
        matched = false;
        break;
      }
    }
    if (matched) return i;
  }
  return -1;
}

Uint8List _inflate(Uint8List data) {
  try {
    return Uint8List.fromList(ZLibDecoder().convert(data));
  } catch (_) {}
  try {
    return Uint8List.fromList(ZLibDecoder(raw: true).convert(data));
  } catch (_) {}
  throw const FormatException('FlateDecode failed');
}

Uint8List _applyPredictor(dynamic parms, Uint8List data, int? hintColumns) {
  if (parms is! Map) return data;
  final predictor = _asInt(parms['Predictor']) ?? 1;
  if (predictor <= 1) return data;
  final colors = _asInt(parms['Colors']) ?? 1;
  final bpc = _asInt(parms['BitsPerComponent']) ?? 8;
  final columns = _asInt(parms['Columns']) ?? hintColumns ?? 1;
  final bytesPerPixel = (colors * bpc + 7) ~/ 8;
  final rowLength = (columns * colors * bpc + 7) ~/ 8;
  if (rowLength <= 0 || bytesPerPixel <= 0) return data;

  if (predictor == 2) {
    if (bpc != 8) return data;
    final out = Uint8List.fromList(data);
    for (var rowStart = 0; rowStart + rowLength <= out.length; rowStart += rowLength) {
      for (var i = bytesPerPixel; i < rowLength; i++) {
        final index = rowStart + i;
        out[index] = (out[index] + out[index - bytesPerPixel]) & 0xFF;
      }
    }
    return out;
  }

  if (predictor >= 10) {
    final stride = rowLength + 1;
    final rows = data.length ~/ stride;
    if (rows == 0) return data;
    final out = Uint8List(rows * rowLength);
    var prev = Uint8List(rowLength);
    for (var r = 0; r < rows; r++) {
      final base = r * stride;
      final filter = data[base];
      final row = Uint8List(rowLength);
      for (var i = 0; i < rowLength; i++) {
        final x = data[base + 1 + i];
        final left = i >= bytesPerPixel ? row[i - bytesPerPixel] : 0;
        final up = prev[i];
        final upLeft = i >= bytesPerPixel ? prev[i - bytesPerPixel] : 0;
        switch (filter) {
          case 0:
            row[i] = x;
          case 1:
            row[i] = (x + left) & 0xFF;
          case 2:
            row[i] = (x + up) & 0xFF;
          case 3:
            row[i] = (x + ((left + up) >> 1)) & 0xFF;
          case 4:
            row[i] = (x + _paeth(left, up, upLeft)) & 0xFF;
          default:
            row[i] = x;
        }
      }
      out.setRange(r * rowLength, (r + 1) * rowLength, row);
      prev = row;
    }
    return out;
  }
  return data;
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs();
  final pb = (p - b).abs();
  final pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

Uint8List _asciiHexDecode(Uint8List data) {
  final digits = <int>[];
  for (final c in data) {
    if (c == 0x3E) break;
    final value = _hexValue(c);
    if (value >= 0) digits.add(value);
  }
  final out = Uint8List((digits.length + 1) ~/ 2);
  for (var i = 0; i < out.length; i++) {
    final hi = digits[i * 2];
    final lo = i * 2 + 1 < digits.length ? digits[i * 2 + 1] : 0;
    out[i] = hi * 16 + lo;
  }
  return out;
}

int _hexValue(int c) {
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
  if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
  return -1;
}

int _readBigEndian(Uint8List data, int start, int width) {
  var value = 0;
  for (var i = 0; i < width; i++) {
    value = (value << 8) | data[start + i];
  }
  return value;
}

int? _asInt(dynamic value) {
  if (value is int) return value;
  if (value is double) return value.toInt();
  return null;
}

Map<String, dynamic>? _asMap(dynamic value) {
  if (value is Map) return value.cast<String, dynamic>();
  return null;
}

_PdfString? _asPdfString(dynamic value) {
  if (value is _PdfString) return value;
  return null;
}

String? _nameOf(dynamic value) {
  if (value is _PdfName) return value.value;
  return null;
}

String _cleanTitle(String value) {
  return value.replaceAll(RegExp(r'\s+'), ' ').trim();
}

String _stringKey(_PdfString value) {
  final bytes = value.bytes;
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    final buffer = StringBuffer();
    for (var i = 2; i + 1 < bytes.length; i += 2) {
      buffer.writeCharCode((bytes[i] << 8) | bytes[i + 1]);
    }
    return buffer.toString();
  }
  return String.fromCharCodes(bytes);
}

String? _decodePdfText(_PdfString? value) {
  if (value == null) return null;
  final bytes = value.bytes;
  if (bytes.isEmpty) return '';
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    return _decodeUtf16(bytes.sublist(2), littleEndian: false);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return _decodeUtf16(bytes.sublist(2), littleEndian: true);
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return utf8.decode(bytes.sublist(3), allowMalformed: true);
  }
  try {
    return utf8.decode(bytes);
  } catch (_) {}
  try {
    return gbk.decode(bytes);
  } catch (_) {}
  return _decodePdfDocEncoding(bytes);
}

String _decodeUtf16(Uint8List bytes, {required bool littleEndian}) {
  final units = <int>[];
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    units.add(
      littleEndian
          ? bytes[i] | (bytes[i + 1] << 8)
          : (bytes[i] << 8) | bytes[i + 1],
    );
  }
  return String.fromCharCodes(units);
}

const Map<int, String> _pdfDocSpecial = {
  0x80: '•',
  0x81: '†',
  0x82: '‡',
  0x83: '…',
  0x84: '—',
  0x85: '–',
  0x86: 'ƒ',
  0x87: '⁄',
  0x88: '‹',
  0x89: '›',
  0x8A: '−',
  0x8B: '‰',
  0x8C: '„',
  0x8D: '“',
  0x8E: '”',
  0x8F: '‘',
  0x90: '’',
  0x91: '‚',
  0x92: '™',
  0x93: 'ﬁ',
  0x94: 'ﬂ',
  0x95: 'Ł',
  0x96: 'Œ',
  0x97: 'Š',
  0x98: 'Ÿ',
  0x99: 'Ž',
  0x9A: 'ı',
  0x9B: 'ł',
  0x9C: 'œ',
  0x9D: 'š',
  0x9E: 'ž',
};

String _decodePdfDocEncoding(Uint8List bytes) {
  final buffer = StringBuffer();
  for (final byte in bytes) {
    final special = _pdfDocSpecial[byte];
    if (special != null) {
      buffer.write(special);
    } else {
      buffer.writeCharCode(byte);
    }
  }
  return buffer.toString();
}

// ---------------------------------------------------------------- parser

class _PdfParser {
  _PdfParser(this.bytes, this.pos);

  final Uint8List bytes;
  int pos;

  static bool _isWhitespace(int c) =>
      c == 0x00 ||
      c == 0x09 ||
      c == 0x0A ||
      c == 0x0C ||
      c == 0x0D ||
      c == 0x20;

  static bool _isDelimiter(int c) =>
      c == 0x28 ||
      c == 0x29 ||
      c == 0x3C ||
      c == 0x3E ||
      c == 0x5B ||
      c == 0x5D ||
      c == 0x7B ||
      c == 0x7D ||
      c == 0x2F ||
      c == 0x25;

  static bool _isBoundary(int c) =>
      _isWhitespace(c) || _isDelimiter(c);

  void skipWhitespace() {
    while (pos < bytes.length) {
      final c = bytes[pos];
      if (_isWhitespace(c)) {
        pos++;
      } else if (c == 0x25) {
        while (pos < bytes.length && bytes[pos] != 0x0A && bytes[pos] != 0x0D) {
          pos++;
        }
      } else {
        break;
      }
    }
  }

  bool consumeKeyword(String keyword) {
    skipWhitespace();
    final end = pos + keyword.length;
    if (end > bytes.length) return false;
    for (var i = 0; i < keyword.length; i++) {
      if (bytes[pos + i] != keyword.codeUnitAt(i)) return false;
    }
    if (end < bytes.length && !_isBoundary(bytes[end])) {
      return false;
    }
    pos = end;
    return true;
  }

  String readToken() {
    skipWhitespace();
    final start = pos;
    while (pos < bytes.length) {
      final c = bytes[pos];
      if (_isWhitespace(c) || _isDelimiter(c)) break;
      pos++;
    }
    if (pos == start) return '';
    return String.fromCharCodes(bytes.sublist(start, pos));
  }

  dynamic parseObject([int depth = 0]) {
    if (depth > 64) return null;
    skipWhitespace();
    if (pos >= bytes.length) return null;
    final c = bytes[pos];
    if (c == 0x3C) {
      if (pos + 1 < bytes.length && bytes[pos + 1] == 0x3C) {
        return _parseDictionary(depth);
      }
      return _parseHexString();
    }
    if (c == 0x5B) return _parseArray(depth);
    if (c == 0x28) return _parseLiteralString();
    if (c == 0x2F) return _parseName();
    if (c == 0x3E || c == 0x5D || c == 0x29 || c == 0x7B || c == 0x7D) {
      pos++;
      return null;
    }
    final token = readToken();
    if (token.isEmpty) {
      pos++;
      return null;
    }
    if (token == 'true') return true;
    if (token == 'false') return false;
    if (token == 'null') return null;
    final intValue = int.tryParse(token);
    if (intValue != null) {
      final save = pos;
      skipWhitespace();
      final second = readToken();
      if (second.isNotEmpty && int.tryParse(second) != null) {
        skipWhitespace();
        final third = readToken();
        if (third == 'R') {
          return _PdfRef(intValue, int.parse(second));
        }
      }
      pos = save;
      return intValue;
    }
    final doubleValue = double.tryParse(token);
    if (doubleValue != null) return doubleValue;
    return null;
  }

  Map<String, dynamic> _parseDictionary(int depth) {
    pos += 2;
    final map = <String, dynamic>{};
    while (pos < bytes.length) {
      skipWhitespace();
      if (pos + 1 < bytes.length && bytes[pos] == 0x3E && bytes[pos + 1] == 0x3E) {
        pos += 2;
        break;
      }
      if (pos >= bytes.length) break;
      if (bytes[pos] != 0x2F) {
        final before = pos;
        final skipped = readToken();
        if (skipped.isEmpty && pos == before) pos++;
        continue;
      }
      final key = _parseName();
      if (key is! _PdfName) continue;
      final beforeValue = pos;
      final value = parseObject(depth + 1);
      map[key.value] = value;
      if (pos == beforeValue) pos++;
    }
    return map;
  }

  List<dynamic> _parseArray(int depth) {
    pos++;
    final list = <dynamic>[];
    while (pos < bytes.length) {
      skipWhitespace();
      if (pos >= bytes.length) break;
      if (bytes[pos] == 0x5D) {
        pos++;
        break;
      }
      final before = pos;
      list.add(parseObject(depth + 1));
      if (pos == before) pos++;
    }
    return list;
  }

  dynamic _parseName() {
    pos++;
    final out = <int>[];
    while (pos < bytes.length) {
      final c = bytes[pos];
      if (_isWhitespace(c) || _isDelimiter(c)) break;
      if (c == 0x23 && pos + 2 < bytes.length) {
        final hi = _hexValue(bytes[pos + 1]);
        final lo = _hexValue(bytes[pos + 2]);
        if (hi >= 0 && lo >= 0) {
          out.add(hi * 16 + lo);
          pos += 3;
          continue;
        }
      }
      out.add(c);
      pos++;
    }
    return _PdfName(String.fromCharCodes(out));
  }

  _PdfString _parseHexString() {
    pos++;
    final digits = <int>[];
    while (pos < bytes.length) {
      final c = bytes[pos++];
      if (c == 0x3E) break;
      final value = _hexValue(c);
      if (value >= 0) digits.add(value);
    }
    final out = Uint8List((digits.length + 1) ~/ 2);
    for (var i = 0; i < out.length; i++) {
      final hi = digits[i * 2];
      final lo = i * 2 + 1 < digits.length ? digits[i * 2 + 1] : 0;
      out[i] = hi * 16 + lo;
    }
    return _PdfString(out);
  }

  _PdfString _parseLiteralString() {
    pos++;
    final out = <int>[];
    var depth = 1;
    while (pos < bytes.length) {
      final c = bytes[pos++];
      if (c == 0x5C) {
        if (pos >= bytes.length) break;
        final escaped = bytes[pos++];
        switch (escaped) {
          case 0x6E:
            out.add(0x0A);
          case 0x72:
            out.add(0x0D);
          case 0x74:
            out.add(0x09);
          case 0x62:
            out.add(0x08);
          case 0x66:
            out.add(0x0C);
          case 0x28:
            out.add(0x28);
          case 0x29:
            out.add(0x29);
          case 0x5C:
            out.add(0x5C);
          case 0x0D:
            if (pos < bytes.length && bytes[pos] == 0x0A) pos++;
          case 0x0A:
            break;
          default:
            if (escaped >= 0x30 && escaped <= 0x37) {
              var value = escaped - 0x30;
              for (var k = 0; k < 2; k++) {
                if (pos < bytes.length &&
                    bytes[pos] >= 0x30 &&
                    bytes[pos] <= 0x37) {
                  value = value * 8 + (bytes[pos++] - 0x30);
                } else {
                  break;
                }
              }
              out.add(value & 0xFF);
            } else {
              out.add(escaped);
            }
        }
      } else if (c == 0x28) {
        depth++;
        out.add(c);
      } else if (c == 0x29) {
        depth--;
        if (depth == 0) break;
        out.add(c);
      } else {
        out.add(c);
      }
    }
    return _PdfString(Uint8List.fromList(out));
  }
}
