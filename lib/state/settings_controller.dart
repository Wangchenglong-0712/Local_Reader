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

  /// 立即更新并持久化设置（用于离散操作：滑块、按钮、主题等）
  Future<void> update(ReaderSettings next) async {
    if (next == _settings) return;
    _settings = next;
    notifyListeners();
    await _persist();
  }

  /// 仅更新内存状态并通知界面刷新，不立即写库。
  ///
  /// 用于捏合缩放这类高频连续变化，结束时调用 [commit] 统一持久化。
  void preview(ReaderSettings next) {
    if (next == _settings) return;
    _settings = next;
    notifyListeners();
  }

  /// 将当前设置持久化（与 [preview] 配套使用）
  Future<void> commit() => _persist();

  Future<void> _persist() async {
    await _repository.setSetting(storageKey, jsonEncode(_settings.toJson()));
  }
}
