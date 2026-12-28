import 'package:material_ui/material_ui.dart';
import 'package:pdfx/pdfx.dart';

import '../../../core/reading_theme.dart';
import '../../../data/models/reader_settings.dart';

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
  late final Future<PdfDocument> _documentFuture;
  late final PdfController _controller;
  bool _loaded = false;
  int? _pageCount;
  String? _error;
  Offset? _tapDownPosition;
  DateTime? _tapDownTime;

  int get _initialPageNumber {
    final parsed = int.tryParse(widget.initialLocator ?? '');
    if (parsed == null || parsed < 0) return 1;
    return parsed + 1;
  }

  @override
  void initState() {
    super.initState();
    _documentFuture = PdfDocument.openFile(widget.filePath);
    _controller = PdfController(
      document: _documentFuture,
      initialPage: _initialPageNumber,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _documentFuture.then((document) => document.close()).catchError((_) {});
    super.dispose();
  }

  void _emitCurrent(int page) {
    final total = _pageCount;
    if (total == null || total <= 0) return;
    final percent = (page / total).clamp(0.0, 1.0);
    widget.onLocatorChanged('${page - 1}', percent);
  }

  void jumpTo(String locator) {
    final parsed = int.tryParse(locator);
    final total = _pageCount;
    if (parsed == null || !_loaded || total == null || total <= 0) return;
    final target = (parsed + 1).clamp(1, total);
    _controller.animateToPage(
      target,
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    _tapDownPosition = event.localPosition;
    _tapDownTime = DateTime.now();
  }

  void _onPointerUp(PointerUpEvent event) {
    final down = _tapDownPosition;
    final time = _tapDownTime;
    _tapDownPosition = null;
    _tapDownTime = null;
    if (down == null || time == null) return;
    final delta = event.localPosition - down;
    if (delta.distance < 12 &&
        DateTime.now().difference(time) < const Duration(milliseconds: 300)) {
      widget.onCenterTap();
    }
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
    return Container(
      color: palette.background,
      child: Listener(
        onPointerDown: _onPointerDown,
        onPointerUp: _onPointerUp,
        child: PdfView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          backgroundDecoration: BoxDecoration(color: palette.background),
          onDocumentLoaded: (document) {
            if (!mounted) return;
            _loaded = true;
            final total = document.pagesCount;
            _pageCount = total;
            widget.onPageCount?.call(total);
            var current = _controller.page;
            if (current < 1) current = 1;
            if (current > total) {
              current = total;
              _controller.jumpToPage(total);
            }
            _emitCurrent(current);
          },
          onPageChanged: (page) {
            _emitCurrent(page);
          },
          onDocumentError: (error) {
            if (!mounted) return;
            setState(() => _error = '无法打开 PDF：文件损坏或格式不受支持');
          },
        ),
      ),
    );
  }
}
