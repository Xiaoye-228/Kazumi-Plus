import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/pages/info/info_page.dart';
import 'package:kazumi/pages/info/rule_playback_dialog.dart';
import 'package:kazumi/pages/info/source_sheet.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/plugins/anti_crawler_config.dart';
import 'package:kazumi/plugins/api_rule_config.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/repositories/collect_crud_repository.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart'
    show RuleCancelToken;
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

class _TestInfoController extends InfoController {
  _TestInfoController(super.collectController);

  @override
  Future<void> queryBangumiInfoByID(int id, {String type = 'init'}) async {}

  @override
  Future<void> refreshBangumiInfoByID(int id) async {}
}

class _FakePlugin extends Plugin {
  _FakePlugin(this.fakeName)
    : super(
        api: '9',
        type: 'anime',
        name: fakeName,
        version: '1.0.0',
        muliSources: true,
        useWebview: true,
        useNativePlayer: true,
        usePost: false,
        useLegacyParser: false,
        adBlocker: false,
        directConnection: false,
        userAgent: '',
        baseUrl: 'https://source.example',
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

  final String fakeName;
  List<SearchItem> searchResults = const [];
  List<Road> roads = [
    Road(
      name: 'Main',
      data: ['https://source.example/ep/1', 'https://source.example/ep/2'],
      identifier: ['第1集', '第2集'],
    ),
  ];
  int searchCalls = 0;
  int chapterCalls = 0;
  String? lastRoadSource;
  Object? searchError;

  @override
  Future<PluginSearchResponse> queryBangumi(
    String keyword, {
    bool shouldRethrow = false,
    RuleCancelToken? cancelToken,
  }) async {
    searchCalls++;
    if (searchError != null) throw searchError!;
    return PluginSearchResponse(pluginName: fakeName, data: searchResults);
  }

  @override
  Future<List<Road>> queryChapterRoads(
    String source, {
    RuleCancelToken? cancelToken,
  }) async {
    chapterCalls++;
    lastRoadSource = source;
    return roads;
  }
}

class _MemoryRulePlaybackPreferencesStorage
    implements RulePlaybackPreferencesStorage {
  String _defaultRuleName = '';
  String _memory = '';

  @override
  String readDefaultRuleName() => _defaultRuleName;

  @override
  Future<void> writeDefaultRuleName(String value) async {
    _defaultRuleName = value;
  }

  @override
  String readPlaybackMemory() => _memory;

  @override
  Future<void> writePlaybackMemory(String value) async {
    _memory = value;
  }
}

BangumiItem _item() => BangumiItem(
  id: 123,
  type: 2,
  name: '魔女の旅々',
  nameCn: '魔女之旅',
  summary: '某个地方有一位旅人。',
  airDate: '2020-10-02',
  airWeekday: 5,
  rank: 1,
  images: const {},
  tags: [],
  alias: const [],
  ratingScore: 8.0,
  votes: 100,
  votesCount: List.filled(10, 10),
  info: '',
);

void main() {
  late Directory directory;
  late PathProviderPlatform originalPaths;
  late RulePlaybackPreferencesStorage originalStorage;
  late _MemoryRulePlaybackPreferencesStorage preferences;

  setUpAll(() async {
    Logger.level = Level.off;
    directory = await Directory.systemTemp.createTemp(
      'kazumi_info_rule_playback_test_',
    );
    originalPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TestPaths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
    originalStorage = RulePlaybackPreferences.storage;
  });

  setUp(() async {
    preferences = _MemoryRulePlaybackPreferencesStorage();
    RulePlaybackPreferences.storage = preferences;
    await GStorage.putSetting(SettingsKeys.rulePlaybackMemoryEnabled, true);
  });

  tearDownAll(() async {
    RulePlaybackPreferences.storage = originalStorage;
    await Hive.close();
    PathProviderPlatform.instance = originalPaths;
    await directory.delete(recursive: true);
  });

  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<List<OnlineVideoPlaybackArgs>> pumpInfoPage(
    WidgetTester tester, {
    required List<Plugin> plugins,
  }) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final item = _item();
    final collectController = CollectController(CollectCrudRepository());
    final infoController = _TestInfoController(collectController);
    final pluginsController = PluginsController()..pluginList.addAll(plugins);
    final captured = <OnlineVideoPlaybackArgs>[];

    final module = createModule(
      register: (c) {
        c.addInstance<CollectController>(collectController);
        c
          ..route(
            '/',
            child: (context, state) => InfoPage(
              inputBangumiItem: item,
              infoController: infoController,
              pluginsController: pluginsController,
            ),
          )
          ..route(
            '/video/',
            child: (context, state) {
              captured.add(state.arguments as OnlineVideoPlaybackArgs);
              return const Scaffold(body: Text('video-probe'));
            },
          );
      },
    );
    await tester.pumpWidget(
      ModularApp(
        module: module,
        child: Builder(
          builder: (context) => MaterialApp.router(
            routerConfig: ModularApp.routerConfigOf(context),
          ),
        ),
      ),
    );
    await pumpFrames(tester);
    return captured;
  }

