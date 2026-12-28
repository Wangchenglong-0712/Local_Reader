import 'dart:ui' show Size;

/// 判断可用区域是否应以左右双页并排展示。
///
/// 仅在横屏平板等足够宽的大屏上启用双页，竖屏或手机窄屏保持单页。
bool isWideSpread(Size size) {
  if (size.width < 720) return false;
  if (size.shortestSide < 480) return false;
  return size.width / size.height >= 1.2;
}
