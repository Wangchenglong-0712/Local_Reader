import 'dart:ui' show Size;

import 'package:ebook_reader/features/reader/pdf/pdf_render_utils.dart';
import 'package:ebook_reader/features/reader/reader_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('isWideSpread', () {
    test('横屏平板启用双页', () {
      expect(isWideSpread(const Size(960, 600)), isTrue);
      expect(isWideSpread(const Size(1280, 800)), isTrue);
    });

    test('竖屏或窄屏保持单页', () {
      expect(isWideSpread(const Size(600, 960)), isFalse);
      expect(isWideSpread(const Size(400, 800)), isFalse);
      expect(isWideSpread(const Size(800, 360)), isFalse);
    });
  });

  group('computePdfRenderBox', () {
    test('未超过上限时保持原尺寸', () {
      expect(computePdfRenderBox(const Size(800, 600)), const Size(800, 600));
    });

    test('超过上限时长边缩放到上限并保持比例', () {
      final box = computePdfRenderBox(const Size(4800, 2400));
      expect(box.width, 2400);
      expect(box.height, 1200);
    });

    test('非法尺寸返回零尺寸', () {
      expect(computePdfRenderBox(Size.zero), Size.zero);
      expect(computePdfRenderBox(const Size(-10, 20)), Size.zero);
    });
  });
}
