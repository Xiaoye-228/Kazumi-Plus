import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/modules/my/watch_stats.dart';
import 'package:kazumi/pages/my/my_compact_view.dart';
import 'package:kazumi/pages/my/my_space_view.dart';

BangumiItem _bangumi(int id) => BangumiItem(
  id: id,
  type: 2,
  name: 'Synthetic $id',
  nameCn: '',
  summary: '',
  airDate: '',
  airWeekday: 0,
  rank: 0,
  images: const {},
  tags: const [],
  alias: const [],
  ratingScore: 0,
  votes: 0,
  votesCount: const [],
  info: '',
);

History _history(int bangumiId, String adapter, Map<int, DateTime> playedAt) {
  final history = History(
    _bangumi(bangumiId),
    0,
    adapter,
    DateTime(2026),
    '',
    '',
  );
  for (final MapEntry(key: episode, value: date) in playedAt.entries) {
    history.progresses[episode] = Progress(
      episode,
      0,
      1000,
      updatedAtMs: date.millisecondsSinceEpoch,
    );
  }
  return history;
}

DownloadRecord _downloads(int bangumiId, int tasks) =>
    DownloadRecord(bangumiId, 'Synthetic $bangumiId', '', 'rule', {
      for (var index = 0; index < tasks; index++)
        index + 1: DownloadEpisode(
          index + 1,
          'Episode',
          0,
          index.isEven ? DownloadStatus.pending : DownloadStatus.failed,
          0,
          0,
          0,
          '',
          '',
          '',
          null,
          '',
          0,
          '',
        ),
    }, DateTime(2026));

late DateTime _today;
DateTime _day(int offset) =>
    DateTime(_today.year, _today.month, _today.day + offset);

WatchStats _uiStats() => WatchStats(
  watchedEpisodeCount: 12,
  watchedBangumiCount: 3,
  downloadTaskCount: 5,
  week: [
      for (var offset = -6; offset <= 0; offset++)
      (date: _day(offset), episodes: offset > -3 ? 4 : 0),
  ],
);

void _setView(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  _today = DateTime.now();

  group('WatchStats weekly activity', () {
    test(
      'deduplicates episodes using the latest play and counts all downloads',
      () {
        final histories = [
          _history(1, 'online', {1: _day(-1), 2: _day(-3)}),
          History(
              _bangumi(1),
              0,
              'offline',
              DateTime(2026),
              '',
              '',
              entryKind: HistoryEntryKind.offline,
            )
            ..progresses.addAll({
              1: Progress(
                1,
                0,
                1000,
                updatedAtMs: _day(0).millisecondsSinceEpoch,
              ),
              3: Progress(
                3,
                0,
                1000,
                updatedAtMs: _day(-4).millisecondsSinceEpoch,
              ),
            }),
          _history(2, 'online', {1: _day(-2)}),
          _history(3, 'online', {}),
        ];

        final stats = WatchStats.from(
          histories: histories,
          downloadRecords: [_downloads(1, 2), _downloads(2, 1)],
        );

        expect(stats.watchedEpisodeCount, 4);
        expect(stats.watchedBangumiCount, 2);
        expect(stats.downloadTaskCount, 3);
        expect(stats.week, hasLength(7));
        expect(stats.week.map((day) => day.date), [
          for (var offset = -6; offset <= 0; offset++) _day(offset),
        ]);
        expect(stats.week.map((day) => day.episodes), [0, 0, 1, 1, 1, 0, 1]);
        expect(stats.week.fold(0, (sum, day) => sum + day.episodes), 4);
      },
    );

    test('empty histories still produce a zero-filled seven-day chart', () {
      final stats = WatchStats.from(histories: [], downloadRecords: []);
      expect(stats.week, hasLength(7));
      expect(stats.week.every((day) => day.episodes == 0), isTrue);
      expect(stats.week.last.date, _day(0));
    });

    test('equality includes the weekly activity', () {
      final first = WatchStats(week: [(date: _day(0), episodes: 1)]);
      final same = WatchStats(week: [(date: _day(0), episodes: 1)]);
      final changed = WatchStats(week: [(date: _day(0), episodes: 2)]);
      expect(first, same);
      expect(first.hashCode, same.hashCode);
      expect(first, isNot(changed));
    });
  });

  group('My-page layouts', () {
    testWidgets('wide layout exposes primary destinations and fork label', (
      tester,
    ) async {
      _setView(tester, const Size(1280, 900));
      final opened = <MyDestination>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MySpaceView(stats: _uiStats(), onOpen: opened.add),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('个人中心'), findsOneWidget);
      expect(find.text('观看统计'), findsOneWidget);
      expect(find.text('历史记录'), findsOneWidget);
      expect(find.text('规则设置'), findsOneWidget);
      expect(find.text('同步备份'), findsOneWidget);
      expect(find.text('关于软件'), findsOneWidget);

      await tester.tap(find.text('同步备份'));
      await tester.pump();
      expect(opened.last, MyDestination.sync);
      await tester.ensureVisible(find.text('关于软件'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('关于软件'));
      await tester.pump();
      expect(opened.last, MyDestination.about);
    });

    testWidgets('compact layout shows weekly chart, counts and tile actions', (
      tester,
    ) async {
      _setView(tester, const Size(390, 844));
      final opened = <MyDestination>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MyCompactView(
              stats: _uiStats(),
              ruleCount: 7,
              onOpen: opened.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('3 部番剧 · 12 集'), findsOneWidget);
      expect(find.text('5 集'), findsOneWidget);
      expect(find.text('7 条'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('今天'), findsOneWidget);
      for (final label in ['历史记录', '下载', '规则', '外观', '同步']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }

      await tester.tap(find.text('规则'));
      await tester.pump();
      expect(opened.last, MyDestination.rules);
      await tester.tap(find.text('同步'));
      await tester.pump();
      expect(opened.last, MyDestination.sync);
    });
  });
}
