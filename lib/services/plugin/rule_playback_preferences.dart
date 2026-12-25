import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/plugins/plugins.dart' show pluginNameKey;
import 'package:kazumi/services/storage/storage.dart';

/// 用户为某部番剧明确选择过的播放结果。
///
/// 结果地址 `src` 由规则自己的站点定义，所以它必须和规则一起保存：
/// 同一部番切换到另一条规则后，不能拿旧规则的地址去查询新规则。
class RememberedPlayback {
  const RememberedPlayback({
    required this.ruleName,
    required this.resultName,
    required this.src,
  });

  final String ruleName;
  final String resultName;
  final String src;

  SearchItem toSearchItem() => SearchItem(name: resultName, src: src);

  Map<String, Object?> toJson() => <String, Object?>{
    'rule': ruleName,
    'name': resultName,
    'src': src,
  };

  static RememberedPlayback? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final rule = raw['rule'];
    final name = raw['name'];
    final src = raw['src'];
    if (rule is! String || name is! String || src is! String) return null;
    final trimmedRule = rule.trim();
    final trimmedName = name.trim();
    if (trimmedRule.isEmpty || trimmedName.isEmpty || src.isEmpty) return null;
    return RememberedPlayback(
      ruleName: trimmedRule,
      resultName: trimmedName,
      src: src,
    );
  }
}

/// 默认规则与单番剧记忆的持久化边界；生产环境使用 Hive 设置箱。
abstract interface class RulePlaybackPreferencesStorage {
  String readDefaultRuleName();
  Future<void> writeDefaultRuleName(String value);
  String readPlaybackMemory();
  Future<void> writePlaybackMemory(String value);
}

class _GStorageRulePlaybackPreferencesStorage
    implements RulePlaybackPreferencesStorage {
  const _GStorageRulePlaybackPreferencesStorage();

  @override
  String readDefaultRuleName() =>
      GStorage.getSetting(SettingsKeys.defaultRuleName);

  @override
  Future<void> writeDefaultRuleName(String value) =>
      GStorage.putSetting(SettingsKeys.defaultRuleName, value);

  @override
  String readPlaybackMemory() =>
      GStorage.getSetting(SettingsKeys.rulePlaybackMemory);

  @override
  Future<void> writePlaybackMemory(String value) =>
      GStorage.putSetting(SettingsKeys.rulePlaybackMemory, value);
}

/// 播放入口使用的本地偏好：全局默认规则，以及按番剧 ID 记住的播放选择。
///
/// 单番剧记忆优先于全局默认规则；后者只用于还没有记忆的番剧。选择其他
/// 规则也会更新单番剧记忆，所以下次「开始观看」会直接使用上次选过的播放
/// 结果，而不必再次搜索或确认。
abstract final class RulePlaybackPreferences {
  @visibleForTesting
  static RulePlaybackPreferencesStorage storage =
      const _GStorageRulePlaybackPreferencesStorage();

  /// 是否启用默认规则直达与番剧级播放来源记忆。
  ///
  /// 关闭时只忽略已有偏好：不清除默认规则或已记住的选择，也不写入新选择。
  /// 读取入口直接返回 null，因此来源面板也不会显示「已记住」标记。
  static bool get memoryEnabled =>
      GStorage.getSetting(SettingsKeys.rulePlaybackMemoryEnabled);

  static Future<void> setMemoryEnabled(bool value) =>
      GStorage.putSetting(SettingsKeys.rulePlaybackMemoryEnabled, value);

  static String? get defaultRuleName {
    final name = storage.readDefaultRuleName().trim();
    return name.isEmpty ? null : name;
  }

