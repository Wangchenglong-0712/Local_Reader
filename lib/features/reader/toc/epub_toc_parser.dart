import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'toc_models.dart';

/// 从 EPUB 压缩包中解析目录（优先 EPUB3 nav，其次 EPUB2 NCX）。
///
/// 返回条目的 [TocEntry.href] 为相对 OPF 所在目录的章节路径（可带 #anchor），
/// 与 epub.js 的 spine/navigation href 约定一致。
class EpubTocParser {
  EpubTocParser._();

  static BookToc parseBytes(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final files = <String, ArchiveFile>{};
      final lowerNames = <String, String>{};
      for (final file in archive.files) {
        if (!file.isFile) continue;
        final normalized = _normalizePath(file.name);
        if (normalized.isEmpty) continue;
        files[normalized] = file;
        lowerNames.putIfAbsent(normalized.toLowerCase(), () => normalized);
      }
      if (files.isEmpty) {
        return const BookToc(error: 'EPUB 文件为空或已损坏');
      }

      Uint8List? readFile(String path) {
        var file = files[path];
        file ??= files[lowerNames[path.toLowerCase()]];
        if (file == null) return null;
        try {
          return file.content;
        } catch (_) {
          return null;
        }
      }

      // 1. 定位 OPF
      String? opfPath;
      final containerBytes = readFile('META-INF/container.xml');
      if (containerBytes != null) {
        final doc = _tryParseXml(_decodeText(containerBytes));
        if (doc != null) {
          for (final el in _descendants(doc)) {
            if (el.name.local != 'rootfile') continue;
            final fullPath = _attr(el, 'full-path');
            if (fullPath != null && fullPath.trim().isNotEmpty) {
              opfPath = _normalizePath(fullPath);
              break;
            }
          }
        }
      }
      opfPath ??= _fallbackOpfPath(files, lowerNames);
      if (opfPath == null) {
        return const BookToc(error: '未找到 EPUB 的 OPF 包文件');
      }
      final opfBytes = readFile(opfPath);
      if (opfBytes == null) {
        return const BookToc(error: '无法读取 EPUB 的 OPF 包文件');
      }
      final opfDoc = _tryParseXml(_decodeText(opfBytes));
      if (opfDoc == null) {
        return const BookToc(error: 'EPUB 包文件解析失败');
      }
      final opfDir = _dirName(opfPath);

      final manifest = <String, _ManifestItem>{};
      String? spineTocId;
      for (final el in _descendants(opfDoc)) {
        final local = el.name.local;
        if (local == 'item') {
          final id = _attr(el, 'id');
          final href = _attr(el, 'href');
          if (id == null || href == null || href.trim().isEmpty) continue;
          manifest[id] = _ManifestItem(
            id: id,
            path: _resolveRelative(opfPath, href),
            href: href,
            mediaType: _attr(el, 'media-type') ?? '',
            properties: _attr(el, 'properties') ?? '',
          );
        } else if (local == 'spine') {
          spineTocId ??= _attr(el, 'toc');
        }
      }

      // 2. 优先解析 EPUB3 nav 文档
      _ManifestItem? navItem;
      for (final item in manifest.values) {
        final props = item.properties.split(RegExp(r'\s+'));
        if (props.contains('nav')) {
          navItem = item;
          break;
        }
      }
      navItem ??= _guessNavItem(manifest);
      if (navItem != null) {
        final navBytes = readFile(navItem.path);
        if (navBytes != null) {
          final navDoc = _tryParseXml(_decodeText(navBytes));
          if (navDoc != null) {
            final entries = _parseNav(navDoc, navItem.path, opfDir);
            if (entries.isNotEmpty) return BookToc(entries: entries);
          }
        }
      }

      // 3. 回退到 EPUB2 NCX
      _ManifestItem? ncxItem;
      if (spineTocId != null) {
        final byId = manifest[spineTocId];
        if (byId != null) ncxItem = byId;
      }
      ncxItem ??= _firstWhereOrNull(
        manifest.values,
        (item) => item.mediaType.toLowerCase() == 'application/x-dtbncx+xml',
      );
      if (ncxItem == null) {
        for (final entry in files.entries) {
          if (entry.key.toLowerCase().endsWith('.ncx')) {
            ncxItem = _ManifestItem(
              id: '',
              path: entry.key,
              href: '',
              mediaType: 'application/x-dtbncx+xml',
              properties: '',
            );
            break;
          }
        }
      }
      if (ncxItem != null) {
        final ncxBytes = readFile(ncxItem.path);
        if (ncxBytes != null) {
          final ncxDoc = _tryParseXml(_decodeText(ncxBytes));
          if (ncxDoc != null) {
            final entries = _parseNcx(ncxDoc, ncxItem.path, opfDir);
            if (entries.isNotEmpty) return BookToc(entries: entries);
          }
        }
      }
      return const BookToc(notice: '未在该 EPUB 中找到可用目录');
    } catch (_) {
      return const BookToc(error: 'EPUB 目录解析失败');
    }
  }

  static List<TocEntry> _parseNav(XmlDocument doc, String navPath, String opfDir) {
    final navs = _descendants(doc).where((el) => el.name.local == 'nav').toList();
    if (navs.isEmpty) return const [];
    XmlElement? tocNav;
    for (final nav in navs) {
      final type = _attrLocal(nav, 'type') ?? '';
      if (type.split(RegExp(r'\s+')).contains('toc')) {
        tocNav = nav;
        break;
      }
    }
    tocNav ??= navs.first;
    XmlElement? ol;
    for (final el in _descendants(tocNav)) {
      if (el.name.local == 'ol') {
        ol = el;
        break;
      }
    }
    if (ol == null) return const [];

    final entries = <TocEntry>[];

    void walkList(XmlElement list, int level, int depth) {
      if (depth > 12 || entries.length >= 5000) return;
      for (final li in list.childElements.where((e) => e.name.local == 'li')) {
        String label = '';
        String? hrefRaw;
        XmlElement? anchor;
        for (final child in li.childElements) {
          final local = child.name.local;
          if (local == 'a' && anchor == null) {
            anchor = child;
          } else if (local == 'span' && label.isEmpty) {
            label = child.innerText.trim();
          }
        }
        if (anchor != null) {
          label = anchor.innerText.trim();
          hrefRaw = _attr(anchor, 'href');
        }
        final title = _cleanLabel(label);
        if (title.isNotEmpty) {
          entries.add(
            TocEntry(
              title: title,
              level: level,
              href: hrefRaw == null ? null : _toHref(hrefRaw, navPath, opfDir),
            ),
          );
        }
        for (final child in li.childElements.where((e) => e.name.local == 'ol')) {
          walkList(child, level + 1, depth + 1);
        }
      }
    }

    walkList(ol, 0, 0);
    return entries;
  }

  static List<TocEntry> _parseNcx(XmlDocument doc, String ncxPath, String opfDir) {
    XmlElement? navMap;
    for (final el in _descendants(doc)) {
      if (el.name.local == 'navMap') {
        navMap = el;
        break;
      }
    }
    if (navMap == null) return const [];

    final entries = <TocEntry>[];

    void walk(XmlElement parent, int level, int depth) {
      if (depth > 12 || entries.length >= 5000) return;
      for (final navPoint in parent.childElements.where((e) => e.name.local == 'navPoint')) {
        String label = '';
        String? src;
        for (final child in navPoint.childElements) {
          if (child.name.local == 'navLabel' && label.isEmpty) {
            final textEl = _descendants(child).where((e) => e.name.local == 'text');
            if (textEl.isNotEmpty) {
              label = textEl.first.innerText.trim();
            } else {
              label = child.innerText.trim();
            }
          } else if (child.name.local == 'content' && src == null) {
            src = _attr(child, 'src');
          }
        }
        final title = _cleanLabel(label);
        if (title.isNotEmpty) {
          entries.add(
            TocEntry(
              title: title,
              level: level,
              href: src == null ? null : _toHref(src, ncxPath, opfDir),
            ),
          );
        }
        walk(navPoint, level + 1, depth + 1);
      }
    }

    walk(navMap, 0, 0);
    return entries;
  }

  static String? _toHref(String rawHref, String sourceFilePath, String opfDir) {
    final href = rawHref.trim();
    if (href.isEmpty) return null;
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(href)) {
      // 外链（http: / mailto: 等）不作为书内章节
      return null;
    }
    final hashIndex = href.indexOf('#');
    final pathPart = hashIndex == -1 ? href : href.substring(0, hashIndex);
    final fragment = hashIndex == -1 ? null : href.substring(hashIndex + 1);
    final pathWithoutQuery = pathPart.split('?').first;
    String rootPath;
    if (pathWithoutQuery.isEmpty) {
      rootPath = _normalizePath(sourceFilePath);
    } else {
      rootPath = _resolveRelative(sourceFilePath, pathWithoutQuery);
    }
    var relative = _relativeTo(opfDir, rootPath);
    if (fragment != null && fragment.isNotEmpty) {
      relative = '$relative#$fragment';
    }
    return relative;
  }

  static String _relativeTo(String baseDir, String target) {
    final base = baseDir.isEmpty ? const <String>[] : baseDir.split('/');
    final dest = target.split('/');
    var common = 0;
    while (common < base.length &&
        common < dest.length &&
        base[common] == dest[common]) {
      common++;
    }
    final parts = <String>[
      for (var i = common; i < base.length; i++) '..',
      for (var i = common; i < dest.length; i++) dest[i],
    ];
    return parts.join('/');
  }

  static _ManifestItem? _guessNavItem(Map<String, _ManifestItem> manifest) {
    for (final item in manifest.values) {
      final type = item.mediaType.toLowerCase();
      if (!type.contains('xhtml') && !type.contains('html')) continue;
      final fileName = item.href.split('/').last.toLowerCase();
      if (fileName == 'nav.xhtml' || fileName == 'nav.html' || fileName == 'toc.xhtml') {
        return item;
      }
    }
    return null;
  }

  static String? _fallbackOpfPath(
    Map<String, ArchiveFile> files,
    Map<String, String> lowerNames,
  ) {
    final candidates = <String>[];
    for (final name in files.keys) {
      if (name.toLowerCase().endsWith('.opf')) candidates.add(name);
    }
    if (candidates.isEmpty) return null;
    candidates.sort((a, b) => a.length.compareTo(b.length));
    return candidates.first;
  }

  static String _decodeText(Uint8List bytes) {
    var text = utf8.decode(bytes, allowMalformed: true);
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    return text;
  }

  static XmlDocument? _tryParseXml(String text) {
    try {
      return XmlDocument.parse(text);
    } catch (_) {
      return null;
    }
  }

  static Iterable<XmlElement> _descendants(XmlNode node) sync* {
    for (final child in node.children) {
      if (child is XmlElement) {
        yield child;
        yield* _descendants(child);
      }
    }
  }

  static String? _attr(XmlElement el, String name) {
    for (final attr in el.attributes) {
      if (attr.name.local == name) return attr.value;
    }
    return null;
  }

  static String? _attrLocal(XmlElement el, String localName) {
    for (final attr in el.attributes) {
      if (attr.name.local == localName) return attr.value;
    }
    return null;
  }

  static String _cleanLabel(String value) {
    return value.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _normalizePath(String path) {
    final segments = <String>[];
    for (final part in path.replaceAll('\\', '/').split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (segments.isNotEmpty) segments.removeLast();
        continue;
      }
      segments.add(part);
    }
    return segments.join('/');
  }

  static String _dirName(String path) {
    final index = path.lastIndexOf('/');
    if (index <= 0) return '';
    return path.substring(0, index);
  }

  static String _resolveRelative(String baseFilePath, String relativePath) {
    final dir = _dirName(baseFilePath);
    final combined = dir.isEmpty ? relativePath : '$dir/$relativePath';
    return _normalizePath(combined);
  }

  static T? _firstWhereOrNull<T>(Iterable<T> items, bool Function(T) test) {
    for (final item in items) {
      if (test(item)) return item;
    }
    return null;
  }
}

class _ManifestItem {
  const _ManifestItem({
    required this.id,
    required this.path,
    required this.href,
    required this.mediaType,
    required this.properties,
  });

  final String id;
  final String path;
  final String href;
  final String mediaType;
  final String properties;
}
