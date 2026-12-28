import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/app_theme.dart';
import 'data/book_repository.dart';
import 'features/bookshelf/bookshelf_page.dart';
import 'state/settings_controller.dart';
import 'state/shelf_controller.dart';

class EbookReaderApp extends StatelessWidget {
  const EbookReaderApp({
    super.key,
    required this.repository,
    required this.settingsController,
    required this.shelfController,
  });

  final BookRepository repository;
  final SettingsController settingsController;
  final ShelfController shelfController;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<BookRepository>.value(value: repository),
        ChangeNotifierProvider<SettingsController>.value(value: settingsController),
        ChangeNotifierProvider<ShelfController>.value(value: shelfController),
      ],
      child: MaterialApp(
        title: '本地阅读器',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        home: const BookshelfPage(),
      ),
    );
  }
}
