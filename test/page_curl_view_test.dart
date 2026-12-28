import 'package:ebook_reader/features/reader/widgets/page_curl_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  int nextCount = 0;
  int prevCount = 0;
  int centerCount = 0;
  int zoomEndCount = 0;
  List<double> zoomPreviews = [];

  setUp(() {
    nextCount = 0;
    prevCount = 0;
    centerCount = 0;
    zoomEndCount = 0;
    zoomPreviews = [];
  });

  Widget buildSubject({
    bool hasNext = true,
    bool hasPrev = true,
    bool enableDragTurn = true,
    double zoom = 1.0,
    double maxZoom = 2.0,
    ValueChanged<double>? onZoomPreview,
    VoidCallback? onZoomEnd,
    ValueChanged<Offset>? onPanUpdate,
  }) {
    return MaterialApp(
      home: PageCurlView(
        page: const ColoredBox(
          color: Color(0xFFFFFFFF),
          child: Center(child: Text('当前页')),
        ),
        nextPage: hasNext
            ? const ColoredBox(
                color: Color(0xFFEEEEEE),
                child: Center(child: Text('下一页')),
              )
            : null,
        previousPage: hasPrev
            ? const ColoredBox(
                color: Color(0xFFDDDDDD),
                child: Center(child: Text('上一页')),
              )
            : null,
        onTurnNext: () => nextCount++,
        onTurnPrevious: () => prevCount++,
        onCenterTap: () => centerCount++,
        background: const Color(0xFFFFFFFF),
        zoom: zoom,
        minZoom: 0.8,
        maxZoom: maxZoom,
        onZoomPreview: onZoomPreview,
        onZoomEnd: onZoomEnd,
        enableDragTurn: enableDragTurn,
        onPanUpdate: onPanUpdate,
      ),
    );
  }

  testWidgets('点击右侧播放卷页动画，动画结束后回调下一页', (tester) async {
    await tester.pumpWidget(buildSubject());

    await tester.tapAt(const Offset(740, 300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    // 动画进行中：下层已渲染下一页内容
    expect(find.text('当前页'), findsOneWidget);
    expect(find.text('下一页'), findsOneWidget);
    expect(nextCount, 0);

    await tester.pumpAndSettle();
    expect(nextCount, 1);
    expect(prevCount, 0);
    expect(find.text('下一页'), findsNothing);
  });

  testWidgets('点击左侧播放卷页动画，动画结束后回调上一页', (tester) async {
    await tester.pumpWidget(buildSubject());

    await tester.tapAt(const Offset(60, 300));
    await tester.pumpAndSettle();

    expect(prevCount, 1);
    expect(nextCount, 0);
  });

  testWidgets('点击中间区域只触发中间点击回调', (tester) async {
    await tester.pumpWidget(buildSubject());

    await tester.tapAt(const Offset(400, 300));
    await tester.pumpAndSettle();

    expect(centerCount, 1);
    expect(nextCount, 0);
    expect(prevCount, 0);
  });

  testWidgets('没有下一页时点击右侧不触发翻页', (tester) async {
    await tester.pumpWidget(buildSubject(hasNext: false));

    await tester.tapAt(const Offset(740, 300));
    await tester.pumpAndSettle();

    expect(nextCount, 0);
    expect(find.text('下一页'), findsNothing);
  });

  testWidgets('横向拖动超过阈值松手后完成翻页', (tester) async {
    await tester.pumpWidget(buildSubject());

    final gesture = await tester.startGesture(const Offset(760, 300));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-330, 0));
    await tester.pump();
    expect(find.text('下一页'), findsOneWidget);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(nextCount, 1);
  });

  testWidgets('拖动距离不足时回弹不翻页', (tester) async {
    await tester.pumpWidget(buildSubject());

    await tester.timedDragFrom(
      const Offset(760, 300),
      const Offset(-120, 0),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();

    expect(nextCount, 0);
    expect(find.text('下一页'), findsNothing);
  });

  testWidgets('向右拖动超过阈值回到上一页', (tester) async {
    await tester.pumpWidget(buildSubject());

    final gesture = await tester.startGesture(const Offset(40, 300));
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(330, 0));
    await tester.pump();
    expect(find.text('上一页'), findsOneWidget);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(prevCount, 1);
  });

  testWidgets('点击翻页提交延迟低于 300ms', (tester) async {
    await tester.pumpWidget(buildSubject());
    final curl = tester.widget<PageCurlView>(find.byType(PageCurlView));
    expect(curl.animationDuration.inMilliseconds, lessThan(300));

    await tester.tapAt(const Offset(740, 300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    expect(nextCount, 1);
  });

  testWidgets('双指捏合连续回调缩放并在结束时提交', (tester) async {
    await tester.pumpWidget(
      buildSubject(
        onZoomPreview: zoomPreviews.add,
        onZoomEnd: () => zoomEndCount++,
      ),
    );

    final first = await tester.startGesture(const Offset(300, 300));
    final second = await tester.startGesture(const Offset(450, 300));
    await tester.pump();

    // 初始两指间距 150，拉开到 225 -> 1.5 倍
    await first.moveTo(const Offset(225, 300));
    await tester.pump();
    expect(zoomPreviews, isNotEmpty);
    expect(zoomPreviews.last, closeTo(1.5, 0.001));

    // 继续拉开到 375 -> 2.5 倍，被 maxZoom=2.0 限制
    await second.moveTo(const Offset(600, 300));
    await tester.pump();
    expect(zoomPreviews.last, 2.0);

    await first.up();
    await tester.pump();
    expect(zoomEndCount, 1);
    await second.up();
    await tester.pump();

    // 捏合过程不会误触发点击翻页或菜单
    expect(nextCount, 0);
    expect(centerCount, 0);
  });

  testWidgets('关闭卷页拖动时把拖动转为平移回调', (tester) async {
    final panDeltas = <Offset>[];
    await tester.pumpWidget(
      buildSubject(enableDragTurn: false, onPanUpdate: panDeltas.add),
    );

    await tester.dragFrom(const Offset(400, 300), const Offset(-80, 0));
    await tester.pumpAndSettle();

    expect(panDeltas, isNotEmpty);
    final totalDx = panDeltas.fold<double>(0, (sum, delta) => sum + delta.dx);
    expect(totalDx, lessThan(0));
    expect(nextCount, 0);
  });
}
