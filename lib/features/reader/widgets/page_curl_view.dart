import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';

enum _CurlDirection { next, previous }

/// 带仿真卷页效果的内容容器。
///
/// - 手指水平拖动时纸张从右下角卷起并跟随手指，松手后按拖动比例或速度决定
///   完成翻页还是回弹；
/// - 点击左右区域播放完整的卷页动画，点击中间区域触发 [onCenterTap]；
/// - [page]、[nextPage]、[previousPage] 是完整的“一屏”内容（单页或双页合页），
///   动画完成并回到静止状态后才回调 [onTurnNext] / [onTurnPrevious]，
///   由外层切换到对应内容。
class PageCurlView extends StatefulWidget {
  const PageCurlView({
    super.key,
    required this.page,
    required this.nextPage,
    required this.previousPage,
    required this.onTurnNext,
    required this.onTurnPrevious,
    required this.onCenterTap,
    required this.background,
    this.animationDuration = const Duration(milliseconds: 240),
    this.zoom = 1.0,
    this.minZoom = 0.8,
    this.maxZoom = 3.0,
    this.onZoomPreview,
    this.onZoomEnd,
    this.enableDragTurn = true,
    this.onPanUpdate,
    this.onPanEnd,
  });

  final Widget page;
  final Widget? nextPage;
  final Widget? previousPage;
  final VoidCallback onTurnNext;
  final VoidCallback onTurnPrevious;
  final VoidCallback onCenterTap;
  final Color background;
  final Duration animationDuration;

  /// 当前缩放比例，双指捏合时以此为基准计算缩放
  final double zoom;
  final double minZoom;
  final double maxZoom;

  /// 捏合过程中连续回调（高频，建议外层只更新内存状态）
  final ValueChanged<double>? onZoomPreview;

  /// 捏合结束回调（外层在此持久化缩放值）
  final VoidCallback? onZoomEnd;

  /// 为 false 时关闭单指拖动卷页，改为把拖动交给 [onPanUpdate]（如 PDF 放大后平移）
  final bool enableDragTurn;
  final ValueChanged<Offset>? onPanUpdate;
  final VoidCallback? onPanEnd;

  @override
  PageCurlViewState createState() => PageCurlViewState();
}

