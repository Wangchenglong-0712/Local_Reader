import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart';
import 'package:ebook_reader/core/text_decode.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('解码 UTF-8 文本并归一化换行', () {
    final bytes = Uint8List.fromList(utf8.encode('第一章 开始\r\n你好，世界\r结尾'));
    expect(decodeBookBytes(bytes), '第一章 开始\n你好，世界\n结尾');
  });

  test('去掉 UTF-8 BOM', () {
    final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('内容')]);
    expect(decodeBookBytes(bytes), '内容');
  });

  test('解码 UTF-16LE BOM 文本', () {
    const text = '中文测试';
    final bytes = <int>[0xFF, 0xFE];
    for (final unit in text.codeUnits) {
      bytes.add(unit & 0xFF);
      bytes.add((unit >> 8) & 0xFF);
    }
    expect(decodeBookBytes(Uint8List.fromList(bytes)), text);
  });

  test('解码 UTF-16BE BOM 文本', () {
    const text = '中文测试';
    final bytes = <int>[0xFE, 0xFF];
    for (final unit in text.codeUnits) {
      bytes.add((unit >> 8) & 0xFF);
      bytes.add(unit & 0xFF);
    }
    expect(decodeBookBytes(Uint8List.fromList(bytes)), text);
  });

  test('非法 UTF-8 时回退 GBK', () {
    final bytes = Uint8List.fromList(gbk.encode('中文编码测试'));
    expect(decodeBookBytes(bytes), '中文编码测试');
  });

  test('空数据返回空字符串', () {
    expect(decodeBookBytes(Uint8List(0)), '');
  });
}
