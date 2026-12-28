import 'package:file_picker/file_picker.dart';

import 'book_importer.dart';

/// 使用系统文件选择器（Android SAF，无需存储权限）挑选本地书籍
Future<List<PickedLocalFile>> pickBookFiles() async {
  final files = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: const ['txt', 'epub', 'pdf'],
  );
  final picked = <PickedLocalFile>[];
  for (final file in files) {
    final path = file.path;
    if (path == null) continue;
    final size = file.lengthSync() ?? (await file.length()) ?? 0;
    picked.add(PickedLocalFile(path: path, name: file.name, size: size));
  }
  return picked;
}