  testWidgets('one exact search result goes straight to the player', (
    tester,
  ) async {
    final plugin = _FakePlugin('Lanerc-app')
      ..searchResults = [
        SearchItem(name: '魔女之旅', src: 'https://source.example/123'),
      ];
    await RulePlaybackPreferences.setDefaultRuleName('Lanerc-app');
    final captured = await pumpInfoPage(tester, plugins: [plugin]);

    await tester.tap(find.text('开始观看'));
    await pumpFrames(tester);

    expect(find.text('video-probe'), findsOneWidget);
    expect(captured, hasLength(1));
    expect(captured.single.plugin, same(plugin));
    expect(captured.single.title, '魔女之旅');
    expect(captured.single.src, 'https://source.example/123');
    expect(plugin.searchCalls, 1);
    expect(plugin.chapterCalls, 1);
    expect(plugin.lastRoadSource, 'https://source.example/123');
    expect(RulePlaybackPreferences.rememberedPlayback(123), isNull);
  });

  testWidgets(
    'multiple results open a chooser, remember the pick and play it',
    (tester) async {
      final plugin = _FakePlugin('Lanerc-app')
        ..searchResults = [
          SearchItem(name: '魔女之旅 第二季', src: 'https://source.example/s2'),
          SearchItem(name: '魔女之旅', src: 'https://source.example/main'),
        ];
      await RulePlaybackPreferences.setDefaultRuleName('Lanerc-app');
      final captured = await pumpInfoPage(tester, plugins: [plugin]);

      await tester.tap(find.text('开始观看'));
      await pumpFrames(tester);

      expect(find.byType(RulePlaybackChoiceDialog), findsOneWidget);
      expect(find.text('选择要播放的番剧'), findsOneWidget);
      final chooser = find.byType(RulePlaybackChoiceDialog);
      expect(
        find.descendant(of: chooser, matching: find.text('魔女之旅')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: chooser, matching: find.text('魔女之旅 第二季')),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(of: chooser, matching: find.text('魔女之旅 第二季')),
      );
      await tester.pump();
      await tester.tap(find.descendant(of: chooser, matching: find.text('播放')));
      await tester.pump();
      await pumpFrames(tester);

      expect(find.text('video-probe'), findsOneWidget);
      expect(captured, hasLength(1));
      expect(captured.single.src, 'https://source.example/s2');
      final remembered = RulePlaybackPreferences.rememberedPlayback(123);
      expect(remembered, isNotNull);
      expect(remembered!.ruleName, 'Lanerc-app');
      expect(remembered.resultName, '魔女之旅 第二季');
    },
  );

