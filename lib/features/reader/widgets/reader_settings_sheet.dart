import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../core/reading_theme.dart';
import '../../../data/models/reader_settings.dart';
import '../../../state/settings_controller.dart';

class ReaderSettingsSheet extends StatelessWidget {
  const ReaderSettingsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<SettingsController>();
    final settings = controller.settings;
    final palette = settings.themeId.palette;

    return Container(
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        20 + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '阅读设置',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: palette.foreground,
            ),
          ),
          const SizedBox(height: 12),
          _SliderRow(
            label: '字号',
            valueText: settings.fontSize.toStringAsFixed(0),
            palette: palette,
            slider: Slider(
              key: const Key('font-size-slider'),
              value: settings.fontSize,
              min: ReaderSettings.minFontSize,
              max: ReaderSettings.maxFontSize,
              divisions:
                  (ReaderSettings.maxFontSize - ReaderSettings.minFontSize).round(),
              activeColor: palette.foreground,
              inactiveColor: palette.secondary.withValues(alpha: 0.35),
              onChanged: (value) =>
                  controller.update(settings.copyWith(fontSize: value.roundToDouble())),
            ),
          ),
          _SliderRow(
            label: '行距',
            valueText: settings.lineHeight.toStringAsFixed(1),
            palette: palette,
            slider: Slider(
              key: const Key('line-height-slider'),
              value: settings.lineHeight,
              min: ReaderSettings.minLineHeight,
              max: ReaderSettings.maxLineHeight,
              divisions:
                  ((ReaderSettings.maxLineHeight - ReaderSettings.minLineHeight) * 10)
                      .round(),
              activeColor: palette.foreground,
              inactiveColor: palette.secondary.withValues(alpha: 0.35),
              onChanged: (value) => controller
                  .update(settings.copyWith(lineHeight: (value * 10).round() / 10)),
            ),
          ),
          const SizedBox(height: 8),
          Text('背景', style: TextStyle(fontSize: 13, color: palette.secondary)),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final themeId in ReaderThemeId.values) ...[
                Expanded(
                  child: _ThemeSwatch(
                    key: Key('theme-${themeId.name}'),
                    themeId: themeId,
                    selected: themeId == settings.themeId,
                    onTap: () => controller.update(settings.copyWith(themeId: themeId)),
                  ),
                ),
                if (themeId != ReaderThemeId.values.last) const SizedBox(width: 8),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.valueText,
    required this.palette,
    required this.slider,
  });

  final String label;
  final String valueText;
  final ReadingPalette palette;
  final Widget slider;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 36,
          child: Text(
            label,
            style: TextStyle(fontSize: 13, color: palette.secondary),
          ),
        ),
        Expanded(child: slider),
        SizedBox(
          width: 32,
          child: Text(
            valueText,
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 13, color: palette.foreground),
          ),
        ),
      ],
    );
  }
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({
    super.key,
    required this.themeId,
    required this.selected,
    required this.onTap,
  });

  final ReaderThemeId themeId;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = themeId.palette;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        height: 44,
        decoration: BoxDecoration(
          color: palette.background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected
                ? palette.foreground
                : palette.secondary.withValues(alpha: 0.45),
            width: selected ? 2 : 1,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          themeId.label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: palette.foreground,
          ),
        ),
      ),
    );
  }
}
