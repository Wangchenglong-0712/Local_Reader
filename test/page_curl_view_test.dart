import 'package:ebook_reader/features/reader/widgets/page_curl_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  int nextCount = 0;
  int prevCount = 0;
  int centerCount = 0;

  setUp(() {
    nextCount = 0;
    prevCount = 0;
    centerCount = 0;
  });

  Widget buildSubject({bool hasNext = true, bool hasPrev = true}) {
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
}
