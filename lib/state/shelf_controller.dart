import 'package:flutter/foundation.dart';

import '../data/book_importer.dart';
import '../data/book_repository.dart';
import '../data/models/book.dart';

class ShelfController extends ChangeNotifier {
  ShelfController({
    required this.repository,
    required this.importer,
    required this.picker,
  });

  final BookRepository repository;
  final BookImporter importer;
  final BookFilePicker picker;

  List<ShelfEntry> entries = const [];
  bool loading = true;
  bool importing = false;

  Future<void> load() async {
    if (entries.isEmpty) {
      loading = true;
      notifyListeners();
    }
    entries = await repository.listShelf();
    loading = false;
    notifyListeners();
  }

  /// 调起文件选择并导入；用户取消时返回 null
  Future<ImportSummary?> importBooks() async {
    if (importing) return null;
    final picked = await picker();
    if (picked.isEmpty) return null;
    importing = true;
    notifyListeners();
    try {
      final summary = await importer.importFiles(picked);
      entries = await repository.listShelf();
      return summary;
    } finally {
      importing = false;
      notifyListeners();
    }
  }

  Future<void> deleteBook(Book book) async {
    final id = book.id;
    if (id == null) return;
    await repository.deleteBook(id);
    try {
      await importer.deleteBookFile(book);
    } catch (_) {
      // 文件删除失败不影响书架数据
    }
    entries = await repository.listShelf();
    notifyListeners();
  }
}