  testWidgets('an explicit remembered choice overrides the global default', (
    tester,
  ) async {
    final defaultPlugin = _FakePlugin('Lanerc-app')
      ..searchResults = [
        SearchItem(name: '魔女之旅', src: 'https://source.example/default'),
      ];
    final rememberedPlugin = _FakePlugin('Mikan')
      ..searchResults = [
        SearchItem(name: '不应触发搜索', src: 'https://source.example/wrong'),
      ];
    await RulePlaybackPreferences.setDefaultRuleName('Lanerc-app');
    await RulePlaybackPreferences.rememberPlayback(
      123,
      ruleName: 'Mikan',
      result: SearchItem(
        name: '记住的番剧',
        src: 'https://source.example/remembered',
      ),
    );
    final captured = await pumpInfoPage(
      tester,
      plugins: [defaultPlugin, rememberedPlugin],
    );

    await tester.tap(find.text('开始观看'));
    await pumpFrames(tester);

    expect(find.text('video-probe'), findsOneWidget);
    expect(captured, hasLength(1));
    expect(captured.single.plugin, same(rememberedPlugin));
    expect(captured.single.title, '记住的番剧');
    expect(captured.single.src, 'https://source.example/remembered');
    expect(rememberedPlugin.searchCalls, 0);
    expect(defaultPlugin.searchCalls, 0);
    expect(rememberedPlugin.chapterCalls, 1);
    expect(defaultPlugin.chapterCalls, 0);
  });

  testWidgets(
    'without a default the source sheet remains available and remembers a pick',
    (tester) async {
      final plugin = _FakePlugin('Lanerc-app')
        ..searchResults = [
          SearchItem(name: '魔女之旅', src: 'https://source.example/manual'),
        ];
      final captured = await pumpInfoPage(tester, plugins: [plugin]);

      await tester.tap(find.text('开始观看'));
      await pumpFrames(tester);

      final sheet = find.byType(SourceSheet);
      expect(sheet, findsOneWidget);
      final resultText = find.descendant(
        of: sheet,
        matching: find.text('魔女之旅'),
      );
      expect(resultText, findsOneWidget);
      await tester.tap(resultText);
      await pumpFrames(tester);

      expect(find.text('video-probe'), findsOneWidget);
      expect(captured, hasLength(1));
      expect(captured.single.src, 'https://source.example/manual');
      final remembered = RulePlaybackPreferences.rememberedPlayback(123);
      expect(remembered, isNotNull);
      expect(remembered!.ruleName, 'Lanerc-app');
      expect(remembered.src, 'https://source.example/manual');
    },
  );

  testWidgets('a failed default-rule search falls back to the source sheet', (
    tester,
  ) async {
    final plugin = _FakePlugin('Lanerc-app')
      ..searchError = StateError('simulated search failure');
    await RulePlaybackPreferences.setDefaultRuleName('Lanerc-app');
    await pumpInfoPage(tester, plugins: [plugin]);

    await tester.tap(find.text('开始观看'));
    await pumpFrames(tester);

    expect(find.byType(SourceSheet), findsOneWidget);
    expect(find.text('video-probe'), findsNothing);
    expect(plugin.searchCalls, greaterThanOrEqualTo(1));
  });

  testWidgets(
    'disabling memory opens the original source sheet and ignores shortcuts',
    (tester) async {
      final defaultPlugin = _FakePlugin('Lanerc-app')
        ..searchResults = [
          SearchItem(name: '魔女之旅', src: 'https://source.example/default'),
        ];
      final rememberedPlugin = _FakePlugin('Mikan')
        ..searchResults = [
          SearchItem(name: '记住的条目', src: 'https://source.example/old'),
        ];
      await RulePlaybackPreferences.setDefaultRuleName('Lanerc-app');
      await RulePlaybackPreferences.rememberPlayback(
        123,
        ruleName: 'Mikan',
        result: SearchItem(name: '记住的条目', src: 'https://source.example/old'),
      );
      await tester.runAsync(
        () => RulePlaybackPreferences.setMemoryEnabled(false),
      );

      final captured = await pumpInfoPage(
        tester,
        plugins: [defaultPlugin, rememberedPlugin],
      );
      await tester.tap(find.text('开始观看'));
      await pumpFrames(tester);

      expect(find.byType(SourceSheet), findsOneWidget);
      expect(find.byType(RulePlaybackChoiceDialog), findsNothing);
      expect(find.text('video-probe'), findsNothing);
      expect(find.byIcon(Icons.bookmark_rounded), findsNothing);
      expect(captured, isEmpty);
      expect(defaultPlugin.chapterCalls, 0);
      expect(rememberedPlugin.chapterCalls, 0);
    },
  );
}