class PageCurlViewState extends State<PageCurlView>
    with SingleTickerProviderStateMixin {
  /// 卷起比例：0 表示当前页完整展示，1 表示整页已翻走。
  static const double _commitThreshold = 0.3;
  static const double _flingVelocity = 400;

  late final AnimationController _controller;
  _CurlDirection? _direction;
  double _fraction = 0;
  double _animFrom = 0;
  double _animTo = 0;
  bool _commitOnComplete = false;

  bool _dragging = false;
  double _dragStartX = 0;
  bool _dragResolved = false;

  Size _size = Size.zero;
  double _pixelRatio = 1;
  ui.Image? _sheetImage;
  int _captureToken = 0;
  final GlobalKey _sheetKey = GlobalKey();

  final Map<int, Offset> _pointers = {};
  bool _pinching = false;
  double _pinchStartDistance = 0;
  double _pinchStartZoom = 1;
  double _lastPreviewZoom = 0;
  bool _suppressTap = false;

  bool get _zoomEnabled => widget.onZoomPreview != null || widget.onZoomEnd != null;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.animationDuration,
    )
      ..addListener(_onTick)
      ..addStatusListener(_onStatus);
  }

  @override
  void dispose() {
    _captureToken++;
    _sheetImage?.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onTick() {
    if (_direction == null) return;
    final t = Curves.easeOutCubic.transform(_controller.value);
    final value = _animFrom + (_animTo - _animFrom) * t;
    if (value != _fraction) {
      setState(() => _fraction = value);
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _finishAnimation();
    }
  }

  bool _canGo(_CurlDirection dir) {
    return dir == _CurlDirection.next
        ? widget.nextPage != null
        : widget.previousPage != null;
  }

  void _disposeSheetImage() {
    _sheetImage?.dispose();
    _sheetImage = null;
  }

  /// 当前帧结束后截图被卷起的整屏内容，用于绘制纸张背面的镜像文字。
  Future<void> _captureSheet(int token) async {
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || token != _captureToken || _direction == null) return;
      final boundary = _sheetKey.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) return;
      final ratio = _pixelRatio.clamp(1.0, 2.0);
      final longest = math.max(_size.width, _size.height) * ratio;
      final scale = longest > 2400 ? ratio * 2400 / longest : ratio;
      final image = await boundary.toImage(pixelRatio: scale);
      if (!mounted || token != _captureToken || _direction == null) {
        image.dispose();
        return;
      }
      setState(() {
        _sheetImage?.dispose();
        _sheetImage = image;
      });
    } catch (_) {
      // 截图失败时纸张背面回退为纯色
    }
  }

  void _beginActive(_CurlDirection dir) {
    _disposeSheetImage();
    final token = ++_captureToken;
    setState(() {
      _direction = dir;
      _fraction = dir == _CurlDirection.next ? 0.0 : 1.0;
    });
    _captureSheet(token);
  }

  void _animateTo(double target, {required bool commit}) {
    _animFrom = _fraction;
    _animTo = target;
    _commitOnComplete = commit;
    _controller
      ..stop()
      ..value = 0
      ..forward();
  }

  void _finishAnimation() {
    final dir = _direction;
    if (dir == null) return;
    final commit = _commitOnComplete;
    _captureToken++;
    _disposeSheetImage();
    setState(() {
      _direction = null;
      _fraction = 0;
      _commitOnComplete = false;
    });
    if (!commit) return;
    if (dir == _CurlDirection.next) {
      widget.onTurnNext();
    } else {
      widget.onTurnPrevious();
    }
  }

  void _startAnimatedTurn(_CurlDirection dir) {
    if (_direction != null || !_canGo(dir)) return;
    _beginActive(dir);
    _animateTo(dir == _CurlDirection.next ? 1.0 : 0.0, commit: true);
  }

  void _handleTapUp(TapUpDetails details) {
    if (_direction != null || _pinching || _suppressTap) return;
    final width = _size.width;
    if (width <= 0) return;
    final x = details.localPosition.dx;
    if (x < width * 0.3) {
      _startAnimatedTurn(_CurlDirection.previous);
    } else if (x > width * 0.7) {
      _startAnimatedTurn(_CurlDirection.next);
    } else {
      widget.onCenterTap();
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!_zoomEnabled) return;
    if (_pointers.isEmpty) _suppressTap = false;
    _pointers[event.pointer] = event.localPosition;
    if (_pointers.length == 2) {
      _suppressTap = true;
      _beginPinch();
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_zoomEnabled || !_pointers.containsKey(event.pointer)) return;
    _pointers[event.pointer] = event.localPosition;
    if (!_pinching || _pointers.length < 2) return;
    final points = _pointers.values.toList(growable: false);
    final distance = (points[0] - points[1]).distance;
    if (distance <= 0 || _pinchStartDistance <= 0) return;
    final raw = _pinchStartZoom * distance / _pinchStartDistance;
    final clamped = raw.clamp(widget.minZoom, widget.maxZoom).toDouble();
    final stepped = ((clamped * 20).round() / 20)
        .clamp(widget.minZoom, widget.maxZoom)
        .toDouble();
    if (stepped != _lastPreviewZoom) {
      _lastPreviewZoom = stepped;
      widget.onZoomPreview?.call(stepped);
    }
  }

  void _onPointerUp(PointerEvent event) {
    if (!_zoomEnabled) return;
    _pointers.remove(event.pointer);
    if (_pinching && _pointers.length < 2) {
      _pinching = false;
      _lastPreviewZoom = 0;
      widget.onZoomEnd?.call();
    }
    if (_pointers.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pointers.isEmpty) _suppressTap = false;
      });
    }
  }

  void _beginPinch() {
    final points = _pointers.values.toList(growable: false);
    _pinching = true;
    _pinchStartDistance = (points[0] - points[1]).distance;
    if (_pinchStartDistance < 1) _pinchStartDistance = 1;
    _pinchStartZoom = widget.zoom;
    _lastPreviewZoom = widget.zoom;
    // 捏合优先：取消正在跟随拖动的卷页，让页面回到静止状态
    if (_dragging) {
      _dragging = false;
    }
    final dir = _direction;
    if (dir != null) {
      _animateTo(dir == _CurlDirection.next ? 0.0 : 1.0, commit: false);
    }
  }

  void _onDragStart(DragStartDetails details) {
    if (_direction != null || _pinching) return;
    _dragging = true;
    _dragResolved = false;
    _dragStartX = details.localPosition.dx;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (!_dragging || _pinching) return;
    final width = _size.width;
    if (width <= 0) return;
    final totalDx = details.localPosition.dx - _dragStartX;
    if (!_dragResolved) {
      if (totalDx.abs() < 4) return;
      final dir = totalDx < 0 ? _CurlDirection.next : _CurlDirection.previous;
      if (!_canGo(dir)) {
        _dragging = false;
        return;
      }
      _dragResolved = true;
      _beginActive(dir);
    }
    final dir = _direction;
    if (dir == null) return;
    final double nextFraction;
    if (dir == _CurlDirection.next) {
      nextFraction = (-totalDx / width).clamp(0.0, 1.0);
    } else {
      nextFraction = (1.0 - totalDx / width).clamp(0.0, 1.0);
    }
    if (nextFraction != _fraction) {
      setState(() => _fraction = nextFraction);
    }
  }

  void _onDragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final dir = _direction;
    if (dir == null) return;
    final velocity = details.primaryVelocity ?? 0;
    if (dir == _CurlDirection.next) {
      final commit = _fraction >= _commitThreshold || velocity < -_flingVelocity;
      _animateTo(commit ? 1.0 : 0.0, commit: commit);
    } else {
      final commit =
          _fraction <= 1 - _commitThreshold || velocity > _flingVelocity;
      _animateTo(commit ? 0.0 : 1.0, commit: commit);
    }
  }

  void _onDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    final dir = _direction;
    if (dir == null) return;
    _animateTo(dir == _CurlDirection.next ? 0.0 : 1.0, commit: false);
  }

  @override
  Widget build(BuildContext context) {
    _pixelRatio = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;
    final dir = _direction;
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        final Widget content;
        if (dir == null) {
          content = RepaintBoundary(key: _sheetKey, child: widget.page);
        } else {
          final geometry = _CurlGeometry.compute(_size, _fraction);
          final flipping = dir == _CurlDirection.next
              ? widget.page
              : (widget.previousPage ?? widget.page);
          final underlay =
              dir == _CurlDirection.next ? (widget.nextPage ?? widget.page) : widget.page;
          content = Stack(
            fit: StackFit.expand,
            children: [
              underlay,
              ClipPath(
                clipper: _PolygonClipper(geometry.frontPolygon),
                child: RepaintBoundary(key: _sheetKey, child: flipping),
              ),
              CustomPaint(
                painter: _CurlPainter(
                  geometry: geometry,
                  sheetImage: _sheetImage,
                  backColor: widget.background,
                ),
              ),
            ],
          );
        }
        final dragTurn = widget.enableDragTurn;
        final panEnabled = !dragTurn && widget.onPanUpdate != null;
        return Listener(
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerUp,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: _handleTapUp,
            onHorizontalDragStart: dragTurn ? _onDragStart : null,
            onHorizontalDragUpdate: dragTurn ? _onDragUpdate : null,
            onHorizontalDragEnd: dragTurn ? _onDragEnd : null,
            onHorizontalDragCancel: dragTurn ? _onDragCancel : null,
            onPanUpdate: panEnabled
                ? (details) {
                    if (!_pinching) widget.onPanUpdate!(details.delta);
                  }
                : null,
            onPanEnd: panEnabled ? (_) => widget.onPanEnd?.call() : null,
            onPanCancel: panEnabled ? () => widget.onPanEnd?.call() : null,
            child: content,
          ),
        );
      },
    );
  }
}

