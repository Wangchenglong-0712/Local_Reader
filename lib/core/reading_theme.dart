import 'package:material_ui/material_ui.dart';

import '../data/models/reader_settings.dart';

class ReadingPalette {
  const ReadingPalette({
    required this.background,
    required this.foreground,
    required this.secondary,
  });

  final Color background;
  final Color foreground;
  final Color secondary;
}

extension ReaderThemeIdX on ReaderThemeId {
  String get label {
    switch (this) {
      case ReaderThemeId.paper:
        return '羊皮纸';
      case ReaderThemeId.green:
        return '护眼绿';
      case ReaderThemeId.dark:
        return '夜间';
      case ReaderThemeId.black:
        return '纯黑';
    }
  }

  ReadingPalette get palette {
    switch (this) {
      case ReaderThemeId.paper:
        return const ReadingPalette(
          background: Color(0xFFFAF6EF),
          foreground: Color(0xFF2B2B2B),
          secondary: Color(0xFF8A8175),
        );
      case ReaderThemeId.green:
        return const ReadingPalette(
          background: Color(0xFFDCE8D2),
          foreground: Color(0xFF26352B),
          secondary: Color(0xFF6B7D6F),
        );
      case ReaderThemeId.dark:
        return const ReadingPalette(
          background: Color(0xFF121212),
          foreground: Color(0xFFB3B3B3),
          secondary: Color(0xFF7A7A7A),
        );
      case ReaderThemeId.black:
        return const ReadingPalette(
          background: Color(0xFF000000),
          foreground: Color(0xFF9A9A9A),
          secondary: Color(0xFF666666),
        );
    }
  }
}
