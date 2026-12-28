import 'dart:ui' show Size;

/// 将页面槽位的逻辑像素尺寸换算为实际渲染尺寸，长边不超过 [maxDimension]。
Size computePdfRenderBox(Size slotLogicalPx, {double maxDimension = 2400}) {
  if (slotLogicalPx.width <= 0 || slotLogicalPx.height <= 0) return Size.zero;
  final longest = slotLogicalPx.longestSide;
  if (longest <= maxDimension) return slotLogicalPx;
  final scale = maxDimension / longest;
  return Size(slotLogicalPx.width * scale, slotLogicalPx.height * scale);
}