  static Future<void> setDefaultRuleName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      await clearDefaultRuleName();
      return;
    }
    await storage.writeDefaultRuleName(trimmed);
  }

  static Future<void> clearDefaultRuleName() =>
      storage.writeDefaultRuleName('');

  static RememberedPlayback? rememberedPlayback(int bangumiId) {
    if (!memoryEnabled || bangumiId <= 0) return null;
    return _decodeMemory(storage.readPlaybackMemory())[bangumiId];
  }

  /// 在成功取得目标规则的播放列表后调用。
  static Future<void> rememberPlayback(
    int bangumiId, {
    required String ruleName,
    required SearchItem result,
  }) async {
    if (!memoryEnabled) return;
    final trimmedRule = ruleName.trim();
    final trimmedName = result.name.trim();
    if (bangumiId <= 0 ||
        trimmedRule.isEmpty ||
        trimmedName.isEmpty ||
        result.src.isEmpty) {
      return;
    }
    final entries = _decodeMemory(storage.readPlaybackMemory());
    entries[bangumiId] = RememberedPlayback(
      ruleName: trimmedRule,
      resultName: trimmedName,
      src: result.src,
    );
    await _writeMemory(entries);
  }

  static Future<void> forgetPlayback(int bangumiId) async {
    final entries = _decodeMemory(storage.readPlaybackMemory());
    if (entries.remove(bangumiId) != null) {
      await _writeMemory(entries);
    }
  }

  /// 规则改名后迁移相关记忆，避免改名把用户的偏好悄悄清空。
  static Future<void> renameRuleReferences(
    String oldName,
    String newName,
  ) async {
    final oldKey = pluginNameKey(oldName.trim());
    final trimmedNew = newName.trim();
    if (oldKey.isEmpty || trimmedNew.isEmpty) return;
    if (oldKey == pluginNameKey(trimmedNew)) return;

    var changed = false;
    final defaultName = defaultRuleName;
    if (defaultName != null && pluginNameKey(defaultName) == oldKey) {
      await storage.writeDefaultRuleName(trimmedNew);
      changed = true;
    }

    final entries = _decodeMemory(storage.readPlaybackMemory());
    for (final entry in entries.entries.toList(growable: false)) {
      final remembered = entry.value;
      if (pluginNameKey(remembered.ruleName) != oldKey) continue;
      entries[entry.key] = RememberedPlayback(
        ruleName: trimmedNew,
        resultName: remembered.resultName,
        src: remembered.src,
      );
      changed = true;
    }
    if (changed) await _writeMemory(entries);
  }

  /// 删除规则时清理默认项与孤立记忆。
  static Future<void> removeRuleReferences(Iterable<String> ruleNames) async {
    final removedKeys = <String>{
      for (final name in ruleNames)
        if (pluginNameKey(name.trim()).isNotEmpty) pluginNameKey(name.trim()),
    };
    if (removedKeys.isEmpty) return;

    final defaultName = defaultRuleName;
    if (defaultName != null &&
        removedKeys.contains(pluginNameKey(defaultName))) {
      await clearDefaultRuleName();
    }

    final entries = _decodeMemory(storage.readPlaybackMemory());
    final before = entries.length;
    entries.removeWhere(
      (_, remembered) =>
          removedKeys.contains(pluginNameKey(remembered.ruleName)),
    );
    if (entries.length != before) await _writeMemory(entries);
  }

  static Map<int, RememberedPlayback> _decodeMemory(String raw) {
    if (raw.trim().isEmpty) return <int, RememberedPlayback>{};
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return <int, RememberedPlayback>{};
    }
    if (decoded is! Map) return <int, RememberedPlayback>{};

    final entries = <int, RememberedPlayback>{};
    for (final entry in decoded.entries) {
      final bangumiId = int.tryParse(entry.key.toString());
      final remembered = RememberedPlayback.tryParse(entry.value);
      if (bangumiId == null || bangumiId <= 0 || remembered == null) continue;
      entries[bangumiId] = remembered;
    }
    return entries;
  }

  static Future<void> _writeMemory(Map<int, RememberedPlayback> entries) {
    final sortedKeys = entries.keys.toList()..sort();
    final encoded = jsonEncode(<String, Object?>{
      for (final id in sortedKeys) '$id': entries[id]!.toJson(),
    });
    return storage.writePlaybackMemory(encoded);
  }
}
