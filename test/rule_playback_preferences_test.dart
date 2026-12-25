import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/services/plugin/rule_playback_preferences.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:logger/logger.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _TestPaths extends PathProviderPlatform {
  _TestPaths(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

void main() {
  late Directory directory;
  late PathProviderPlatform originalPaths;

  setUpAll(() async {
    Logger.level = Level.off;
    directory = await Directory.systemTemp.createTemp(
      'kazumi_rule_playback_prefs_',
    );
    originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
  });

  setUp(() async {
    await GStorage.putSetting(SettingsKeys.defaultRuleName, '');
    await GStorage.putSetting(SettingsKeys.rulePlaybackMemory, '');
    await GStorage.putSetting(SettingsKeys.rulePlaybackMemoryEnabled, true);
  });

  tearDownAll(() async {
    await Hive.close();
    PathProviderPlatform.instance = originalPaths;
    expect(
      directory.absolute.path.startsWith(Directory.systemTemp.absolute.path),
      isTrue,
    );
    await directory.delete(recursive: true);
  });

  group('default rule', () {
    test('is unset by default and persists a trimmed name', () async {
      expect(RulePlaybackPreferences.defaultRuleName, isNull);

      await RulePlaybackPreferences.setDefaultRuleName('  Lanerc-app  ');

      expect(RulePlaybackPreferences.defaultRuleName, 'Lanerc-app');
      expect(GStorage.getSetting(SettingsKeys.defaultRuleName), 'Lanerc-app');
    });

    test('setting another rule replaces the previous default', () async {
      await RulePlaybackPreferences.setDefaultRuleName('Lanerc-app');
      await RulePlaybackPreferences.setDefaultRuleName('Mikan');

      expect(RulePlaybackPreferences.defaultRuleName, 'Mikan');
    });

    test('clearing or writing an empty name removes the default', () async {
      await RulePlaybackPreferences.setDefaultRuleName('Lanerc-app');
      await RulePlaybackPreferences.clearDefaultRuleName();
      expect(RulePlaybackPreferences.defaultRuleName, isNull);

      await RulePlaybackPreferences.setDefaultRuleName('Lanerc-app');
      await RulePlaybackPreferences.setDefaultRuleName('   ');
      expect(RulePlaybackPreferences.defaultRuleName, isNull);
    });
  });

  group('remembered playback', () {
    test('persists the rule, result name and src for one bangumi', () async {
      await RulePlaybackPreferences.rememberPlayback(
        123,
        ruleName: ' Lanerc-app ',
        result: SearchItem(
          name: ' 魔女之旅 ',
          src: 'https://example.com/subject/42',
        ),
      );

      final remembered = RulePlaybackPreferences.rememberedPlayback(123);
      expect(remembered, isNotNull);
      expect(remembered!.ruleName, 'Lanerc-app');
      expect(remembered.resultName, '魔女之旅');
      expect(remembered.src, 'https://example.com/subject/42');
      expect(remembered.toSearchItem().name, '魔女之旅');
      expect(remembered.toSearchItem().src, 'https://example.com/subject/42');
    });

    test('a new explicit choice overwrites the old one', () async {
      await RulePlaybackPreferences.rememberPlayback(
        123,
        ruleName: 'Lanerc-app',
        result: SearchItem(name: '旧条目', src: 'https://old.example/1'),
      );
      await RulePlaybackPreferences.rememberPlayback(
        123,
        ruleName: 'Mikan',
        result: SearchItem(name: '新条目', src: 'https://new.example/2'),
      );

      final remembered = RulePlaybackPreferences.rememberedPlayback(123)!;
      expect(remembered.ruleName, 'Mikan');
      expect(remembered.resultName, '新条目');
      expect(remembered.src, 'https://new.example/2');
    });

    test('memories are isolated by bangumi id and can be forgotten', () async {
      await RulePlaybackPreferences.rememberPlayback(
        1,
        ruleName: 'Lanerc-app',
        result: SearchItem(name: 'A', src: 'https://a.example/1'),
      );
      await RulePlaybackPreferences.rememberPlayback(
        2,
        ruleName: 'Lanerc-app',
        result: SearchItem(name: 'B', src: 'https://a.example/2'),
      );

      expect(RulePlaybackPreferences.rememberedPlayback(1)!.resultName, 'A');
      expect(RulePlaybackPreferences.rememberedPlayback(2)!.resultName, 'B');

      await RulePlaybackPreferences.forgetPlayback(1);
      expect(RulePlaybackPreferences.rememberedPlayback(1), isNull);
      expect(RulePlaybackPreferences.rememberedPlayback(2)!.resultName, 'B');
    });

    test('invalid ids, results, and corrupt storage are ignored', () async {
      await RulePlaybackPreferences.rememberPlayback(
        0,
        ruleName: 'Lanerc-app',
        result: SearchItem(name: 'A', src: 'https://a.example/1'),
      );
      await RulePlaybackPreferences.rememberPlayback(
        1,
        ruleName: '',
        result: SearchItem(name: 'A', src: 'https://a.example/1'),
      );
      await RulePlaybackPreferences.rememberPlayback(
        1,
        ruleName: 'Lanerc-app',
        result: SearchItem(name: '', src: 'https://a.example/1'),
      );
      expect(RulePlaybackPreferences.rememberedPlayback(1), isNull);

      await GStorage.putSetting(SettingsKeys.rulePlaybackMemory, '{broken');
      expect(RulePlaybackPreferences.rememberedPlayback(1), isNull);

      await GStorage.putSetting(
        SettingsKeys.rulePlaybackMemory,
        jsonEncode({
          '7': {
            'rule': 'Lanerc-app',
            'name': '缓存番剧',
            'src': 'https://a.example/7',
          },
          '8': {'rule': '', 'name': 'missing rule', 'src': 'x'},
          'bad-id': {
            'rule': 'Lanerc-app',
            'name': 'ignored',
            'src': 'https://a.example/ignored',
          },
        }),
      );
      expect(RulePlaybackPreferences.rememberedPlayback(7)!.resultName, '缓存番剧');
      expect(RulePlaybackPreferences.rememberedPlayback(8), isNull);
    });
  });

  group('memory switch', () {
    test('is enabled by default', () {
      expect(SettingsKeys.rulePlaybackMemoryEnabled.defaultValue, isTrue);
    });

    test(
      'off ignores reads and writes without clearing saved preferences',
      () async {
        await RulePlaybackPreferences.setDefaultRuleName('Lanerc-app');
        await RulePlaybackPreferences.rememberPlayback(
          123,
          ruleName: 'Lanerc-app',
          result: SearchItem(name: '已保存条目', src: 'https://old.example/1'),
        );
        final storedBefore = GStorage.getSetting(
          SettingsKeys.rulePlaybackMemory,
        );

        await RulePlaybackPreferences.setMemoryEnabled(false);

        expect(RulePlaybackPreferences.memoryEnabled, isFalse);
        expect(RulePlaybackPreferences.defaultRuleName, 'Lanerc-app');
        expect(RulePlaybackPreferences.rememberedPlayback(123), isNull);
        await RulePlaybackPreferences.rememberPlayback(
          123,
          ruleName: 'Mikan',
          result: SearchItem(name: '关闭期间的选择', src: 'https://new.example/2'),
        );
        expect(
          GStorage.getSetting(SettingsKeys.rulePlaybackMemory),
          storedBefore,
        );

        await RulePlaybackPreferences.setMemoryEnabled(true);

        final remembered = RulePlaybackPreferences.rememberedPlayback(123)!;
        expect(remembered.ruleName, 'Lanerc-app');
        expect(remembered.resultName, '已保存条目');
        expect(remembered.src, 'https://old.example/1');
      },
    );

    test('rule cleanup still removes references while memory is off', () async {
      await RulePlaybackPreferences.setDefaultRuleName('Lanerc-app');
      await RulePlaybackPreferences.rememberPlayback(
        123,
        ruleName: 'Lanerc-app',
        result: SearchItem(name: 'A', src: 'https://old.example/1'),
      );
      await RulePlaybackPreferences.setMemoryEnabled(false);

      await RulePlaybackPreferences.removeRuleReferences({'Lanerc-app'});
      await RulePlaybackPreferences.setMemoryEnabled(true);

      expect(RulePlaybackPreferences.defaultRuleName, isNull);
      expect(RulePlaybackPreferences.rememberedPlayback(123), isNull);
    });
  });

  group('rule lifecycle cleanup', () {
    test('removing a rule clears its default and only its memories', () async {
      await RulePlaybackPreferences.setDefaultRuleName('Lanerc-app');
      await RulePlaybackPreferences.rememberPlayback(
        1,
        ruleName: 'lanerc-APP',
        result: SearchItem(name: 'A', src: 'https://a.example/1'),
      );
      await RulePlaybackPreferences.rememberPlayback(
        2,
        ruleName: 'Mikan',
        result: SearchItem(name: 'B', src: 'https://b.example/2'),
      );

      await RulePlaybackPreferences.removeRuleReferences({'Lanerc-app'});

      expect(RulePlaybackPreferences.defaultRuleName, isNull);
      expect(RulePlaybackPreferences.rememberedPlayback(1), isNull);
      expect(RulePlaybackPreferences.rememberedPlayback(2)!.ruleName, 'Mikan');

      await RulePlaybackPreferences.setDefaultRuleName('Mikan');
      await RulePlaybackPreferences.removeRuleReferences({'Other'});
      expect(RulePlaybackPreferences.defaultRuleName, 'Mikan');
    });

    test('renaming a rule migrates its default and memories', () async {
      await RulePlaybackPreferences.setDefaultRuleName('OldRule');
      await RulePlaybackPreferences.rememberPlayback(
        10,
        ruleName: 'oldrule',
        result: SearchItem(name: 'A', src: 'https://a.example/10'),
      );

      await RulePlaybackPreferences.renameRuleReferences('OldRule', 'NewRule');

      expect(RulePlaybackPreferences.defaultRuleName, 'NewRule');
      final remembered = RulePlaybackPreferences.rememberedPlayback(10)!;
      expect(remembered.ruleName, 'NewRule');
      expect(remembered.resultName, 'A');
    });
  });
}
