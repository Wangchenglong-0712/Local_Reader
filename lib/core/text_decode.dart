import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart';

/// 将书籍文本字节解码为字符串，并归一化换行符。
///
/// 识别顺序：UTF-8 BOM → UTF-16 BOM → 严格 UTF-8 → GBK 回退。
String decodeBookBytes(Uint8List bytes) {
  if (bytes.isEmpty) return '';
  String raw;
  if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
    raw = utf8.decode(bytes.sublist(3), allowMalformed: true);
  } else if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    raw = _decodeUtf16(bytes.sublist(2), littleEndian: true);
  } else if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    raw = _decodeUtf16(bytes.sublist(2), littleEndian: false);
  } else {
    raw = _decodeWithFallback(bytes);
  }
  return normalizeBookText(raw);
}

/// 统一换行符为 \n，并去掉可能残留的 BOM
String normalizeBookText(String raw) {
  var text = raw;
  if (text.startsWith('\uFEFF')) {
    text = text.substring(1);
  }
  return text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
}

String _decodeWithFallback(Uint8List bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    try {
      return gbk.decode(bytes);
    } catch (_) {
      return gbk.decode(bytes, allowMalformed: true);
    }
  }
}

String _decodeUtf16(Uint8List bytes, {required bool littleEndian}) {
  final units = <int>[];
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    units.add(
      littleEndian ? bytes[i] | (bytes[i + 1] << 8) : (bytes[i] << 8) | bytes[i + 1],
    );
  }
  return String.fromCharCodes(units);
}
