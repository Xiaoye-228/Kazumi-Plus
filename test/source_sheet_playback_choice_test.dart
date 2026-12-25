import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:kazumi/bean/dialog/adaptive_bottom_sheet.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/pages/info/source_sheet.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/plugins/api_rule_config.dart';
import 'package:kazumi/plugins/anti_crawler_config.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/repositories/collect_crud_repository.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart'
    show RuleCancelToken;
import 'package:kazumi/services/plugin/rule_playback_preferences.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:logger/logger.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}

class _MemoryStorage implements RulePlaybackPreferencesStorage {
  String defaultRule = '';
  String memory = '';
  @override
  String readDefaultRuleName() => defaultRule;
  @override
  Future<void> writeDefaultRuleName(String value) async {
    defaultRule = value;
  }

  @override
  String readPlaybackMemory() => memory;
  @override
  Future<void> writePlaybackMemory(String value) async {
    memory = value;
  }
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
  List<SearchItem> results = const [];
  int chapterCalls = 0;
  String? lastSource;

  @override
  Future<PluginSearchResponse> queryBangumi(
    String keyword, {
    bool shouldRethrow = false,
    RuleCancelToken? cancelToken,
  }) async => PluginSearchResponse(pluginName: fakeName, data: results);

  @override
  Future<List<Road>> queryChapterRoads(
    String source, {
    RuleCancelToken? cancelToken,
  }) async {
    chapterCalls++;
    lastSource = source;
    return [
      Road(
        name: 'Main',
        data: ['https://source.example/ep/1'],
        identifier: ['第1集'],
      ),
    ];
  }
}

BangumiItem _item() => BangumiItem(
  id: 321,
  type: 2,
  name: '魔女の旅々',
  nameCn: '魔女之旅',
  summary: '',
  airDate: '',
  airWeekday: 0,
  rank: 0,
  images: const {},
  tags: [],
  alias: const [],
  ratingScore: 0,
  votes: 0,
  votesCount: const [],
  info: '',
);

Future<void> _pumpFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late Directory directory;
  setUpAll(() async {
    Logger.level = Level.off;
    directory = await Directory.systemTemp.createTemp(
      'kazumi_source_sheet_test_',
    );
    PathProviderPlatform.instance = _Paths(directory.path);
    Hive.init(directory.path);
    await GStorage.init();
  });
  setUp(() async {
    await GStorage.putSetting(SettingsKeys.rulePlaybackMemoryEnabled, true);
  });
  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  testWidgets(
    'choosing a result from the source sheet returns playback args and remembers it',
    (tester) async {
      final previousStorage = RulePlaybackPreferences.storage;
      final storage = _MemoryStorage();
      RulePlaybackPreferences.storage = storage;
      addTearDown(() => RulePlaybackPreferences.storage = previousStorage);

      final plugin = _FakePlugin('Lanerc-app')
        ..results = [
          SearchItem(name: '魔女之旅', src: 'https://source.example/main'),
          SearchItem(name: '另一个结果', src: 'https://source.example/alt'),
        ];
      final collect = CollectController(CollectCrudRepository());
      final info = InfoController(collect)..bangumiItem = _item();
      final plugins = PluginsController()..pluginList.add(plugin);
      OnlineVideoPlaybackArgs? returned;

      tester.view.physicalSize = const Size(800, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  returned =
                      await showAdaptiveBottomSheet<OnlineVideoPlaybackArgs>(
                        context: context,
                        maxHeightFactor: 0.88,
                        builder: (_) => SourceSheet(
                          infoController: info,
                          pluginsController: plugins,
                          collectController: collect,
                        ),
                      );
                },
                child: const Text('打开来源'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('打开来源'));
      await _pumpFrames(tester);

      expect(find.text('播放来源'), findsOneWidget);
      expect(find.text('魔女之旅'), findsOneWidget);

      await tester.tap(find.text('魔女之旅'));
      await _pumpFrames(tester);
      await _pumpFrames(tester);

      expect(returned, isNotNull);
      expect(returned!.plugin, same(plugin));
      expect(returned!.title, '魔女之旅');
      expect(returned!.src, 'https://source.example/main');
      expect(plugin.chapterCalls, 1);
      expect(plugin.lastSource, 'https://source.example/main');
      final remembered = RulePlaybackPreferences.rememberedPlayback(321);
      expect(remembered, isNotNull);
      expect(remembered!.ruleName, 'Lanerc-app');
      expect(remembered.src, 'https://source.example/main');

      await tester.tap(find.text('打开来源'));
      await _pumpFrames(tester);
      expect(find.text('播放来源'), findsOneWidget);
      expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);

      // Re-select another search result from the same rule and update memory.
      await tester.tap(find.text('展开全部 2 个结果'));
      await tester.pump();
      await tester.tap(find.text('另一个结果'));
      await _pumpFrames(tester);
      await _pumpFrames(tester);

      expect(returned, isNotNull);
      expect(returned!.src, 'https://source.example/alt');
      expect(
        RulePlaybackPreferences.rememberedPlayback(321)!.src,
        'https://source.example/alt',
      );
    },
  );

  testWidgets(
    'with memory off the source sheet neither marks nor saves a result',
    (tester) async {
      final previousStorage = RulePlaybackPreferences.storage;
      final storage = _MemoryStorage();
      RulePlaybackPreferences.storage = storage;
      addTearDown(() => RulePlaybackPreferences.storage = previousStorage);

      final result = SearchItem(
        name: '魔女之旅',
        src: 'https://source.example/main',
      );
      late String savedMemory;
      await tester.runAsync(() async {
        await RulePlaybackPreferences.rememberPlayback(
          321,
          ruleName: 'Lanerc-app',
          result: result,
        );
        savedMemory = storage.memory;
        await RulePlaybackPreferences.setMemoryEnabled(false);
      });

      final plugin = _FakePlugin('Lanerc-app')..results = [result];
      final collect = CollectController(CollectCrudRepository());
      final info = InfoController(collect)..bangumiItem = _item();
      final plugins = PluginsController()..pluginList.add(plugin);
      OnlineVideoPlaybackArgs? returned;

      tester.view.physicalSize = const Size(800, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  returned =
                      await showAdaptiveBottomSheet<OnlineVideoPlaybackArgs>(
                        context: context,
                        maxHeightFactor: 0.88,
                        builder: (_) => SourceSheet(
                          infoController: info,
                          pluginsController: plugins,
                          collectController: collect,
                        ),
                      );
                },
                child: const Text('打开来源'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('打开来源'));
      await _pumpFrames(tester);

      expect(find.byType(SourceSheet), findsOneWidget);
      expect(find.text('魔女之旅'), findsOneWidget);
      expect(find.byIcon(Icons.bookmark_rounded), findsNothing);

      await tester.tap(find.text('魔女之旅'));
      await _pumpFrames(tester);
      await _pumpFrames(tester);

      expect(returned, isNotNull);
      expect(returned!.src, result.src);
      expect(storage.memory, savedMemory);
      expect(RulePlaybackPreferences.rememberedPlayback(321), isNull);
    },
  );
}
