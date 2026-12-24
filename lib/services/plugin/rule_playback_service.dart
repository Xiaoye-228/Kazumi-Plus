import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart'
    show RuleCancelToken;
import 'package:kazumi/services/plugin/rule_playback_policy.dart';

/// 规则解析成功后，交给 `/video/` 路由的完整播放上下文。
class RulePlaybackResolution {
  const RulePlaybackResolution({
    required this.plugin,
    required this.result,
    required this.roads,
  });

  final Plugin plugin;
  final SearchItem result;
  final List<Road> roads;

  OnlineVideoPlaybackArgs toArgs(BangumiItem item) {
    return OnlineVideoPlaybackArgs(
      bangumiItem: item,
      plugin: plugin,
      title: result.name,
      src: result.src,
      roads: roads,
    );
  }
}

/// 默认规则直达、来源选择和播放中切换来源共用的查询路径。
class RulePlaybackService {
  const RulePlaybackService(this.pluginsController);

  final PluginsController pluginsController;

  Plugin? pluginForName(String name) {
    final key = pluginNameKey(name.trim());
    if (key.isEmpty) return null;
    for (final plugin in pluginsController.pluginList) {
      if (pluginNameKey(plugin.name) == key) return plugin;
    }
    return null;
  }

  Future<List<SearchItem>> searchDistinct(
    Plugin plugin,
    String keyword, {
    RuleCancelToken? cancelToken,
  }) async {
    final response = await plugin.queryBangumi(
      keyword,
      shouldRethrow: true,
      cancelToken: cancelToken,
    );
    return distinctPlaybackResults(response.data);
  }

  Future<RulePlaybackResolution> resolveSelection(
    Plugin plugin,
    SearchItem result, {
    RuleCancelToken? cancelToken,
  }) async {
    final roads = await plugin.queryChapterRoads(
      result.src,
      cancelToken: cancelToken,
    );
    if (roads.isEmpty) throw ChapterErrorException(plugin.name);
    return RulePlaybackResolution(plugin: plugin, result: result, roads: roads);
  }
}
