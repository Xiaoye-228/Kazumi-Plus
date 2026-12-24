import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';

enum DefaultRulePlaybackAction { autoPlay, choose, openSourceSheet }

/// 默认规则没有记忆时，对一次搜索结果的确定性处理。
class DefaultRulePlaybackDecision {
  const DefaultRulePlaybackDecision({
    required this.action,
    required this.results,
    required this.exactResultIndexes,
  });

  final DefaultRulePlaybackAction action;

  /// 按 `src` 去重、并把同名结果稳定地排在前面的候选列表。
  final List<SearchItem> results;

  /// [results] 中名称与番剧主标题完全相同的下标。
  final Set<int> exactResultIndexes;

  bool isExactAt(int index) => exactResultIndexes.contains(index);
}

/// 与详情页“开始观看”一致的检索词：优先中文名。
String playbackSearchKeyword(BangumiItem item) {
  final nameCn = item.nameCn.trim();
  return nameCn.isNotEmpty ? nameCn : item.name.trim();
}

String _normalizePlaybackTitle(String value) {
  return value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}

/// 标题“完全匹配”只忽略大小写与空白排版；季数、副标题、标点差异都不算同名。
bool isExactPlaybackTitle(SearchItem result, BangumiItem item) {
  final actual = _normalizePlaybackTitle(result.name);
  if (actual.isEmpty) return false;
  for (final title in <String>[item.nameCn, item.name]) {
    final expected = _normalizePlaybackTitle(title);
    if (expected.isNotEmpty && actual == expected) return true;
  }
  return false;
}

/// 与来源页现有展示一致：相同 `src` 只保留最先出现的一条。
List<SearchItem> distinctPlaybackResults(Iterable<SearchItem> results) {
  final seen = <String>{};
  final distinct = <SearchItem>[];
  for (final result in results) {
    if (seen.add(result.src)) distinct.add(result);
  }
  return distinct;
}

DefaultRulePlaybackDecision decideDefaultRulePlayback(
  BangumiItem item,
  Iterable<SearchItem> rawResults,
) {
  final distinct = distinctPlaybackResults(rawResults);
  final exactIndexes = <int>{
    for (var i = 0; i < distinct.length; i++)
      if (isExactPlaybackTitle(distinct[i], item)) i,
  };

  final requiresChoice = distinct.length >= 2;
  final ordered = requiresChoice
      ? <SearchItem>[
          for (var i = 0; i < distinct.length; i++)
            if (exactIndexes.contains(i)) distinct[i],
          for (var i = 0; i < distinct.length; i++)
            if (!exactIndexes.contains(i)) distinct[i],
        ]
      : distinct;
  final orderedExactIndexes = <int>{
    if (requiresChoice)
      for (var i = 0; i < exactIndexes.length; i++) i
    else
      ...exactIndexes,
  };

  final action = switch (ordered.length) {
    >= 2 => DefaultRulePlaybackAction.choose,
    1 when orderedExactIndexes.contains(0) =>
      DefaultRulePlaybackAction.autoPlay,
    _ => DefaultRulePlaybackAction.openSourceSheet,
  };
  return DefaultRulePlaybackDecision(
    action: action,
    results: ordered,
    exactResultIndexes: orderedExactIndexes,
  );
}

/// 切换规则时尽量保留当前集数：任意线路有这一集就沿用，否则从第一条
/// 非空线路的第一集开始。
({int road, int episode}) selectEpisodeAfterSourceSwitch(
  List<Road> roads,
  int preferredEpisode,
) {
  if (preferredEpisode > 0) {
    for (var i = 0; i < roads.length; i++) {
      if (preferredEpisode <= roads[i].data.length) {
        return (road: i, episode: preferredEpisode);
      }
    }
  }
  for (var i = 0; i < roads.length; i++) {
    if (roads[i].data.isNotEmpty) return (road: i, episode: 1);
  }
  return (road: 0, episode: 1);
}
