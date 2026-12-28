import 'dart:io';

import 'package:ebook_reader/data/app_database.dart';
import 'package:ebook_reader/data/book_repository.dart';
import 'package:ebook_reader/data/models/reader_settings.dart';
import 'package:ebook_reader/state/settings_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase database;
  late BookRepository repository;
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ebook_settings_test');
    database = await AppDatabase.open(factory: databaseFactoryFfi, path: ':memory:');
    repository = BookRepository(database, booksDirectory: tempDir.path);
  });

  tearDown(() async {
    await database.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('默认设置与持久化', () async {
    final controller = await SettingsController.load(repository);
    expect(controller.settings, const ReaderSettings());

    var notified = 0;
    controller.addListener(() => notified++);
    await controller.update(
      const ReaderSettings(fontSize: 24, lineHeight: 2.0, themeId: ReaderThemeId.dark),
    );
    expect(notified, 1);

    final reloaded = await SettingsController.load(repository);
    expect(reloaded.settings.fontSize, 24);
    expect(reloaded.settings.lineHeight, 2.0);
    expect(reloaded.settings.themeId, ReaderThemeId.dark);
  });

  test('重复设置相同值不触发通知', () async {
    final controller = await SettingsController.load(repository);
    var notified = 0;
    controller.addListener(() => notified++);
    await controller.update(const ReaderSettings());
    expect(notified, 0);
  });

  test('损坏的设置数据回退默认值', () async {
    await repository.setSetting(SettingsController.storageKey, '{bad json');
    final controller = await SettingsController.load(repository);
    expect(controller.settings, const ReaderSettings());
  });
}
