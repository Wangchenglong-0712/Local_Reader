enum ReaderThemeId { paper, green, dark, black }

class ReaderSettings {
  const ReaderSettings({
    this.fontSize = 20,
    this.lineHeight = 1.7,
    this.themeId = ReaderThemeId.paper,
    this.zoom = 1.0,
  });

  final double fontSize;
  final double lineHeight;
  final ReaderThemeId themeId;

  /// 页面缩放比例（全局设置，翻页与重开应用后保持）
  final double zoom;

  static const double minFontSize = 14;
  static const double maxFontSize = 30;
  static const double minLineHeight = 1.3;
  static const double maxLineHeight = 2.2;
  static const double minZoom = 0.8;
  static const double maxZoom = 3.0;
  static const double zoomStep = 0.1;

  /// 将任意缩放值规范化到合法范围并按 0.05 步进量化
  static double normalizeZoom(double value) {
    final clamped = value.clamp(minZoom, maxZoom).toDouble();
    return ((clamped * 20).round() / 20).clamp(minZoom, maxZoom).toDouble();
  }

  ReaderSettings copyWith({
    double? fontSize,
    double? lineHeight,
    ReaderThemeId? themeId,
    double? zoom,
  }) {
    return ReaderSettings(
      fontSize: fontSize ?? this.fontSize,
      lineHeight: lineHeight ?? this.lineHeight,
      themeId: themeId ?? this.themeId,
      zoom: zoom ?? this.zoom,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'fontSize': fontSize,
      'lineHeight': lineHeight,
      'theme': themeId.name,
      'zoom': zoom,
    };
  }

  factory ReaderSettings.fromJson(Map<String, dynamic> json) {
    final rawSize = (json['fontSize'] as num?)?.toDouble() ?? 20;
    final rawHeight = (json['lineHeight'] as num?)?.toDouble() ?? 1.7;
    final rawZoom = (json['zoom'] as num?)?.toDouble() ?? 1.0;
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
      zoom: normalizeZoom(rawZoom),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is ReaderSettings &&
        other.fontSize == fontSize &&
        other.lineHeight == lineHeight &&
        other.themeId == themeId &&
        other.zoom == zoom;
  }

  @override
  int get hashCode => Object.hash(fontSize, lineHeight, themeId, zoom);

  @override
  String toString() =>
      'ReaderSettings(fontSize: $fontSize, lineHeight: $lineHeight, themeId: $themeId, zoom: $zoom)';
}
