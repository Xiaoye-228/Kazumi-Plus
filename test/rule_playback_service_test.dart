import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/plugins/anti_crawler_config.dart';
import 'package:kazumi/plugins/api_rule_config.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart'
    show RuleCancelToken;
import 'package:kazumi/services/plugin/rule_playback_service.dart';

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
  List<Road> roads = const [];
  Object? searchError;
  String? lastSearchKeyword;
  String? lastRoadSource;
  int searchCalls = 0;

  @override
  Future<PluginSearchResponse> queryBangumi(
    String keyword, {
    bool shouldRethrow = false,
    RuleCancelToken? cancelToken,
  }) async {
    searchCalls++;
    lastSearchKeyword = keyword;
    if (searchError != null) throw searchError!;
    return PluginSearchResponse(pluginName: fakeName, data: searchResults);
  }

  @override
  Future<List<Road>> queryChapterRoads(
    String source, {
    RuleCancelToken? cancelToken,
  }) async {
    lastRoadSource = source;
    return roads;
  }
}

BangumiItem _item() => BangumiItem(
  id: 55,
  type: 2,
  name: '魔女の旅々',
  nameCn: '魔女之旅',
  summary: '',
  airDate: '',
  airWeekday: 0,
  rank: 0,
  images: const {},
  tags: [],
  alias: [],
  ratingScore: 0,
  votes: 0,
  votesCount: const [],
  info: '',
);

void main() {
  test('plugin lookup is trimmed and case-insensitive', () {
    final plugin = _FakePlugin('Lanerc-app');
    final controller = PluginsController()..pluginList.add(plugin);
    final service = RulePlaybackService(controller);

    expect(service.pluginForName(' lanerc-APP '), same(plugin));
    expect(service.pluginForName('missing'), isNull);
    expect(service.pluginForName('  '), isNull);
  });

  test(
    'search de-duplicates by src and keeps first occurrence order',
    () async {
      final plugin = _FakePlugin('Lanerc-app')
        ..searchResults = [
          SearchItem(name: '第一条', src: 'https://source.example/1'),
          SearchItem(name: '重复', src: 'https://source.example/1'),
          SearchItem(name: '第二条', src: 'https://source.example/2'),
        ];
      final controller = PluginsController()..pluginList.add(plugin);
      final service = RulePlaybackService(controller);

      final results = await service.searchDistinct(plugin, '魔女之旅');

      expect(results.map((result) => result.name), ['第一条', '第二条']);
      expect(plugin.lastSearchKeyword, '魔女之旅');
    },
  );

  test(
    'resolveSelection returns roads and builds video route arguments',
    () async {
      final plugin = _FakePlugin('Lanerc-app')
        ..roads = [
          Road(
            name: 'Main',
            data: ['https://source.example/ep/1'],
            identifier: ['第1集'],
          ),
        ];
      final controller = PluginsController()..pluginList.add(plugin);
      final service = RulePlaybackService(controller);
      final result = SearchItem(
        name: '魔女之旅',
        src: 'https://source.example/subject/1',
      );

      final resolution = await service.resolveSelection(plugin, result);
      final args = resolution.toArgs(_item());

      expect(resolution.plugin, same(plugin));
      expect(resolution.result, same(result));
      expect(resolution.roads, plugin.roads);
      expect(plugin.lastRoadSource, 'https://source.example/subject/1');
      expect(args.plugin, same(plugin));
      expect(args.title, '魔女之旅');
      expect(args.src, 'https://source.example/subject/1');
      expect(args.roads, same(plugin.roads));
      expect(args.bangumiItem.id, 55);
    },
  );

  test(
    'resolveSelection turns an empty playlist into ChapterErrorException',
    () async {
      final plugin = _FakePlugin('Lanerc-app')..roads = const [];
      final controller = PluginsController()..pluginList.add(plugin);
      final service = RulePlaybackService(controller);

      await expectLater(
        service.resolveSelection(
          plugin,
          SearchItem(name: '魔女之旅', src: 'https://source.example/empty'),
        ),
        throwsA(
          isA<ChapterErrorException>().having(
            (error) => error.pluginName,
            'pluginName',
            'Lanerc-app',
          ),
        ),
      );
    },
  );
}
