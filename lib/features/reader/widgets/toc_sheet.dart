import 'package:material_ui/material_ui.dart';

import '../toc/toc_models.dart';

/// 章节导航面板：展示解析出的层级目录，点击可跳转。
class TocSheet extends StatelessWidget {
  const TocSheet({
    super.key,
    required this.loading,
    this.toc,
    this.error,
  });

  final bool loading;
  final BookToc? toc;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.of(context).size.height * 0.72;
    final entries = toc?.entries ?? const <TocEntry>[];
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
                      '目录',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 8),
                    if (!loading && entries.isNotEmpty)
                      Text(
                        '${entries.length}',
                        style: const TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    const Spacer(),
                    if (!loading && entries.isNotEmpty)
                      Text(
                        '点击章节跳转',
                        style: const TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              _buildBody(entries),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(List<TocEntry> entries) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(height: 12),
            Text(
              '正在解析目录…',
              style: TextStyle(fontSize: 13, color: Colors.black54),
            ),
          ],
        ),
      );
    }
    final errorText = error;
    if (errorText != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              errorText,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Colors.black54),
            ),
            if (toc?.notice != null) ...[
              const SizedBox(height: 8),
              Text(
                toc!.notice!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.black45),
              ),
            ],
          ],
        ),
      );
    }
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
        child: Text(
          toc?.notice ?? '未找到可用目录章节',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, color: Colors.black54),
        ),
      );
    }
    return Flexible(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (toc?.notice != null)
            Container(
              width: double.infinity,
              color: const Color(0xFFF7F4EE),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Text(
                toc!.notice!,
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: entries.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final entry = entries[index];
                final indent = 20.0 + entry.level.clamp(0, 5) * 16.0;
                final percent = entry.percent;
                final canJump = entry.canJump;
                return InkWell(
                  key: Key('toc-entry-$index'),
                  onTap: canJump ? () => Navigator.of(context).pop(entry) : null,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(indent, 13, 20, 13),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: entry.level == 0 ? 14.5 : 13.5,
                              fontWeight:
                                  entry.level == 0 ? FontWeight.w600 : FontWeight.w400,
                              color: canJump ? Colors.black87 : Colors.black45,
                            ),
                          ),
                        ),
                        if (percent != null) ...[
                          const SizedBox(width: 12),
                          Text(
                            '${(percent.clamp(0.0, 1.0) * 100).toStringAsFixed(0)}%',
                            style: const TextStyle(fontSize: 12, color: Colors.black45),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
