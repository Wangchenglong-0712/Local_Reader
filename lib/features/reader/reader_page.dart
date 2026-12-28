import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/reading_theme.dart';
import '../../data/book_repository.dart';
import '../../data/models/book.dart';
import '../../data/models/bookmark.dart';
import '../../data/models/reader_settings.dart';
import '../../data/models/reading_progress.dart';
import '../../state/settings_controller.dart';
import 'epub/epub_reader_view.dart';
import 'pdf/pdf_reader_view.dart';
import 'toc/book_toc_service.dart';
import 'toc/toc_models.dart';
import 'txt/txt_reader_view.dart';
import 'widgets/bookmarks_sheet.dart';
import 'widgets/reader_settings_sheet.dart';
import 'widgets/toc_sheet.dart';

class ReaderPage extends StatefulWidget {
  const ReaderPage({super.key, required this.book});

  final Book book;

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  late final BookRepository _repository;

  bool _loading = true;
  String? _loadError;

  String _locator = '';
  double _percent = 0;
  List<Bookmark> _bookmarks = const [];
  bool _overlayVisible = false;
  Timer? _saveTimer;
  int? _pdfPageCount;
  final ValueNotifier<BookToc?> _tocNotifier = ValueNotifier<BookToc?>(null);

  final GlobalKey<TxtReaderViewState> _txtKey = GlobalKey<TxtReaderViewState>();
  final GlobalKey<EpubReaderViewState> _epubKey = GlobalKey<EpubReaderViewState>();
  final GlobalKey<PdfReaderViewState> _pdfKey = GlobalKey<PdfReaderViewState>();

  @override
  void initState() {
    super.initState();
    _repository = context.read<BookRepository>();
    _init();
  }

  Future<void> _init() async {
    final book = widget.book;
    final bookId = book.id;
    if (bookId == null) {
      setState(() {
        _loading = false;
        _loadError = '无效的书籍记录';
      });
      return;
    }
    try {
      final file = _repository.fileOf(book);
      if (!await file.exists()) {
        throw StateError('书籍文件已丢失');
      }
      unawaited(_loadToc());
      final progress = await _repository.getProgress(bookId);
      final bookmarks = await _repository.listBookmarks(bookId);
      await _repository.touchOpened(bookId, DateTime.now().millisecondsSinceEpoch);
      if (!mounted) return;
      setState(() {
        _locator = progress?.locator ?? _defaultLocator(book);
        _percent = progress?.percent ?? 0;
        _bookmarks = bookmarks;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '打开失败：$e';
      });
    }
  }

  String _defaultLocator(Book book) {
    switch (book.format) {
      case BookFormat.txt:
      case BookFormat.pdf:
        return '0';
      case BookFormat.epub:
        return '';
    }
  }

