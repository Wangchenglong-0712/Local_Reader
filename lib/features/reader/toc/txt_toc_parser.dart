import 'toc_models.dart';

/// 从纯文本内容中启发式识别章节标题。
///
/// 优先匹配强结构特征（第 X 章/卷/节、Chapter N、特殊章节名、Markdown 标题），
/// 若全书未识别到任何强章节，再回退到编号标题（1、xxx / 一、xxx）。
class TxtTocParser {
  TxtTocParser._();

  static const int _maxEntries = 5000;
  static const int _maxTitleLength = 48;

  static const String _cnNum = r'[0-9０-９零〇一二三四五六七八九十百千万两]+';

  static final RegExp _chineseNumberedRe = RegExp(
    '^第\\s*$_cnNum\\s*([卷部篇章节回话幕集])\\s*([：:、.．\\-—]|\\s+|)(.*)\$',
  );

  static final RegExp _volumePrefixRe = RegExp(
    '^卷\\s*$_cnNum\\s*(?:[：:、.．\\-—]|\\s+|)(.*)\$',
  );

  static final RegExp _specialRe = RegExp(
    r'^(?:序章|序言|前言|引言|引子|楔子|后记|尾声|终章|结语|'
    r'完本感言|作者的话|内容简介|'
    r'番外[0-9一二三四五六七八九十]*|附录[0-9一二三四五六七八九十]*)'
    r'(?:$|\s+.*$|[:：、.．\-—].*$)',
  );

  static final RegExp _englishChapterRe = RegExp(
    r'^(?:Chapter|CHAPTER|Ch\.)\s*(?:[0-9]+|[IVXLCDM]+)(?:\s*[:：.\-—]?\s*.*)?$',
  );

  static final RegExp _englishPartRe = RegExp(
    r'^(?:Part|PART|Volume|VOLUME|Book|BOOK)\s+(?:[0-9]+|[IVXLCDM]+)(?:\s*[:：.\-—]?\s*.*)?$',
  );

  static final RegExp _englishSpecialRe = RegExp(
    r'^(?:Prologue|Epilogue|Introduction|Preface|Foreword|Afterword|Appendix)'
    r'(?:\s+(?:[IVXLC0-9]+))?(?:\s*[:：.\-—]\s*.*)?$',
    caseSensitive: false,
  );

  static final RegExp _markdownRe = RegExp(r'^(#{1,4})\s+(.+?)\s*#*\s*$');

  static final RegExp _numberedFallbackRe = RegExp(
    r'^(?:[0-9]{1,3}|[一二三四五六七八九十百]{1,4})[、.．]\s*(\S.{0,28})$',
  );

  static final RegExp _pageNumberSuffixRe = RegExp(
    r'(?:[.．·…]{2,}|\s{2,})\s*\d{1,4}$',
  );

  static final RegExp _sentenceParticleStartRe = RegExp(
    r'^[的了中里是讲说和与及为在到将被把]',
  );

  static final RegExp _badEndingRe = RegExp(r'[。；;，,、]$');

  static final RegExp _whitespaceRe = RegExp(r'\s+');

  static List<TocEntry> parse(String text) {
    if (text.isEmpty) return const [];
    final strong = <_HeadingCandidate>[];
    _forEachLine(text, (offset, line) {
      if (strong.length >= _maxEntries) return false;
      final candidate = _matchStrongHeading(line);
      if (candidate != null) {
        strong.add(
          _HeadingCandidate(
            offset: offset,
            title: candidate.title,
            level: candidate.level,
          ),
        );
      }
      return true;
    });

    var chosen = strong;
    if (chosen.isEmpty) {
      final fallback = <_HeadingCandidate>[];
      _forEachLine(text, (offset, line) {
        if (fallback.length >= _maxEntries) return false;
        final title = _matchFallbackHeading(line);
        if (title != null) {
          fallback.add(_HeadingCandidate(offset: offset, title: title, level: 0));
        }
        return true;
      });
      chosen = fallback;
    }
    if (chosen.isEmpty) return const [];

    var minLevel = chosen.first.level;
    for (final c in chosen) {
      if (c.level < minLevel) minLevel = c.level;
    }
    final total = text.length;
    return chosen
        .map(
          (c) => TocEntry(
            title: c.title,
            level: (c.level - minLevel).clamp(0, 5),
            locator: '${c.offset}',
            percent: total == 0 ? null : (c.offset / total).clamp(0.0, 1.0),
          ),
        )
        .toList(growable: false);
  }

