import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/reading_theme.dart';
import '../../../core/text_decode.dart';
import '../../../data/models/reader_settings.dart';
import 'txt_paginator.dart';

class TxtReaderView extends StatefulWidget {
  const TxtReaderView({
    super.key,
    required this.filePath,
    required this.settings,
    this.initialLocator,
    required this.onLocatorChanged,
    required this.onCenterTap,
  });

  final String filePath;
  final ReaderSettings settings;
  final String? initialLocator;
  final void Function(String locator, double? percent) onLocatorChanged;
  final VoidCallback onCenterTap;

  @override
  TxtReaderViewState createState() => TxtReaderViewState();
}

class TxtReaderViewState extends State<TxtReaderView> {
  static const double _horizontalPadding = 24;
  static const double _verticalPadding = 24;

  String? _text;
  String? _error;
  bool _loading = true;

  int _currentOffset = 0;
  int _pageIndex = 0;

  TxtPaginator? _paginator;
  String? _layoutSignature;

  @override
  void initState() {
    super.initState();
    _currentOffset = int.tryParse(widget.initialLocator ?? '') ?? 0;
    _load();
  }

  Future<void> _load() async {
    try {
      final bytes = await File(widget.filePath).readAsBytes();
      final decoded = bytes.length < 512 * 1024
          ? decodeBookBytes(bytes)
          : await compute(decodeBookBytes, bytes);
      if (!mounted) return;
      setState(() {
        _text = decoded;
        _loading = false;
        _currentOffset = _currentOffset.clamp(0, decoded.length);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '无法读取文件：$e';
        _loading = false;
      });
    }
  }

  /// 返回当前页的文本预览，供书签列表展示
  String currentPreview() {
    final text = _text;
    final paginator = _paginator;
    if (text == null || paginator == null) return '';
    final page = paginator.pageAt(_pageIndex);
    if (page == null) return '';
    final raw = paginator.pageDisplayText(page).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (raw.isEmpty) return '';
    return raw.length > 28 ? '${raw.substring(0, 28)}…' : raw;
  }

  void jumpTo(String locator) {
    final text = _text;
    final paginator = _paginator;
    final offset = int.tryParse(locator);
    if (text == null || paginator == null || offset == null) return;
    final clamped = offset.clamp(0, text.length);
    _goToPage(paginator.pageIndexOfOffset(clamped));
  }

  TxtPaginator _ensurePaginator(
    String text,
    Size pageSize,
    ReadingPalette palette,
    TextScaler scaler,
  ) {
    final style = TextStyle(
      fontSize: widget.settings.fontSize,
      height: widget.settings.lineHeight,
      color: palette.foreground,
    );
    final signature = [
      widget.filePath,
      pageSize.width.toStringAsFixed(2),
      pageSize.height.toStringAsFixed(2),
      widget.settings.fontSize,
      widget.settings.lineHeight,
      scaler.scale(10),
    ].join('|');
    if (_paginator == null || _layoutSignature != signature) {
      final paginator = TxtPaginator(
        text: text,
        textStyle: style,
        maxWidth: pageSize.width,
        maxHeight: pageSize.height,
        textScaler: scaler,
      );
      _paginator = paginator;
      _layoutSignature = signature;
      _pageIndex = paginator.pageIndexOfOffset(_currentOffset);
    }
    return _paginator!;
  }

  void _goToPage(int index) {
    final paginator = _paginator;
    final text = _text;
    if (paginator == null || text == null) return;
    final page = paginator.pageAt(index);
    if (page == null) return;
    if (page.start == _currentOffset && index == _pageIndex) return;
    setState(() {
      _pageIndex = index;
      _currentOffset = page.start;
    });
    final percent = text.isEmpty ? 0.0 : page.start / text.length;
    widget.onLocatorChanged('${page.start}', percent.clamp(0.0, 1.0));
  }

  void _nextPage() => _goToPage(_pageIndex + 1);

  void _prevPage() => _goToPage(_pageIndex - 1);

  void _handleTap(Size size, Offset position) {
    if (position.dx < size.width * 0.3) {
      _prevPage();
    } else if (position.dx > size.width * 0.7) {
      _nextPage();
    } else {
      widget.onCenterTap();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.settings.themeId.palette;
    if (_loading) {
      return Container(
        color: palette.background,
        alignment: Alignment.center,
        child: CircularProgressIndicator(color: palette.secondary),
      );
    }
    final error = _error;
    if (error != null) {
      return Container(
        color: palette.background,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Text(
          error,
          style: TextStyle(color: palette.foreground, fontSize: 15),
          textAlign: TextAlign.center,
        ),
      );
    }
    final text = _text ?? '';
    final scaler = MediaQuery.textScalerOf(context);

    return Container(
      color: palette.background,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pageSize = Size(
              (constraints.maxWidth - _horizontalPadding * 2).clamp(1.0, double.infinity),
              (constraints.maxHeight - _verticalPadding * 2).clamp(1.0, double.infinity),
            );
            final paginator = _ensurePaginator(text, pageSize, palette, scaler);
            var page = paginator.pageAt(_pageIndex);
            if (page == null) {
              _pageIndex = 0;
              page = paginator.pageAt(0);
            }
            final pageText = page == null ? '' : paginator.pageDisplayText(page);
            final style = TextStyle(
              fontSize: widget.settings.fontSize,
              height: widget.settings.lineHeight,
              color: palette.foreground,
            );

            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) => _handleTap(constraints.biggest, details.localPosition),
              onHorizontalDragEnd: (details) {
                final velocity = details.primaryVelocity ?? 0;
                if (velocity < -250) {
                  _nextPage();
                } else if (velocity > 250) {
                  _prevPage();
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _horizontalPadding,
                  vertical: _verticalPadding,
                ),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: pageSize.width,
                    height: pageSize.height,
                    child: RichText(
                      text: TextSpan(text: pageText, style: style),
                      textScaler: scaler,
                      softWrap: true,
                      overflow: TextOverflow.clip,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