/// 一帧卷页所需的几何信息：正面裁剪区、纸张背面多边形与折痕位置。
class _CurlGeometry {
  _CurlGeometry({
    required this.frontPolygon,
    required this.flapPolygon,
    required this.flapPath,
    required this.shadowPath,
    required this.foldStart,
    required this.foldEnd,
    required this.shadeStart,
    required this.shadeEnd,
    required this.normal,
    required this.threshold,
  });

  final List<Offset> frontPolygon;
  final List<Offset> flapPolygon;
  final Path flapPath;
  final Path shadowPath;
  final Offset foldStart;
  final Offset foldEnd;
  final Offset shadeStart;
  final Offset shadeEnd;

  /// 折痕法向量（指向被卷起的角）。
  final Offset normal;

  /// 折痕在法向量方向上的投影值，折痕上任意点 P 满足 dot(P, normal) == threshold。
  final double threshold;

  static _CurlGeometry compute(Size size, double fraction) {
    final w = size.width;
    final h = size.height;
    final sheet = [
      Offset.zero,
      Offset(w, 0),
      Offset(w, h),
      Offset(0, h),
    ];
    final f = fraction.clamp(0.0, 1.0);
    final corner = Offset(w, h);
    // 触摸点从右下角向左上方沿弧线移动：f=0 贴在角上，f=1 越过左边界完成整页翻走
    final touch = Offset(
      w - 2 * w * f,
      h - h * 0.22 * math.sin(math.pi * f),
    );
    final d = corner - touch;
    if (d.distance < 0.5) {
      return _CurlGeometry(
        frontPolygon: sheet,
        flapPolygon: const [],
        flapPath: Path(),
        shadowPath: Path(),
        foldStart: corner,
        foldEnd: corner,
        shadeStart: corner,
        shadeEnd: corner,
        normal: const Offset(1, 0),
        threshold: w,
      );
    }
    final u = d / d.distance;
    final mid = (corner + touch) / 2;
    final threshold = mid.dx * u.dx + mid.dy * u.dy;

    final frontPoly = _clipHalfPlane(sheet, u, threshold, keepGreater: false);
    final flapPoly = _clipHalfPlane(sheet, u, threshold, keepGreater: true);
    final flapBack = flapPoly.map((p) {
      final side = p.dx * u.dx + p.dy * u.dy - threshold;
      return Offset(p.dx - 2 * side * u.dx, p.dy - 2 * side * u.dy);
    }).toList();

    var minSide = 0.0;
    for (final p in flapBack) {
      final side = p.dx * u.dx + p.dy * u.dy - threshold;
      if (side < minSide) minSide = side;
    }
    final foldDir = Offset(-u.dy, u.dx);
    final segment = _clipLineToRect(mid, foldDir, Rect.fromLTWH(0, 0, w, h));
    final flapPath = _polygonPath(flapBack);
    return _CurlGeometry(
      frontPolygon: frontPoly,
      flapPolygon: flapBack,
      flapPath: flapPath,
      shadowPath: flapPath.shift(const Offset(4, 6)),
      foldStart: segment?.$1 ?? mid,
      foldEnd: segment?.$2 ?? mid,
      shadeStart: mid,
      shadeEnd: mid + u * minSide,
      normal: u,
      threshold: threshold,
    );
  }

