import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/pages/plugin_editor/plugin_view_page.dart';
import 'package:kazumi/plugins/anti_crawler_config.dart';
import 'package:kazumi/plugins/api_rule_config.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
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

  @override
  Future<String?> getTemporaryPath() async => path;

  @override
  Future<String?> getApplicationCachePath() async => path;
}

Plugin _plugin(String name) => Plugin(
  api: '9',
  type: 'anime',
  name: name,
  version: '1.0.0',
  muliSources: true,
  useWebview: true,
  useNativePlayer: true,
  usePost: false,
  useLegacyParser: false,
  adBlocker: false,
  directConnection: false,
  userAgent: '',
  baseUrl: 'https://$name.example',
  searchURL: '',
  searchList: '',
  searchName: '',
  searchResult: '',
  chapterRoads: '',
  chapterResult: '',
  referer: '',
  searchMode: RuleMode.api,
  chapterMode: RuleMode.api,
  searchApiConfig: ApiSearchConfig(),
  chapterApiConfig: ApiChapterConfig(),
  antiCrawlerConfig: AntiCrawlerConfig.empty(),
);

PluginsController _controller(List<Plugin> plugins) {
  final controller = PluginsController(
    catalogLoader: () async => const [],
    pluginLoader: (name) async => throw StateError('unused in this test'),
  );
  controller.pluginList.addAll(plugins);
  return controller;
}

void main() {
  late Directory directory;
  late PathProviderPlatform originalPaths;

  setUpAll(() async {
    Logger.level = Level.off;
    directory = await Directory.systemTemp.createTemp(
      'kazumi_plugin_default_rule_test_',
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
    await directory.delete(recursive: true);
  });

  Future<void> openMenus(WidgetTester tester, List<Plugin> plugins) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: PluginViewPage(controller: _controller(plugins))),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapDefaultAction(WidgetTester tester, String label) async {
    await tester.runAsync(() async {
      await tester.tap(find.text(label));
      await tester.pump();
      await pumpEventQueue();
    });
    await tester.pumpAndSettle();
  }

  testWidgets(
    'default rule can be set, replaced and cleared from the detail pane',
    (tester) async {
      await openMenus(tester, [_plugin('Lanerc-app'), _plugin('Mikan')]);
      Finder row(String name) => find.byWidgetPredicate(
        (widget) => widget is Padding && widget.key == ValueKey(name),
      );
      Finder badgeIn(String name) =>
          find.descendant(of: row(name), matching: find.text('默认'));
      expect(badgeIn('Lanerc-app'), findsNothing);
      expect(badgeIn('Mikan'), findsNothing);

      await tester.tap(row('Lanerc-app'));
      await tester.pumpAndSettle();
      await tapDefaultAction(tester, '设为默认规则');

      expect(RulePlaybackPreferences.defaultRuleName, 'Lanerc-app');
      expect(badgeIn('Lanerc-app'), findsOneWidget);
      expect(badgeIn('Mikan'), findsNothing);

      await tester.tap(row('Mikan'));
      await tester.pumpAndSettle();
      await tapDefaultAction(tester, '设为默认规则');
      expect(RulePlaybackPreferences.defaultRuleName, 'Mikan');
      expect(badgeIn('Lanerc-app'), findsNothing);
      expect(badgeIn('Mikan'), findsOneWidget);

      await tapDefaultAction(tester, '取消默认规则');
      expect(RulePlaybackPreferences.defaultRuleName, isNull);
      expect(badgeIn('Mikan'), findsNothing);
    },
  );

  testWidgets('playback memory switch can be turned off and on', (
    tester,
  ) async {
    await openMenus(tester, [_plugin('Lanerc-app')]);
    expect(find.text('记住播放来源'), findsOneWidget);
    expect(find.textContaining('自动使用上次选择'), findsOneWidget);

    Future<void> tapSwitch() async {
      await tester.runAsync(() async {
        await tester.tap(find.text('记住播放来源'));
        await Hive.box<dynamic>('setting').flush();
        await pumpEventQueue();
      });
      await tester.pumpAndSettle();
    }

    await tapSwitch();
    expect(
      GStorage.getSetting(SettingsKeys.rulePlaybackMemoryEnabled),
      isFalse,
    );
    expect(find.textContaining('关闭后「开始观看」'), findsOneWidget);

    await tapSwitch();
    expect(GStorage.getSetting(SettingsKeys.rulePlaybackMemoryEnabled), isTrue);
    expect(find.textContaining('自动使用上次选择'), findsOneWidget);
  });
}
