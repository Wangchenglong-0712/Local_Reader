import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/book_repository.dart';
import '../data/models/reader_settings.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this._repository, this._settings);

  static const String storageKey = 'reader_settings';

  final BookRepository _repository;
  ReaderSettings _settings;

  ReaderSettings get settings => _settings;

  static Future<SettingsController> load(BookRepository repository) async {
    var settings = const ReaderSettings();
    final raw = await repository.getSetting(storageKey);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          settings = ReaderSettings.fromJson(decoded);
        }
      } catch (_) {
        // 损坏的设置数据回退到默认值
      }
    }
    return SettingsController(repository, settings);
  }

  Future<void> update(ReaderSettings next) async {
    if (next == _settings) return;
    _settings = next;
    notifyListeners();
    await _repository.setSetting(storageKey, jsonEncode(next.toJson()));
  }
}
