import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/services/plugin/rule_playback_policy.dart';

BangumiItem _item({String name = '魔女の旅々', String nameCn = '魔女之旅'}) {
  return BangumiItem(
    id: 123,
    type: 2,
    name: name,
    nameCn: nameCn,
    summary: '',
    airDate: '2020-10-02',
    airWeekday: 5,
    rank: 1,
    images: const {},
    tags: [],
    alias: ['伊蕾娜的旅途'],
    ratingScore: 8.0,
    votes: 100,
    votesCount: const [],
    info: '',
  );
}

Road _road(String name, int episodeCount) => Road(
  name: name,
  data: [for (var i = 0; i < episodeCount; i++) 'source-$name-$i'],
  identifier: [for (var i = 0; i < episodeCount; i++) '第${i + 1}集'],
);

void main() {
  group('search keyword and exact title matching', () {
    test('uses the trimmed Chinese name when present, otherwise the name', () {
      expect(playbackSearchKeyword(_item(nameCn: ' 魔女之旅 ')), '魔女之旅');
      expect(
        playbackSearchKeyword(_item(name: ' Original ', nameCn: '')),
        'Original',
      );
    });

    test(
      'exact matching ignores case and whitespace but not season suffixes',
      () {
        final item = _item(name: 'Frieren', nameCn: '葬送的芙莉莲');
        expect(
          isExactPlaybackTitle(SearchItem(name: '葬送的芙莉莲', src: 'a'), item),
          isTrue,
        );
        expect(
          isExactPlaybackTitle(SearchItem(name: ' frieren ', src: 'a'), item),
          isTrue,
        );
        expect(
          isExactPlaybackTitle(SearchItem(name: '葬送的芙莉莲 第二季', src: 'a'), item),
          isFalse,
        );
        expect(
          isExactPlaybackTitle(SearchItem(name: '葬送的芙莉莲 特别篇', src: 'a'), item),
          isFalse,
        );
      },
    );

    test('aliases are not treated as primary-title exact matches', () {
      final item = _item();
      expect(
        isExactPlaybackTitle(SearchItem(name: '伊蕾娜的旅途', src: 'a'), item),
        isFalse,
      );
    });
  });

  group('default rule decision', () {
    test('empty results fall back to the source sheet', () {
      final decision = decideDefaultRulePlayback(_item(), const <SearchItem>[]);
      expect(decision.action, DefaultRulePlaybackAction.openSourceSheet);
      expect(decision.results, isEmpty);
      expect(decision.exactResultIndexes, isEmpty);
    });

    test('one exact result auto plays without a dialog', () {
      final result = SearchItem(name: ' 魔女之旅 ', src: 'https://a.example/1');
      final decision = decideDefaultRulePlayback(_item(), [result]);
      expect(decision.action, DefaultRulePlaybackAction.autoPlay);
      expect(decision.results.single.src, 'https://a.example/1');
      expect(decision.exactResultIndexes, {0});
    });

    test('one non-exact result does not silently auto play', () {
      final decision = decideDefaultRulePlayback(_item(), [
        SearchItem(name: '魔女之旅 第二季', src: 'https://a.example/1'),
      ]);
      expect(decision.action, DefaultRulePlaybackAction.openSourceSheet);
    });

    test('multiple results always ask, even when one is exactly named', () {
      final decision = decideDefaultRulePlayback(_item(), [
        SearchItem(name: '魔女之旅 特别篇', src: 'https://a.example/special'),
        SearchItem(name: '魔女之旅', src: 'https://a.example/main'),
        SearchItem(name: '魔女之旅 第二季', src: 'https://a.example/season2'),
      ]);

      expect(decision.action, DefaultRulePlaybackAction.choose);
      expect(decision.results.map((result) => result.name), [
        '魔女之旅',
        '魔女之旅 特别篇',
        '魔女之旅 第二季',
      ]);
      expect(decision.exactResultIndexes, {0});
      expect(decision.isExactAt(0), isTrue);
      expect(decision.isExactAt(1), isFalse);
    });

    test('identical src entries are de-duplicated before counting', () {
      final decision = decideDefaultRulePlayback(_item(), [
        SearchItem(name: '魔女之旅', src: 'https://a.example/same'),
        SearchItem(name: '魔女之旅 第二季', src: 'https://a.example/same'),
      ]);
      expect(decision.action, DefaultRulePlaybackAction.autoPlay);
      expect(decision.results, hasLength(1));
      expect(decision.results.single.name, '魔女之旅');
    });
  });

  group('episode selection after switching source', () {
    test('keeps the current episode when any road contains it', () {
      final roads = [_road('A', 3), _road('B', 12)];
      expect(selectEpisodeAfterSourceSwitch(roads, 10), (road: 1, episode: 10));
    });

    test('falls back to the first episode if the new source lacks it', () {
      final roads = [_road('A', 3), _road('B', 5)];
      expect(selectEpisodeAfterSourceSwitch(roads, 10), (road: 0, episode: 1));
    });

    test('skips an empty first road when falling back', () {
      final roads = [_road('A', 0), _road('B', 5)];
      expect(selectEpisodeAfterSourceSwitch(roads, 3), (road: 1, episode: 3));
      expect(selectEpisodeAfterSourceSwitch(roads, 10), (road: 1, episode: 1));
    });

    test('returns a safe default when every road is empty', () {
      expect(selectEpisodeAfterSourceSwitch(const [], 3), (
        road: 0,
        episode: 1,
      ));
      expect(selectEpisodeAfterSourceSwitch([_road('A', 0)], 3), (
        road: 0,
        episode: 1,
      ));
    });
  });
}