  static List<Offset> _clipHalfPlane(
    List<Offset> poly,
    Offset normal,
    double threshold, {
    required bool keepGreater,
  }) {
    final result = <Offset>[];
    final count = poly.length;
    if (count == 0) return result;
    double side(Offset p) {
      final s = p.dx * normal.dx + p.dy * normal.dy - threshold;
      return keepGreater ? s : -s;
    }

    for (var i = 0; i < count; i++) {
      final current = poly[i];
      final next = poly[(i + 1) % count];
      final sc = side(current);
      final sn = side(next);
      final currentInside = sc >= -1e-9;
      final nextInside = sn >= -1e-9;
      if (currentInside) result.add(current);
      if (currentInside != nextInside) {
        final t = sc / (sc - sn);
        result.add(
          Offset(
            current.dx + (next.dx - current.dx) * t,
            current.dy + (next.dy - current.dy) * t,
          ),
        );
      }
    }
    return result;
  }

  static (Offset, Offset)? _clipLineToRect(Offset origin, Offset dir, Rect rect) {
    var tMin = double.negativeInfinity;
    var tMax = double.infinity;
    bool update(double o, double d, double minValue, double maxValue) {
      if (d.abs() < 1e-9) {
        return o >= minValue && o <= maxValue;
      }
      var t1 = (minValue - o) / d;
      var t2 = (maxValue - o) / d;
      if (t1 > t2) {
        final tmp = t1;
        t1 = t2;
        t2 = tmp;
      }
      if (t1 > tMin) tMin = t1;
      if (t2 < tMax) tMax = t2;
      return tMin <= tMax;
    }

    if (!update(origin.dx, dir.dx, rect.left, rect.right)) return null;
    if (!update(origin.dy, dir.dy, rect.top, rect.bottom)) return null;
    if (tMin > tMax) return null;
    return (origin + dir * tMin, origin + dir * tMax);
  }
}

