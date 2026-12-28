import 'dart:io';

import 'package:path/path.dart' as p;

import 'book_repository.dart';
import 'models/book.dart';

/// 文件选择器返回的本地文件描述
class PickedLocalFile {
  const PickedLocalFile({
    required this.path,
    required this.name,
    required this.size,
  });

  final String path;
  final String name;
  final int size;
}

typedef BookFilePicker = Future<List<PickedLocalFile>> Function();

class ImportSummary {
  const ImportSummary({required this.importedCount, required this.errors});

  final int importedCount;
  final List<String> errors;

  bool get hasErrors => errors.isNotEmpty;
}

class BookImporter {
  BookImporter({required this.repository});

  final BookRepository repository;

  Future<ImportSummary> importFiles(
    List<PickedLocalFile> files, {
    DateTime Function()? now,
  }) async {
    final clock = now ?? DateTime.now;
    var imported = 0;
    final errors = <String>[];

    for (final picked in files) {
      try {
        final source = File(picked.path);
        if (!await source.exists()) {
          errors.add('文件不存在：${picked.name}');
          continue;
        }
        final ext = p.extension(picked.name).replaceFirst('.', '').toLowerCase();
        final format = BookFormat.fromExtension(ext);
        if (format == null) {
          errors.add('不支持的文件格式：${picked.name}');
          continue;
        }
        final baseName = p.basenameWithoutExtension(picked.name).trim();
        final title = baseName.isEmpty ? '未命名' : baseName;
        final targetName = await _uniqueFileName(title, format.extension);
        final target = File(p.join(repository.booksDirectory, targetName));
        await target.parent.create(recursive: true);
        await source.copy(target.path);
        final size = await target.length();
        await repository.addBook(
          Book(
            title: title,
            format: format,
            fileName: targetName,
            fileSize: size,
            addedAt: clock().millisecondsSinceEpoch,
          ),
        );
        imported++;
      } catch (e) {
        errors.add('导入失败：${picked.name}（$e）');
      }
    }

    return ImportSummary(importedCount: imported, errors: errors);
  }

  Future<String> _uniqueFileName(String base, String ext) async {
    var safeBase = base.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    if (safeBase.length > 60) {
      safeBase = safeBase.substring(0, 60);
    }
    var candidate = '$safeBase.$ext';
    var index = 1;
    while (await File(p.join(repository.booksDirectory, candidate)).exists()) {
      candidate = '${safeBase}_$index.$ext';
      index++;
    }
    return candidate;
  }

  Future<void> deleteBookFile(Book book) async {
    final file = repository.fileOf(book);
    if (await file.exists()) {
      await file.delete();
    }
  }
}
