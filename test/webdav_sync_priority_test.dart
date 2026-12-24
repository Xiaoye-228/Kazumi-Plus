import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/collect/collect_change_module.dart';
import 'package:kazumi/modules/collect/collect_module.dart';
import 'package:kazumi/modules/collect/collect_sync_merger.dart';
import 'package:kazumi/modules/danmaku/danmaku_shield_sync.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/modules/history/history_sync.dart';
import 'package:kazumi/modules/sync/webdav_sync_priority.dart';
import 'package:kazumi/services/sync/history_sync_service.dart';

BangumiItem _item(int id) => BangumiItem(
  id: id,
  type: 2,
  name: '番剧$id',
  nameCn: '番剧$id',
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

CollectedBangumi _collectible(int id, int type, int timeMs) => CollectedBangumi(
  _item(id),
  DateTime.fromMillisecondsSinceEpoch(timeMs),
  type,
);

CollectedBangumiChange _collectChange({
  required int id,
  required int bangumiId,
  required int action,
  required int type,
  required int timestamp,
  required String eventId,
}) {
  return CollectedBangumiChange(
    id,
    bangumiId,
    action,
    type,
    timestamp,
    eventId: eventId,
  );
}

History _history({
  required int id,
  required int lastWatchTime,
  int lastWatchEpisode = 1,
  String adapter = 'rule',
  Map<int, ({int progressMs, int updatedAtMs})> progresses = const {},
}) {
  final history =
      History(
          _item(id),
          lastWatchEpisode,
          adapter,
          DateTime.fromMillisecondsSinceEpoch(lastWatchTime),
          '',
          '',
        )
        ..progresses = {
          for (final entry in progresses.entries)
            entry.key: Progress(
              entry.key,
              0,
              entry.value.progressMs,
              updatedAtMs: entry.value.updatedAtMs,
            ),
        };
  return history;
}

HistorySyncSnapshot _historySnapshot(List<History> histories) =>
    HistorySyncSnapshot.fromHistories(histories);

DanmakuShieldSyncEntry _shield(
  String rule,
  int updatedAt,
  String deviceId, {
  required bool deleted,
}) => DanmakuShieldSyncEntry(
  rule: rule,
  updatedAt: updatedAt,
  deviceId: deviceId,
  deleted: deleted,
);

void main() {
  test(
    'WebDavSyncPriority maps persisted values and falls back to time first',
    () {
      for (final value in WebDavSyncPriority.values) {
        expect(WebDavSyncPriority.fromValue(value.value), value);
      }
      expect(WebDavSyncPriority.fromValue(99), WebDavSyncPriority.timeFirst);
      expect(WebDavSyncPriority.localFirst.value, 0);
      expect(WebDavSyncPriority.cloudFirst.value, 1);
      expect(WebDavSyncPriority.timeFirst.value, 2);
    },
  );

  group('collectibles WebDAV priority', () {
    final localType2 = _collectible(1, 2, 100000);
    final remoteType1 = _collectible(1, 1, 200000);
    final localOnly = _collectible(2, 3, 110000);
    final remoteOnly = _collectible(3, 4, 210000);
    final localChanges = [
      _collectChange(
        id: 10,
        bangumiId: 1,
        action: 2,
        type: 2,
        timestamp: 100,
        eventId: 'local-1',
      ),
      _collectChange(
        id: 11,
        bangumiId: 2,
        action: 1,
        type: 3,
        timestamp: 101,
        eventId: 'local-2',
      ),
    ];
    final remoteChanges = [
      _collectChange(
        id: 20,
        bangumiId: 1,
        action: 2,
        type: 1,
        timestamp: 200,
        eventId: 'remote-1',
      ),
      _collectChange(
        id: 21,
        bangumiId: 3,
        action: 1,
        type: 4,
        timestamp: 201,
        eventId: 'remote-3',
      ),
    ];

    test('default timeFirst keeps the newer remote type', () {
      final result = CollectSyncMerger.mergeWebDav(
        localCollectibles: [localType2, localOnly],
        localChanges: localChanges,
        remoteCollectibles: [remoteType1, remoteOnly],
        remoteChanges: remoteChanges,
      );
      expect(
        result.collectibles.firstWhere((item) => item.bangumiItem.id == 1).type,
        1,
      );
    });

    test(
      'localFirst overrides a newer remote conflict without losing single-side items',
      () {
        final result = CollectSyncMerger.mergeWebDav(
          localCollectibles: [localType2, localOnly],
          localChanges: localChanges,
          remoteCollectibles: [remoteType1, remoteOnly],
          remoteChanges: remoteChanges,
          priority: WebDavSyncPriority.localFirst,
          nowSeconds: 1000,
        );
        final byId = {
          for (final item in result.collectibles) item.bangumiItem.id: item,
        };
        expect(byId.keys, containsAll([1, 2, 3]));
        expect(byId[1]!.type, 2);
        expect(byId[2]!.type, 3);
        expect(byId[3]!.type, 4);
        final resolution = result.changes
            .where(
              (change) =>
                  change.bangumiID == 1 &&
                  !change.eventId!.startsWith('remote-') &&
                  !change.eventId!.startsWith('local-'),
            )
            .single;
        expect(resolution.timestamp, greaterThan(200));
        expect(resolution.type, 2);
        expect(resolution.action, 2);
      },
    );

    test(
      'cloudFirst overrides a newer local conflict and remembers the cloud choice',
      () {
        final newerLocal = _collectible(1, 2, 300000);
        final olderRemote = _collectible(1, 1, 100000);
        final local = [
          _collectChange(
            id: 10,
            bangumiId: 1,
            action: 2,
            type: 2,
            timestamp: 300,
            eventId: 'local-newer',
          ),
        ];
        final remote = [
          _collectChange(
            id: 20,
            bangumiId: 1,
            action: 2,
            type: 1,
            timestamp: 100,
            eventId: 'remote-older',
          ),
        ];
        final result = CollectSyncMerger.mergeWebDav(
          localCollectibles: [newerLocal],
          localChanges: local,
          remoteCollectibles: [olderRemote],
          remoteChanges: remote,
          priority: WebDavSyncPriority.cloudFirst,
          nowSeconds: 1000,
        );
        expect(result.collectibles.single.type, 1);
        final resolution = result.changes
            .where((change) => change.bangumiID == 1 && change.timestamp > 300)
            .single;
        expect(resolution.type, 1);
        expect(resolution.action, 2);
      },
    );

    test(
      'localFirst lets an older local deletion win over a newer remote collection',
      () {
        final result = CollectSyncMerger.mergeWebDav(
          localCollectibles: const [],
          localChanges: [
            _collectChange(
              id: 10,
              bangumiId: 1,
              action: 3,
              type: 5,
              timestamp: 100,
              eventId: 'local-delete',
            ),
          ],
          remoteCollectibles: [remoteType1],
          remoteChanges: [remoteChanges.first],
          priority: WebDavSyncPriority.localFirst,
          nowSeconds: 1000,
        );
        expect(
          result.collectibles.where((item) => item.bangumiItem.id == 1),
          isEmpty,
        );
        expect(
          result.changes.where((change) => change.bangumiID == 1).last.action,
          3,
        );
      },
    );

    test(
      'cloudFirst lets an older remote deletion win over a newer local collection',
      () {
        final result = CollectSyncMerger.mergeWebDav(
          localCollectibles: [_collectible(1, 2, 300000)],
          localChanges: [
            _collectChange(
              id: 10,
              bangumiId: 1,
              action: 2,
              type: 2,
              timestamp: 300,
              eventId: 'local-active',
            ),
          ],
          remoteCollectibles: const [],
          remoteChanges: [
            _collectChange(
              id: 20,
              bangumiId: 1,
              action: 3,
              type: 5,
              timestamp: 100,
              eventId: 'remote-delete',
            ),
          ],
          priority: WebDavSyncPriority.cloudFirst,
          nowSeconds: 1000,
        );
        expect(result.collectibles, isEmpty);
        expect(
          result.changes.where((change) => change.bangumiID == 1).last.action,
          3,
        );
      },
    );
  });

  group('danmaku shield WebDAV priority', () {
    final local = DanmakuShieldSyncState([
      _shield('local-active', 100, 'local-device', deleted: false),
      _shield('only-local', 100, 'local-device', deleted: false),
    ]);
    final remote = DanmakuShieldSyncState([
      _shield('local-active', 200, 'remote-device', deleted: true),
      _shield('only-remote', 200, 'remote-device', deleted: false),
    ]);

    test('timeFirst keeps the newer remote tombstone', () {
      final merged = local.merge(remote);
      expect(merged.entries['local-active']!.deleted, isTrue);
    });

    test(
      'localFirst picks local state, restamps it, and preserves single-side rules',
      () {
        final merged = local.mergeWithPriority(
          remote,
          priority: WebDavSyncPriority.localFirst,
          localDeviceId: 'local-device',
          nowMs: 1000,
        );
        final winner = merged.entries['local-active']!;
        expect(winner.deleted, isFalse);
        expect(winner.updatedAt, greaterThan(200));
        expect(winner.deviceId, 'local-device');
        expect(
          merged.rules,
          containsAll(['local-active', 'only-local', 'only-remote']),
        );
      },
    );

    test('cloudFirst picks cloud state even when local timestamp is newer', () {
      final localNewer = DanmakuShieldSyncState([
        _shield('rule', 300, 'local-device', deleted: true),
      ]);
      final remoteOlder = DanmakuShieldSyncState([
        _shield('rule', 100, 'remote-device', deleted: false),
      ]);
      final merged = localNewer.mergeWithPriority(
        remoteOlder,
        priority: WebDavSyncPriority.cloudFirst,
        localDeviceId: 'local-device',
        nowMs: 1000,
      );
      expect(merged.entries['rule']!.deleted, isFalse);
      expect(merged.entries['rule']!.deviceId, 'remote-device');
    });
  });

  group('history WebDAV priority', () {
    test(
      'localFirst wins conflicts per episode and keeps newer remote-only data',
      () {
        final local = _historySnapshot([
          _history(
            id: 1,
            lastWatchTime: 1000,
            lastWatchEpisode: 2,
            progresses: {
              2: (progressMs: 5000, updatedAtMs: 1000),
              4: (progressMs: 100, updatedAtMs: 900),
            },
          ),
          _history(
            id: 3,
            lastWatchTime: 1200,
            progresses: {1: (progressMs: 300, updatedAtMs: 1200)},
          ),
        ]);
        final remote = _historySnapshot([
          _history(
            id: 1,
            lastWatchTime: 2000,
            lastWatchEpisode: 3,
            progresses: {
              1: (progressMs: 2000, updatedAtMs: 2000),
              2: (progressMs: 1000, updatedAtMs: 2000),
            },
          ),
          _history(
            id: 2,
            lastWatchTime: 1500,
            progresses: {1: (progressMs: 1000, updatedAtMs: 1500)},
          ),
        ]);
        final baseline = HistorySyncMerger.merge(
          snapshot: remote,
          events: HistorySyncService.buildStateEventsFromHistories(
            local.histories,
          ),
        );
        final result = HistorySyncPriorityMerger.overlayPreferred(
          baseline: baseline,
          preferred: local,
        );
        final byKey = {
          for (final history in result.histories) history.key: history,
        };
        final key1 = local.histories.first.key;
        final key2 = remote.histories.last.key;
        final key3 = local.histories.last.key;

        expect(byKey.keys, containsAll([key1, key2, key3]));
        expect(byKey[key1]!.lastWatchTime.millisecondsSinceEpoch, 1000);
        expect(byKey[key1]!.lastWatchEpisode, 2);
        expect(byKey[key1]!.progresses.keys, containsAll([1, 2, 4]));
        expect(
          byKey[key1]!.progresses[2]!.progress,
          const Duration(milliseconds: 5000),
        );
        expect(byKey[key1]!.progresses[2]!.updatedAtMs, 1000);
        expect(
          byKey[key1]!.progresses[1]!.progress,
          const Duration(milliseconds: 2000),
        );
        expect(
          byKey[key1]!.progresses[4]!.progress,
          const Duration(milliseconds: 100),
        );
        expect(
          byKey[key2]!.progresses[1]!.progress,
          const Duration(milliseconds: 1000),
        );
        expect(
          byKey[key3]!.progresses[1]!.progress,
          const Duration(milliseconds: 300),
        );
        final winnerUpdatedAt = int.parse(
          result.itemVersions[key1]!.split('|').first,
        );
        expect(winnerUpdatedAt, greaterThan(2000));

        // A stale remote state event must not undo this sync's local-first winner.
        final afterOlderRemote = HistorySyncMerger.merge(
          snapshot: result,
          events: HistorySyncService.buildStateEventsFromHistories(
            remote.histories,
          ),
        );
        final key1After = afterOlderRemote.histories.firstWhere(
          (h) => h.key == key1,
        );
        expect(key1After.lastWatchTime.millisecondsSinceEpoch, 1000);
        expect(
          key1After.progresses[2]!.progress,
          const Duration(milliseconds: 5000),
        );
      },
    );

    test('cloudFirst wins conflicts per episode and keeps local-only data', () {
      final local = _historySnapshot([
        _history(
          id: 1,
          lastWatchTime: 3000,
          lastWatchEpisode: 1,
          progresses: {
            1: (progressMs: 5000, updatedAtMs: 3000),
            2: (progressMs: 300, updatedAtMs: 3100),
          },
        ),
      ]);
      final remote = _historySnapshot([
        _history(
          id: 1,
          lastWatchTime: 1000,
          lastWatchEpisode: 1,
          progresses: {
            1: (progressMs: 1000, updatedAtMs: 1000),
            3: (progressMs: 900, updatedAtMs: 900),
          },
        ),
      ]);
      final baseline = HistorySyncMerger.merge(
        snapshot: remote,
        events: HistorySyncService.buildStateEventsFromHistories(
          local.histories,
        ),
      );
      final result = HistorySyncPriorityMerger.overlayPreferred(
        baseline: baseline,
        preferred: remote,
      );
      final history = result.histories.single;
      expect(history.lastWatchTime.millisecondsSinceEpoch, 1000);
      expect(history.progresses.keys, containsAll([1, 2, 3]));
      expect(
        history.progresses[1]!.progress,
        const Duration(milliseconds: 1000),
      );
      expect(history.progresses[1]!.updatedAtMs, 1000);
      expect(
        history.progresses[2]!.progress,
        const Duration(milliseconds: 300),
      );
      expect(
        history.progresses[3]!.progress,
        const Duration(milliseconds: 900),
      );
      expect(
        int.parse(result.itemVersions[history.key]!.split('|').first),
        greaterThan(3000),
      );
    });

    test('a preferred tombstone removes the conflicting active record', () {
      final active = _historySnapshot([
        _history(
          id: 1,
          lastWatchTime: 2000,
          progresses: {1: (progressMs: 1000, updatedAtMs: 2000)},
        ),
      ]);
      final key = active.histories.single.key;
      final tombstone = HistorySyncSnapshot(
        generatedAt: 1,
        histories: const [],
        itemVersions: const {},
        progressVersions: const {},
        deletedVersions: {
          key: HistorySyncVersion.of(updatedAt: 500, eventId: 'local-delete'),
        },
      );
      final result = HistorySyncPriorityMerger.overlayPreferred(
        baseline: active,
        preferred: tombstone,
      );
      expect(result.histories, isEmpty);
      expect(result.itemVersions, isEmpty);
      expect(result.progressVersions, isEmpty);
      expect(result.deletedVersions[key], isNotNull);
    });
  });
}