class _PolygonClipper extends CustomClipper<Path> {
  const _PolygonClipper(this.polygon);

  final List<Offset> polygon;

  @override
  Path getClip(Size size) => _polygonPath(polygon);

  @override
  bool shouldReclip(covariant _PolygonClipper oldClipper) {
    return oldClipper.polygon != polygon;
  }
}

class _CurlPainter extends CustomPainter {
  const _CurlPainter({
    required this.geometry,
    required this.sheetImage,
    required this.backColor,
  });

  final _CurlGeometry geometry;
  final ui.Image? sheetImage;
  final Color backColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (geometry.flapPolygon.isEmpty) return;
    final flap = geometry.flapPath;
    final bounds = flap.getBounds();
    if (bounds.isEmpty) return;

    // 1. 卷起纸张投射到下方页面或正面的阴影
    final shadowPaint = Paint()
      ..color = const Color(0x33000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawPath(geometry.shadowPath, shadowPaint);

    // 2. 纸张背面：优先绘制当前页的镜像内容，截取失败时用纯色纸背
    canvas.save();
    canvas.clipPath(flap);
    final image = sheetImage;
    if (image != null) {
      canvas.transform(_reflectionMatrix().storage);
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else {
      canvas.drawRect(Offset.zero & size, Paint()..color = backColor);
    }
    canvas.restore();

    // 3. 纸背沿卷曲方向的明暗渐变
    if ((geometry.shadeEnd - geometry.shadeStart).distance > 0.5) {
      final shader = ui.Gradient.linear(
        geometry.shadeStart,
        geometry.shadeEnd,
        const [
          Color(0x6B000000),
          Color(0x1A000000),
          Color(0x08000000),
          Color(0x29000000),
        ],
        const [0.0, 0.25, 0.72, 1.0],
      );
      canvas.save();
      canvas.clipPath(flap);
      canvas.drawRect(bounds, Paint()..shader = shader);
      canvas.restore();
    }

    // 4. 折痕高光
    if ((geometry.foldEnd - geometry.foldStart).distance > 0.5) {
      canvas.drawLine(
        geometry.foldStart,
        geometry.foldEnd,
        Paint()
          ..color = const Color(0x66FFFFFF)
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  Matrix4 _reflectionMatrix() {
    final ux = geometry.normal.dx;
    final uy = geometry.normal.dy;
    final t = geometry.threshold;
    return Matrix4.identity()
      ..setEntry(0, 0, 1 - 2 * ux * ux)
      ..setEntry(0, 1, -2 * ux * uy)
      ..setEntry(1, 0, -2 * uy * ux)
      ..setEntry(1, 1, 1 - 2 * uy * uy)
      ..setEntry(0, 3, 2 * t * ux)
      ..setEntry(1, 3, 2 * t * uy);
  }

  @override
  bool shouldRepaint(covariant _CurlPainter oldDelegate) {
    return oldDelegate.geometry != geometry ||
        oldDelegate.sheetImage != sheetImage ||
        oldDelegate.backColor != backColor;
  }
}

Path _polygonPath(List<Offset> points) {
  final path = Path();
  if (points.isEmpty) return path;
  path.moveTo(points.first.dx, points.first.dy);
  for (var i = 1; i < points.length; i++) {
    path.lineTo(points[i].dx, points[i].dy);
  }
  path.close();
  return path;
}