  Future<void> _loadToc() async {
    final book = widget.book;
    try {
      final toc = await BookTocService.load(book.format, _repository.fileOf(book).path);
      _tocNotifier.value = toc;
    } catch (e) {
      _tocNotifier.value = BookToc(error: '目录解析失败：$e');
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _saveProgressNow();
    _tocNotifier.dispose();
    super.dispose();
  }

  void _onLocatorChanged(String locator, double? percent) {
    if (locator.isEmpty) return;
    _locator = locator;
    if (percent != null) {
      _percent = percent.clamp(0.0, 1.0);
    }
    if (mounted && _overlayVisible) {
      setState(() {});
    }
    _scheduleSave();
  }

  void _onPdfPageCount(int count) {
    _pdfPageCount = count;
    if (mounted && _overlayVisible) {
      setState(() {});
    }
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 600), _saveProgressNow);
  }

  Future<void> _saveProgressNow() async {
    final bookId = widget.book.id;
    if (bookId == null) return;
    try {
      await _repository.saveProgress(
        ReadingProgress(
          bookId: bookId,
          locator: _locator,
          percent: _percent.clamp(0.0, 1.0),
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    } catch (_) {
      // 进度保存失败不阻断阅读
    }
  }

  bool get _hasBookmarkAtCurrent =>
      _locator.isNotEmpty && _bookmarks.any((b) => b.locator == _locator);

  String _currentPreview() {
    switch (widget.book.format) {
      case BookFormat.txt:
        return _txtKey.currentState?.currentPreview() ?? '';
      case BookFormat.epub:
        return '已读 ${(_percent * 100).toStringAsFixed(0)}% 处';
      case BookFormat.pdf:
        final page = int.tryParse(_locator) ?? 0;
        return '第 ${page + 1} 页';
    }
  }

  Future<void> _toggleBookmark() async {
    final bookId = widget.book.id;
    if (bookId == null) return;
    final existing = _bookmarks.where((b) => b.locator == _locator).toList();
    if (existing.isNotEmpty) {
      for (final bookmark in existing) {
        final id = bookmark.id;
        if (id != null) await _repository.deleteBookmark(id);
      }
    } else {
      await _repository.addBookmark(
        Bookmark(
          bookId: bookId,
          locator: _locator,
          percent: _percent,
          preview: _currentPreview(),
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
    final list = await _repository.listBookmarks(bookId);
    if (mounted) {
      setState(() => _bookmarks = list);
    }
  }

  Future<void> _deleteBookmark(Bookmark bookmark) async {
    final id = bookmark.id;
    final bookId = widget.book.id;
    if (id == null || bookId == null) return;
    await _repository.deleteBookmark(id);
    final list = await _repository.listBookmarks(bookId);
    if (mounted) {
      setState(() => _bookmarks = list);
    }
  }

  Future<void> _showBookmarks() async {
    final selected = await showModalBottomSheet<Bookmark>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => BookmarksSheet(
        bookmarks: _bookmarks,
        onDelete: _deleteBookmark,
      ),
    );
    if (selected != null) {
      _jumpTo(selected);
    }
  }

  void _jumpTo(Bookmark bookmark) {
    switch (widget.book.format) {
      case BookFormat.txt:
        _txtKey.currentState?.jumpTo(bookmark.locator);
      case BookFormat.epub:
        _epubKey.currentState?.jumpTo(bookmark.locator);
      case BookFormat.pdf:
        _pdfKey.currentState?.jumpTo(bookmark.locator);
    }
    _locator = bookmark.locator;
    _percent = bookmark.percent.clamp(0.0, 1.0);
    _scheduleSave();
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _showSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => const ReaderSettingsSheet(),
    );
  }

  Future<void> _showToc() async {
    final selected = await showModalBottomSheet<TocEntry>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => ValueListenableBuilder<BookToc?>(
        valueListenable: _tocNotifier,
        builder: (context, toc, _) => TocSheet(
          loading: toc == null,
          toc: toc,
          error: toc?.error,
        ),
      ),
    );
    if (selected != null) _jumpToTocEntry(selected);
  }

  void _jumpToTocEntry(TocEntry entry) {
    switch (widget.book.format) {
      case BookFormat.txt:
        final locator = entry.locator;
        if (locator != null) _txtKey.currentState?.jumpTo(locator);
      case BookFormat.pdf:
        final locator = entry.locator;
        if (locator != null) _pdfKey.currentState?.jumpTo(locator);
      case BookFormat.epub:
        final href = entry.href;
        if (href != null) _epubKey.currentState?.jumpToHref(href);
    }
  }

  void _zoomBy(double delta) {
    if (!mounted) return;
    final controller = context.read<SettingsController>();
    final settings = controller.settings;
    final next = ReaderSettings.normalizeZoom(settings.zoom + delta);
    if (next == settings.zoom) return;
    controller.update(settings.copyWith(zoom: next));
  }

  void _resetZoom() {
    if (!mounted) return;
    final controller = context.read<SettingsController>();
    final settings = controller.settings;
    if (settings.zoom == 1.0) return;
    controller.update(settings.copyWith(zoom: 1.0));
  }

  void _onZoomPreview(double zoom) {
    if (!mounted) return;
    final controller = context.read<SettingsController>();
    final normalized = ReaderSettings.normalizeZoom(zoom);
    if (normalized == controller.settings.zoom) return;
    controller.preview(controller.settings.copyWith(zoom: normalized));
  }

  void _onZoomEnd() {
    if (!mounted) return;
    context.read<SettingsController>().commit();
  }

  void _toggleOverlay() {
    setState(() => _overlayVisible = !_overlayVisible);
  }

  String _progressLabel() {
    if (widget.book.format == BookFormat.pdf) {
      final page = int.tryParse(_locator) ?? 0;
      final total = _pdfPageCount;
      if (total != null && total > 0) {
        return '第 ${page + 1} / $total 页';
      }
      return '第 ${page + 1} 页';
    }
    return '已读 ${(_percent * 100).toStringAsFixed(1)}%';
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsController>().settings;
    final palette = settings.themeId.palette;

    if (_loading) {
      return Scaffold(
        backgroundColor: palette.background,
        body: Center(child: CircularProgressIndicator(color: palette.secondary)),
      );
    }

    final error = _loadError;
    if (error != null) {
      return Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned(
                left: 4,
                top: 4,
                child: IconButton(
                  tooltip: '返回',
                  icon: Icon(Icons.arrow_back, color: palette.foreground),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    error,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, color: palette.foreground),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: palette.background,
      body: Stack(
        children: [
          Positioned.fill(child: _buildReader(settings)),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: _overlay(_topBar(palette)),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _overlay(_bottomBar(palette, settings)),
          ),
        ],
      ),
    );
  }

  Widget _buildReader(ReaderSettings settings) {
    final book = widget.book;
    final filePath = _repository.fileOf(book).path;
    switch (book.format) {
      case BookFormat.txt:
        return TxtReaderView(
          key: _txtKey,
          filePath: filePath,
          settings: settings,
          initialLocator: _locator.isEmpty ? '0' : _locator,
          onLocatorChanged: _onLocatorChanged,
          onCenterTap: _toggleOverlay,
          onZoomPreview: _onZoomPreview,
          onZoomEnd: _onZoomEnd,
        );
      case BookFormat.epub:
        return EpubReaderView(
          key: _epubKey,
          filePath: filePath,
          settings: settings,
          initialLocator: _locator,
          onLocatorChanged: _onLocatorChanged,
          onCenterTap: _toggleOverlay,
          onZoomPreview: _onZoomPreview,
          onZoomEnd: _onZoomEnd,
        );
      case BookFormat.pdf:
        return PdfReaderView(
          key: _pdfKey,
          filePath: filePath,
          settings: settings,
          initialLocator: _locator,
          onLocatorChanged: _onLocatorChanged,
          onPageCount: _onPdfPageCount,
          onCenterTap: _toggleOverlay,
          onZoomPreview: _onZoomPreview,
          onZoomEnd: _onZoomEnd,
        );
    }
  }

  Widget _overlay(Widget child) {
    return IgnorePointer(
      ignoring: !_overlayVisible,
      child: AnimatedOpacity(
        opacity: _overlayVisible ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: child,
      ),
    );
  }

  Widget _topBar(ReadingPalette palette) {
    return Container(
      color: palette.background.withValues(alpha: 0.96),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 48,
          child: Row(
            children: [
              IconButton(
                key: const Key('reader-back-button'),
                tooltip: '返回',
                icon: Icon(Icons.arrow_back, color: palette.foreground),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              Expanded(
                child: Text(
                  widget.book.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: palette.foreground,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 12, right: 16),
                child: Text(
                  _progressLabel(),
                  style: TextStyle(fontSize: 12, color: palette.secondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _barIconButton({
    required Key key,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
    required Color color,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      icon: Icon(icon, size: 21, color: color),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 38, height: 40),
      onPressed: onPressed,
    );
  }

  Widget _bottomBar(ReadingPalette palette, ReaderSettings settings) {
    final canCustomize = widget.book.format != BookFormat.pdf;
    return Container(
      color: palette.background.withValues(alpha: 0.96),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 52,
          child: Row(
            children: [
              const SizedBox(width: 8),
              _ZoomControls(
                zoom: settings.zoom,
                palette: palette,
                onZoomOut: () => _zoomBy(-ReaderSettings.zoomStep),
                onZoomIn: () => _zoomBy(ReaderSettings.zoomStep),
                onReset: _resetZoom,
              ),
              const Spacer(),
              _barIconButton(
                key: const Key('reader-toc-button'),
                tooltip: '目录',
                icon: Icons.toc,
                onPressed: _showToc,
                color: palette.foreground,
              ),
              _barIconButton(
                key: const Key('reader-bookmark-toggle'),
                tooltip: _hasBookmarkAtCurrent ? '移除书签' : '添加书签',
                icon: _hasBookmarkAtCurrent ? Icons.bookmark : Icons.bookmark_border,
                onPressed: _toggleBookmark,
                color: palette.foreground,
              ),
              _barIconButton(
                key: const Key('reader-bookmarks-button'),
                tooltip: '书签列表',
                icon: Icons.bookmarks_outlined,
                onPressed: _showBookmarks,
                color: palette.foreground,
              ),
              if (canCustomize)
                _barIconButton(
                  key: const Key('reader-settings-button'),
                  tooltip: '阅读设置',
                  icon: Icons.text_fields,
                  onPressed: _showSettings,
                  color: palette.foreground,
                ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

class _ZoomControls extends StatelessWidget {
  const _ZoomControls({
    required this.zoom,
    required this.palette,
    required this.onZoomOut,
    required this.onZoomIn,
    required this.onReset,
  });

  final double zoom;
  final ReadingPalette palette;
  final VoidCallback onZoomOut;
  final VoidCallback onZoomIn;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: const Key('reader-zoom-out'),
          tooltip: '缩小',
          icon: Icon(Icons.remove, size: 20, color: palette.foreground),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 34, height: 40),
          onPressed: zoom > ReaderSettings.minZoom ? onZoomOut : null,
        ),
        Tooltip(
          message: '重置为 100%',
          child: InkWell(
            key: const Key('reader-zoom-reset'),
            borderRadius: BorderRadius.circular(6),
            onTap: onReset,
            child: SizedBox(
              width: 46,
              height: 36,
              child: Center(
                child: Text(
                  '${(zoom * 100).round()}%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: palette.foreground,
                  ),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          key: const Key('reader-zoom-in'),
          tooltip: '放大',
          icon: Icon(Icons.add, size: 20, color: palette.foreground),
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints.tightFor(width: 34, height: 40),
          onPressed: zoom < ReaderSettings.maxZoom ? onZoomIn : null,
        ),
      ],
    );
  }
}
