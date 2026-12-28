import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/reading_theme.dart';
import '../../../core/text_decode.dart';
import '../../../data/models/reader_settings.dart';
import '../reader_layout.dart';
import '../widgets/page_curl_view.dart';
import 'txt_paginator.dart';

class TxtReaderView extends StatefulWidget {
  const TxtReaderView({
    super.key,
    required this.filePath,
    required this.settings,
    this.initialLocator,
    required this.onLocatorChanged,
    required this.onCenterTap,
    this.onZoomPreview,
    this.onZoomEnd,
  });

  final String filePath;
  final ReaderSettings settings;
  final String? initialLocator;
  final void Function(String locator, double? percent) onLocatorChanged;
  final VoidCallback onCenterTap;
  final ValueChanged<double>? onZoomPreview;
  final VoidCallback? onZoomEnd;

  @override
  TxtReaderViewState createState() => TxtReaderViewState();
}

class TxtReaderViewState extends State<TxtReaderView> {
  static const double _horizontalPadding = 24;
  static const double _verticalPadding = 24;
  static const double _spreadGap = 32;

  String? _text;
  String? _error;
  bool _loading = true;

  int _currentOffset = 0;
  int _pageIndex = 0;

  TxtPaginator? _paginator;
  String? _layoutSignature;

  /// 缩放后的实际字号：缩放比例变化会触发按新字号重新分页
  double get _effectiveFontSize {
    final scaled = widget.settings.fontSize * widget.settings.zoom;
    return scaled.clamp(8.0, 120.0).toDouble();
  }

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
    final effectiveFontSize = _effectiveFontSize;
    final style = TextStyle(
      fontSize: effectiveFontSize,
      height: widget.settings.lineHeight,
      color: palette.foreground,
    );
    final signature = [
      widget.filePath,
      pageSize.width.toStringAsFixed(2),
      pageSize.height.toStringAsFixed(2),
      effectiveFontSize.toStringAsFixed(3),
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

  Widget _buildColumn(
    TxtPaginator paginator,
    int index,
    Size pageSize,
    TextStyle style,
    TextScaler scaler,
  ) {
    final page = paginator.pageAt(index);
    if (page == null) {
      return SizedBox(width: pageSize.width, height: pageSize.height);
    }
    return SizedBox(
      width: pageSize.width,
      height: pageSize.height,
      child: RichText(
        text: TextSpan(text: paginator.pageDisplayText(page), style: style),
        textScaler: scaler,
        softWrap: true,
        overflow: TextOverflow.clip,
      ),
    );
  }

  Widget _buildSheet({
    required TxtPaginator paginator,
    required int index,
    required bool spread,
    required Size pageSize,
    required TextStyle style,
    required TextScaler scaler,
  }) {
    if (!spread) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: _horizontalPadding,
          vertical: _verticalPadding,
        ),
        child: Align(
          alignment: Alignment.topLeft,
          child: _buildColumn(paginator, index, pageSize, style, scaler),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: _horizontalPadding,
        vertical: _verticalPadding,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildColumn(paginator, index, pageSize, style, scaler),
          const SizedBox(width: _spreadGap),
          _buildColumn(paginator, index + 1, pageSize, style, scaler),
        ],
      ),
    );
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
            final viewport = constraints.biggest;
            final spread = isWideSpread(viewport);
            final contentWidth =
                (viewport.width - _horizontalPadding * 2).clamp(1.0, double.infinity);
            final pageSize = Size(
              spread
                  ? ((contentWidth - _spreadGap) / 2).clamp(1.0, double.infinity)
                  : contentWidth,
              (viewport.height - _verticalPadding * 2).clamp(1.0, double.infinity),
            );
            final paginator = _ensurePaginator(text, pageSize, palette, scaler);
            if (paginator.pageAt(_pageIndex) == null) {
              _pageIndex = 0;
            }
            final step = spread ? 2 : 1;
            final style = TextStyle(
              fontSize: _effectiveFontSize,
              height: widget.settings.lineHeight,
              color: palette.foreground,
            );
            final hasNext = paginator.pageAt(_pageIndex + step) != null;
            final hasPrev = _pageIndex - step >= 0;

            return PageCurlView(
              page: _buildSheet(
                paginator: paginator,
                index: _pageIndex,
                spread: spread,
                pageSize: pageSize,
                style: style,
                scaler: scaler,
              ),
              nextPage: hasNext
                  ? _buildSheet(
                      paginator: paginator,
                      index: _pageIndex + step,
                      spread: spread,
                      pageSize: pageSize,
                      style: style,
                      scaler: scaler,
                    )
                  : null,
              previousPage: hasPrev
                  ? _buildSheet(
                      paginator: paginator,
                      index: _pageIndex - step,
                      spread: spread,
                      pageSize: pageSize,
                      style: style,
                      scaler: scaler,
                    )
                  : null,
              onTurnNext: () => _goToPage(_pageIndex + step),
              onTurnPrevious: () => _goToPage(_pageIndex - step),
              onCenterTap: widget.onCenterTap,
              background: palette.background,
              zoom: widget.settings.zoom,
              minZoom: ReaderSettings.minZoom,
              maxZoom: ReaderSettings.maxZoom,
              onZoomPreview: widget.onZoomPreview,
              onZoomEnd: widget.onZoomEnd,
            );
          },
        ),
      ),
    );
  }
}
