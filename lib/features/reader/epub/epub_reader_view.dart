import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/reading_theme.dart';
import '../../../data/models/reader_settings.dart';
import 'epub_server.dart';

class EpubReaderView extends StatefulWidget {
  const EpubReaderView({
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
  EpubReaderViewState createState() => EpubReaderViewState();
}

class EpubReaderViewState extends State<EpubReaderView> {
  EpubServer? _server;
  WebViewController? _controller;
  bool _ready = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final server = await EpubServer.start(widget.filePath);
      _server = server;
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..enableZoom(false)
        ..setBackgroundColor(widget.settings.themeId.palette.background)
        ..addJavaScriptChannel('EpubBridge', onMessageReceived: _onJsMessage)
        ..setNavigationDelegate(
          NavigationDelegate(
            onWebResourceError: (error) {
              if ((error.isForMainFrame ?? true) && mounted) {
                setState(() => _error = '页面加载失败：${error.description}');
              }
            },
          ),
        );
      if (!mounted) {
        await server.close();
        return;
      }
      setState(() => _controller = controller);
      controller.loadRequest(
        Uri.parse(server.readerUrl(startCfi: widget.initialLocator)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '无法打开 EPUB：$e');
    }
  }

  void _onJsMessage(JavaScriptMessage message) {
    final Object? decoded;
    try {
      decoded = jsonDecode(message.message);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final data = decoded;
    switch (data['type']) {
      case 'ready':
        _ready = true;
        _applySettings();
      case 'relocated':
        final locator = data['locator'];
        if (locator is String && locator.isNotEmpty) {
          final percent = (data['percent'] as num?)?.toDouble();
          widget.onLocatorChanged(locator, percent);
        }
      case 'centerTap':
        widget.onCenterTap();
      case 'zoom':
        final raw = (data['zoom'] as num?)?.toDouble();
        if (raw != null) {
          widget.onZoomPreview?.call(ReaderSettings.normalizeZoom(raw));
        }
      case 'zoomEnd':
        widget.onZoomEnd?.call();
      case 'error':
        if (mounted) {
          setState(() => _error = 'EPUB 解析失败：${data['message']}');
        }
    }
  }

  void _applySettings() {
    final controller = _controller;
    if (controller == null || !_ready) return;
    final payload = {
      'fontSize': widget.settings.fontSize,
      'lineHeight': widget.settings.lineHeight,
      'theme': widget.settings.themeId.name,
      'zoom': widget.settings.zoom,
      'minZoom': ReaderSettings.minZoom,
      'maxZoom': ReaderSettings.maxZoom,
    };
    controller.runJavaScript('window.__applySettings(${jsonEncode(payload)});');
  }

  void jumpTo(String locator) {
    final controller = _controller;
    if (controller == null || !_ready) return;
    controller.runJavaScript('window.__goTo(${jsonEncode(locator)});');
  }

  /// 按目录中的章节路径跳转（相对 OPF 目录，可带 #anchor）
  void jumpToHref(String href) {
    final controller = _controller;
    if (controller == null || !_ready) return;
    controller.runJavaScript('window.__goToHref(${jsonEncode(href)});');
  }

  @override
  void didUpdateWidget(covariant EpubReaderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != widget.settings) {
      _controller?.setBackgroundColor(widget.settings.themeId.palette.background);
      _applySettings();
    }
  }

  @override
  void dispose() {
    _server?.close();
    super.dispose();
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
          style: TextStyle(color: palette.foreground, fontSize: 15),
        ),
      );
    }
    final controller = _controller;
    if (controller == null) {
      return Container(
        color: palette.background,
        alignment: Alignment.center,
        child: CircularProgressIndicator(color: palette.secondary),
      );
    }
    return Container(
      color: palette.background,
      child: WebViewWidget(controller: controller),
    );
  }
}
