import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/book_repository.dart';
import '../../data/models/book.dart';
import '../../state/shelf_controller.dart';
import '../reader/reader_page.dart';

class BookshelfPage extends StatefulWidget {
  const BookshelfPage({super.key});

  @override
  State<BookshelfPage> createState() => _BookshelfPageState();
}

class _BookshelfPageState extends State<BookshelfPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<ShelfController>().load();
    });
  }

  Future<void> _import() async {
    final controller = context.read<ShelfController>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final summary = await controller.importBooks();
      if (!mounted || summary == null) return;
      if (summary.importedCount > 0) {
        messenger.showSnackBar(
          SnackBar(content: Text('已导入 ${summary.importedCount} 本书')),
        );
      }
      if (summary.hasErrors) {
        messenger.showSnackBar(SnackBar(content: Text(summary.errors.first)));
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('导入失败：$e')));
    }
  }

  Future<void> _open(ShelfEntry entry) async {
    final controller = context.read<ShelfController>();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ReaderPage(book: entry.book)),
    );
    if (mounted) {
      await controller.load();
    }
  }

  Future<void> _confirmDelete(Book book) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除书籍'),
        content: Text('将同时删除本地文件和阅读记录，确定删除《${book.title}》吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await context.read<ShelfController>().deleteBook(book);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ShelfController>(
      builder: (context, shelf, _) {
        final entries = shelf.entries;
        return Scaffold(
          appBar: AppBar(
            title: const Text('书架'),
            actions: [
              IconButton(
                key: const Key('shelf-import-button'),
                tooltip: '导入书籍',
                icon: const Icon(Icons.add),
                onPressed: shelf.importing ? null : _import,
              ),
            ],
          ),
          body: _buildBody(shelf),
          floatingActionButton: entries.isEmpty
              ? null
              : FloatingActionButton.extended(
                  onPressed: shelf.importing ? null : _import,
                  icon: shelf.importing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.add),
                  label: Text(shelf.importing ? '导入中…' : '导入'),
                ),
        );
      },
    );
  }

  Widget _buildBody(ShelfController shelf) {
    if (shelf.loading && shelf.entries.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (shelf.entries.isEmpty) {
      return _EmptyShelf(onImport: shelf.importing ? null : _import);
    }
    return RefreshIndicator(
      onRefresh: shelf.load,
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
          childAspectRatio: 0.62,
        ),
        itemCount: shelf.entries.length,
        itemBuilder: (context, index) {
          final entry = shelf.entries[index];
          return _BookCard(
            key: ValueKey('book-card-${entry.book.id ?? index}'),
            entry: entry,
            onTap: () => _open(entry),
            onDelete: () => _confirmDelete(entry.book),
          );
        },
      ),
    );
  }
}

class _EmptyShelf extends StatelessWidget {
  const _EmptyShelf({required this.onImport});

  final VoidCallback? onImport;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.menu_book_outlined, size: 64, color: colorScheme.outline),
            const SizedBox(height: 16),
            Text(
              '书架还是空的',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '导入本地的 TXT、EPUB 或 PDF 文件开始阅读',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              key: const Key('shelf-empty-import-button'),
              onPressed: onImport,
              icon: const Icon(Icons.add),
              label: const Text('导入书籍'),
            ),
          ],
        ),
      ),
    );
  }
}

class _BookCard extends StatelessWidget {
  const _BookCard({
    super.key,
    required this.entry,
    required this.onTap,
    required this.onDelete,
  });

  final ShelfEntry entry;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  Color _coverColor(BookFormat format) {
    switch (format) {
      case BookFormat.txt:
        return const Color(0xFF3E6B5A);
      case BookFormat.epub:
        return const Color(0xFF3F5D8A);
      case BookFormat.pdf:
        return const Color(0xFF9A5B3F);
    }
  }

  @override
  Widget build(BuildContext context) {
    final book = entry.book;
    final colorScheme = Theme.of(context).colorScheme;
    final percent = entry.percent;

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      elevation: 0.5,
      child: InkWell(
        onTap: onTap,
        onLongPress: onDelete,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Container(
                color: _coverColor(book.format),
                padding: const EdgeInsets.all(12),
                child: Stack(
                  children: [
                    Align(
                      alignment: Alignment.topRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          book.format.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    Center(
                      child: Text(
                        book.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          book.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 26,
                        height: 26,
                        child: PopupMenuButton<String>(
                          padding: EdgeInsets.zero,
                          iconSize: 18,
                          tooltip: '更多操作',
                          onSelected: (_) => onDelete(),
                          itemBuilder: (_) => const [
                            PopupMenuItem<String>(
                              value: 'delete',
                              child: Text('删除'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (percent == null)
                    Text(
                      '未开始',
                      style: TextStyle(fontSize: 11, color: colorScheme.outline),
                    )
                  else ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: percent.clamp(0.0, 1.0),
                        minHeight: 3,
                        backgroundColor: colorScheme.surfaceContainerHighest,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '已读 ${(percent.clamp(0.0, 1.0) * 100).round()}%',
                      style: TextStyle(fontSize: 11, color: colorScheme.outline),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
