import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'data/app_database.dart';
import 'data/book_importer.dart';
import 'data/book_repository.dart';
import 'data/file_picker_adapter.dart';
import 'state/settings_controller.dart';
import 'state/shelf_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final documentsDir = await getApplicationDocumentsDirectory();
  final booksDir = Directory(p.join(documentsDir.path, 'books'));
  await booksDir.create(recursive: true);

  final database = await AppDatabase.open();
  final repository = BookRepository(database, booksDirectory: booksDir.path);
  final settingsController = await SettingsController.load(repository);
  final shelfController = ShelfController(
    repository: repository,
    importer: BookImporter(repository: repository),
    picker: pickBookFiles,
  );
  unawaited(shelfController.load());

  runApp(
    EbookReaderApp(
      repository: repository,
      settingsController: settingsController,
      shelfController: shelfController,
    ),
  );
}
