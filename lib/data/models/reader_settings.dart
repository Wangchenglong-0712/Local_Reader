enum ReaderThemeId { paper, green, dark, black }

class ReaderSettings {
  const ReaderSettings({
    this.fontSize = 20,
    this.lineHeight = 1.7,
    this.themeId = ReaderThemeId.paper,
  });

  final double fontSize;
  final double lineHeight;
  final ReaderThemeId themeId;

  static const double minFontSize = 14;
  static const double maxFontSize = 30;
  static const double minLineHeight = 1.3;
  static const double maxLineHeight = 2.2;

  ReaderSettings copyWith({
    double? fontSize,
    double? lineHeight,
    ReaderThemeId? themeId,
  }) {
    return ReaderSettings(
      fontSize: fontSize ?? this.fontSize,
      lineHeight: lineHeight ?? this.lineHeight,
      themeId: themeId ?? this.themeId,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'fontSize': fontSize,
      'lineHeight': lineHeight,
      'theme': themeId.name,
    };
  }

  factory ReaderSettings.fromJson(Map<String, dynamic> json) {
    final rawSize = (json['fontSize'] as num?)?.toDouble() ?? 20;
    final rawHeight = (json['lineHeight'] as num?)?.toDouble() ?? 1.7;
    final themeName = json['theme'] as String? ?? ReaderThemeId.paper.name;
    var themeId = ReaderThemeId.paper;
    for (final id in ReaderThemeId.values) {
      if (id.name == themeName) {
        themeId = id;
        break;
      }
    }
    return ReaderSettings(
      fontSize: rawSize.clamp(minFontSize, maxFontSize),
      lineHeight: rawHeight.clamp(minLineHeight, maxLineHeight),
      themeId: themeId,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is ReaderSettings &&
        other.fontSize == fontSize &&
        other.lineHeight == lineHeight &&
        other.themeId == themeId;
  }

  @override
  int get hashCode => Object.hash(fontSize, lineHeight, themeId);

  @override
  String toString() =>
      'ReaderSettings(fontSize: $fontSize, lineHeight: $lineHeight, themeId: $themeId)';
}
