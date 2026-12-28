import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:pdfx/pdfx.dart';

import '../../../core/reading_theme.dart';
import '../../../data/models/reader_settings.dart';
import '../reader_layout.dart';
import '../widgets/page_curl_view.dart';
import 'pdf_page_cache.dart';
import 'pdf_render_utils.dart';

class PdfReaderView extends StatefulWidget {
  const PdfReaderView({
    super.key,
    required this.filePath,
    required this.settings,
    this.initialLocator,
    required this.onLocatorChanged,
    this.onPageCount,
    required this.onCenterTap,
  });

  final String filePath;
  final ReaderSettings settings;
  final String? initialLocator;
  final void Function(String locator, double? percent) onLocatorChanged;
  final ValueChanged<int>? onPageCount;
  final VoidCallback onCenterTap;

  @override
  PdfReaderViewState createState() => PdfReaderViewState();
}

class PdfReaderViewState extends State<PdfReaderView> {
  static const double _horizontalPadding = 16;
  static const double _verticalPadding = 12;
  static const double _spreadGap = 16;

  PdfDocument? _document;
  PdfPageCache? _cache;
  bool _loading = true;
  String? _error;
  int _total = 0;

  /// 当前屏左上角页面的 0 基页码。
  int _index = 0;
  int _initialIndex = 0;

  @override
  void initState() {
    super.initState();
    final parsed = int.tryParse(widget.initialLocator ?? '') ?? 0;
    _initialIndex = parsed < 0 ? 0 : parsed;
    _open();
  }

  Future<void> _open() async {
    try {
      final document = await PdfDocument.openFile(widget.filePath);
      if (!mounted) {
        await document.close();
        return;
      }
      final total = document.pagesCount;
      final cache = PdfPageCache(document)..addListener(_onCacheChanged);
      setState(() {
        _document = document;
        _cache = cache;
        _total = total;
        _index = _initialIndex >= total ? (total > 0 ? total - 1 : 0) : _initialIndex;
        _loading = false;
      });
      widget.onPageCount?.call(total);
      _emitCurrent();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = '无法打开 PDF：文件损坏或格式不受支持';
        _loading = false;
      });
    }
  }

  void _onCacheChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    final cache = _cache;
    if (cache != null) {
      cache.removeListener(_onCacheChanged);
      cache.dispose();
    }
    final document = _document;
    if (document != null) {
      document.close().catchError((_) {});
    }
    super.dispose();
  }

  void _emitCurrent() {
    final total = _total;
    if (total <= 0) return;
    final pageNumber = _index + 1;
    final percent = (pageNumber / total).clamp(0.0, 1.0);
    widget.onLocatorChanged('$_index', percent);
  }

  void jumpTo(String locator) {
    final parsed = int.tryParse(locator);
    if (parsed == null || _document == null || _total <= 0) return;
    final target = parsed.clamp(0, _total - 1);
    if (target == _index) return;
    setState(() => _index = target);
    _emitCurrent();
  }

  void _turnBy(int step) {
    final target = _index + step;
    if (target < 0 || target >= _total) return;
    setState(() => _index = target);
    _emitCurrent();
  }

  void _requestPage(PdfPageCache cache, int index, Size box) {
    if (index < 0 || index >= _total) return;
    cache.request(index, box);
  }

  @override
  Widget build(BuildContext context) {
    final palette = widget.settings.themeId.palette;
    final error = _error;
    if (error != null) {
      return Container(
        color: palette.background,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Text(
          error,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, color: palette.foreground),
        ),
      );
    }
    final cache = _cache;
    if (_loading || cache == null) {
      return Container(
        color: palette.background,
        alignment: Alignment.center,
        child: CircularProgressIndicator(color: palette.secondary),
      );
    }
    return Container(
      color: palette.background,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final viewport = constraints.biggest;
            final spread = isWideSpread(viewport);
            final step = spread ? 2 : 1;
            final contentWidth =
                (viewport.width - _horizontalPadding * 2).clamp(1.0, double.infinity);
            final contentHeight =
                (viewport.height - _verticalPadding * 2).clamp(1.0, double.infinity);
            final columnWidth = spread
                ? ((contentWidth - _spreadGap) / 2).clamp(1.0, double.infinity)
                : contentWidth;
            final slot = Size(columnWidth, contentHeight);
            final ratio = (MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0)
                .clamp(1.0, 2.0)
                .toDouble();
            final box = computePdfRenderBox(
              Size(slot.width * ratio, slot.height * ratio),
            );

            // 预渲染当前屏以及前后屏涉及到的页面
            for (var offset = -1; offset <= 1; offset++) {
              final base = _index + offset * step;
              for (var i = 0; i < step; i++) {
                _requestPage(cache, base + i, box);
              }
            }

            Widget pageSlot(int pageIndex) {
              return SizedBox(
                width: slot.width,
                height: slot.height,
                child: pageIndex < 0 || pageIndex >= _total
                    ? null
                    : _PdfPageSlot(cache: cache, index: pageIndex, palette: palette),
              );
            }

            Widget buildSheet(int base) {
              if (!spread) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: _horizontalPadding,
                    vertical: _verticalPadding,
                  ),
                  child: pageSlot(base),
                );
              }
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: _horizontalPadding,
                  vertical: _verticalPadding,
                ),
                child: Row(
                  children: [
                    pageSlot(base),
                    const SizedBox(width: _spreadGap),
                    pageSlot(base + 1),
                  ],
                ),
              );
            }

            final hasNext = _index + step < _total;
            final hasPrev = _index - step >= 0;
            return PageCurlView(
              page: buildSheet(_index),
              nextPage: hasNext ? buildSheet(_index + step) : null,
              previousPage: hasPrev ? buildSheet(_index - step) : null,
              onTurnNext: () => _turnBy(step),
              onTurnPrevious: () => _turnBy(-step),
              onCenterTap: widget.onCenterTap,
              background: palette.background,
            );
          },
        ),
      ),
    );
  }
}

class _PdfPageSlot extends StatelessWidget {
  const _PdfPageSlot({
    required this.cache,
    required this.index,
    required this.palette,
  });

  final PdfPageCache cache;
  final int index;
  final ReadingPalette palette;

  @override
  Widget build(BuildContext context) {
    final Uint8List? bytes = cache.bytesOf(index);
    if (bytes != null) {
      return Center(
        child: Image.memory(
          bytes,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
        ),
      );
    }
    if (cache.hasError(index)) {
      return Center(
        child: Text(
          '第 ${index + 1} 页渲染失败',
          style: TextStyle(fontSize: 13, color: palette.secondary),
        ),
      );
    }
    return Center(
      child: SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(strokeWidth: 2.4, color: palette.secondary),
      ),
    );
  }
}
