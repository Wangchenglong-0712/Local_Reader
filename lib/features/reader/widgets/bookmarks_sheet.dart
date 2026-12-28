import 'package:material_ui/material_ui.dart';

import '../../../data/models/bookmark.dart';

class BookmarksSheet extends StatefulWidget {
  const BookmarksSheet({
    super.key,
    required this.bookmarks,
    required this.onDelete,
  });

  final List<Bookmark> bookmarks;
  final Future<void> Function(Bookmark bookmark) onDelete;

  @override
  State<BookmarksSheet> createState() => _BookmarksSheetState();
}

class _BookmarksSheetState extends State<BookmarksSheet> {
  late List<Bookmark> _items;

  @override
  void initState() {
    super.initState();
    _items = List.of(widget.bookmarks);
  }

  Future<void> _remove(Bookmark bookmark) async {
    await widget.onDelete(bookmark);
    if (!mounted) return;
    setState(() {
      _items = _items.where((item) => item != bookmark).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.6;
    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SafeArea(
          top: false,
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Row(
                children: [
                  const Text(
                    '书签',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${_items.length}',
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (_items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Text(
                  '还没有书签，阅读时点击书签按钮添加',
                  style: TextStyle(fontSize: 13, color: Colors.black54),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _items.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final bookmark = _items[index];
                    final percent =
                        (bookmark.percent.clamp(0.0, 1.0) * 100).toStringAsFixed(1);
                    return ListTile(
                      title: Text(
                        bookmark.preview.isEmpty ? '书签 ${index + 1}' : bookmark.preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14),
                      ),
                      subtitle: Text(
                        '$percent%',
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: IconButton(
                        tooltip: '删除书签',
                        icon: const Icon(Icons.delete_outline, size: 20),
                        onPressed: () => _remove(bookmark),
                      ),
                      onTap: () => Navigator.of(context).pop(bookmark),
                    );
                  },
                ),
              ),
          ],
          ),
        ),
      ),
    );
  }
}