  static void _forEachLine(
    String text,
    bool Function(int offset, String line) visit,
  ) {
    var start = 0;
    while (start <= text.length) {
      final index = text.indexOf('\n', start);
      final end = index == -1 ? text.length : index;
      var line = text.substring(start, end);
      if (line.endsWith('\r')) {
        line = line.substring(0, line.length - 1);
      }
      if (!visit(start, line)) return;
      if (index == -1) break;
      start = index + 1;
    }
  }

  static _MatchedHeading? _matchStrongHeading(String rawLine) {
    final line = _normalizeLine(rawLine);
    if (line.isEmpty || line.length > _maxTitleLength) return null;
    if (_pageNumberSuffixRe.hasMatch(line)) return null;
    if (_badEndingRe.hasMatch(line)) return null;

    final markdown = _markdownRe.firstMatch(line);
    if (markdown != null) {
      final hashes = markdown.group(1)!;
      final title = _cleanTitle(markdown.group(2)!);
      if (title.isEmpty) return null;
      return _MatchedHeading(
        title,
        (hashes.length - 1).clamp(0, 5),
      );
    }

    final chinese = _chineseNumberedRe.firstMatch(line);
    if (chinese != null) {
      final unit = chinese.group(1)!;
      final separator = chinese.group(2) ?? '';
      final rest = chinese.group(3)?.trim() ?? '';
      if (_rejectChapterRemainder(rest, separator)) return null;
      final level = switch (unit) {
        '卷' || '部' || '篇' => 0,
        '节' => 2,
        _ => 1,
      };
      return _MatchedHeading(_cleanTitle(line), level);
    }

    final volumePrefix = _volumePrefixRe.firstMatch(line);
    if (volumePrefix != null) {
      final rest = volumePrefix.group(1)?.trim() ?? '';
      if (_rejectChapterRemainder(rest, '')) return null;
      return _MatchedHeading(_cleanTitle(line), 0);
    }

    if (_specialRe.hasMatch(line)) {
      return _MatchedHeading(_cleanTitle(line), 1);
    }

    if (_englishChapterRe.hasMatch(line)) {
      return _MatchedHeading(_cleanTitle(line), 1);
    }
    if (_englishPartRe.hasMatch(line)) {
      return _MatchedHeading(_cleanTitle(line), 0);
    }
    if (_englishSpecialRe.hasMatch(line)) {
      return _MatchedHeading(_cleanTitle(line), 1);
    }
    return null;
  }

  static bool _rejectChapterRemainder(String rest, String separator) {
    if (rest.isEmpty) return false;
    if (rest.contains('。') || rest.contains('；') || rest.contains(';')) {
      return true;
    }
    if (_badEndingRe.hasMatch(rest)) return true;
    if (separator.isEmpty) {
      if (rest.length > 24) return true;
      if (_sentenceParticleStartRe.hasMatch(rest)) return true;
    }
    return false;
  }

  static String? _matchFallbackHeading(String rawLine) {
    final line = _normalizeLine(rawLine);
    if (line.isEmpty || line.length > 32) return null;
    if (_pageNumberSuffixRe.hasMatch(line)) return null;
    if (_badEndingRe.hasMatch(line)) return null;
    final match = _numberedFallbackRe.firstMatch(line);
    if (match == null) return null;
    final title = _cleanTitle(line);
    return title.isEmpty ? null : title;
  }

  static String _normalizeLine(String raw) {
    var line = raw.trim();
    if (line.startsWith('\uFEFF')) line = line.substring(1).trim();
    return line;
  }

  static String _cleanTitle(String value) {
    return value.replaceAll(_whitespaceRe, ' ').trim();
  }
}

class _HeadingCandidate {
  const _HeadingCandidate({
    required this.offset,
    required this.title,
    required this.level,
  });

  final int offset;
  final String title;
  final int level;
}

class _MatchedHeading {
  const _MatchedHeading(this.title, this.level);

  final String title;
  final int level;
}
