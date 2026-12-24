import 'package:kazumi/modules/bangumi/bangumi_collection.dart';
import 'package:kazumi/modules/bangumi/sync_priority.dart';
import 'package:kazumi/modules/collect/collect_change_module.dart';
import 'package:kazumi/modules/collect/collect_module.dart';
import 'package:kazumi/modules/collect/collect_type_mapper.dart';
import 'package:kazumi/modules/sync/webdav_sync_priority.dart';

class CollectiblesMergeResult {
  const CollectiblesMergeResult({
    required this.collectibles,
    required this.changes,
  });

  final List<CollectedBangumi> collectibles;
  final List<CollectedBangumiChange> changes;
}

class BangumiUploadMutation {
  const BangumiUploadMutation({
    required this.bangumiId,
    required this.type,
  });

  final int bangumiId;
  final int type;
}

class BangumiLocalMutation {
  const BangumiLocalMutation({
    required this.collectible,
    required this.changeAction,
  });

  final CollectedBangumi collectible;
  final int changeAction;
}

class BangumiCollectiblesMergePlan {
  const BangumiCollectiblesMergePlan({
    required this.localOnlyUploads,
    required this.remoteOnlyPuts,
    required this.conflictUploads,
    required this.conflictLocalUpdates,
  });

  final List<BangumiUploadMutation> localOnlyUploads;
  final List<BangumiLocalMutation> remoteOnlyPuts;
  final List<BangumiUploadMutation> conflictUploads;
  final List<BangumiLocalMutation> conflictLocalUpdates;

  int get totalOperations =>
      localOnlyUploads.length +
      remoteOnlyPuts.length +
      conflictUploads.length +
      conflictLocalUpdates.length;
}

class CollectSyncMerger {
  static CollectiblesMergeResult mergeWebDav({
    required List<CollectedBangumi> localCollectibles,
    required List<CollectedBangumiChange> localChanges,
    required List<CollectedBangumi> remoteCollectibles,
    required List<CollectedBangumiChange> remoteChanges,
    WebDavSyncPriority priority = WebDavSyncPriority.timeFirst,
    int? nowSeconds,
  }) {
    final mergedCollectibles = remoteCollectibles
        .map(_copyCollectible)
        .toList();
    final mergedChanges = <String, CollectedBangumiChange>{};
    for (final change in [...remoteChanges, ...localChanges]) {
      final existing = mergedChanges[change.syncKey];
      if (existing != null && !existing.hasSamePayload(change)) {
        throw const FormatException('Conflicting collectible event payloads');
      }
      mergedChanges[change.syncKey] = change;
    }
    final remoteKeys = remoteChanges.map((change) => change.syncKey).toSet();
    final remoteLatest = <int, CollectedBangumiChange>{};
    for (final change in remoteChanges) {
      final previous = remoteLatest[change.bangumiID];
      if (previous == null ||
          CollectedBangumiChange.compare(change, previous) > 0) {
        remoteLatest[change.bangumiID] = change;
      }
    }
    final newLocalChanges = mergedChanges.values.where((change) {
      final previous = remoteLatest[change.bangumiID];
      return !remoteKeys.contains(change.syncKey) &&
          (previous == null ||
              CollectedBangumiChange.compare(change, previous) > 0);
    }).toList()..sort(CollectedBangumiChange.compare);

    for (final change in newLocalChanges) {
      if (change.action == 3) {
        mergedCollectibles.removeWhere(
          (item) => item.bangumiItem.id == change.bangumiID,
        );
        continue;
      }

      final localCollectible = _findCollectible(
        localCollectibles,
        change.bangumiID,
      );
      if (localCollectible == null) {
        continue;
      }

      final changedCollectible = CollectedBangumi(
        localCollectible.bangumiItem,
        localCollectible.time,
        change.type,
      );
      final index = mergedCollectibles.indexWhere(
        (item) => item.bangumiItem.id == change.bangumiID,
      );

      if (change.action == 1 || change.action == 2) {
        if (index == -1) {
          mergedCollectibles.add(changedCollectible);
        } else {
          mergedCollectibles[index] = changedCollectible;
        }
      }
    }

    final result = CollectiblesMergeResult(
      collectibles: mergedCollectibles,
      changes: mergedChanges.values.toList()
        ..sort(CollectedBangumiChange.compare),
    );
    if (priority == WebDavSyncPriority.timeFirst) return result;

    final localById = {
      for (final collectible in localCollectibles)
        collectible.bangumiItem.id: collectible,
    };
    final remoteById = {
      for (final collectible in remoteCollectibles)
        collectible.bangumiItem.id: collectible,
    };
    final localLatest = _latestByBangumi(localChanges);
    final ids = {...localById.keys, ...remoteById.keys, ...localLatest.keys, ...remoteLatest.keys};

    var timestamp = (nowSeconds ??
            DateTime.now().millisecondsSinceEpoch ~/ 1000);
    for (final change in result.changes) {
      if (timestamp <= change.timestamp) timestamp = change.timestamp + 1;
    }
    var sequence = result.changes.fold<int>(
      0,
      (largest, change) => change.id > largest ? change.id : largest,
    );
    final newChanges = <CollectedBangumiChange>[];
    final collectibles = [...result.collectibles];

    for (final id in ids) {
      final local = localById[id];
      final remote = remoteById[id];
      final bool localDeleted =
          local == null && localLatest[id]?.action == 3;
      final bool remoteDeleted =
          remote == null && remoteLatest[id]?.action == 3;
      final bool localKnown = local != null || localDeleted;
      final bool remoteKnown = remote != null || remoteDeleted;
      if (!localKnown || !remoteKnown) continue;

      if (local == null && remote == null) continue;
      if (local != null && remote != null && local.type == remote.type) {
        continue;
      }

      final preferLocal = priority == WebDavSyncPriority.localFirst;
      final preferred = preferLocal ? local : remote;
      final int? preferredType = preferred?.type;
      final index = collectibles.indexWhere(
        (item) => item.bangumiItem.id == id,
      );
      final currentType = index < 0 ? null : collectibles[index].type;
      if (preferredType == currentType) continue;

      if (preferred == null) {
        if (index >= 0) collectibles.removeAt(index);
      } else if (index >= 0) {
        collectibles[index] = _copyCollectible(preferred);
      } else {
        collectibles.add(_copyCollectible(preferred));
      }

      newChanges.add(CollectedBangumiChange(
        ++sequence,
        id,
        preferred == null ? 3 : (currentType == null ? 1 : 2),
        preferred?.type ?? 5,
        timestamp,
        eventId: CollectedBangumiChange.generateEventId(),
      ));
    }

    return CollectiblesMergeResult(
      collectibles: collectibles,
      changes: [...result.changes, ...newChanges]
        ..sort(CollectedBangumiChange.compare),
    );
  }

  static Map<int, CollectedBangumiChange> _latestByBangumi(
    Iterable<CollectedBangumiChange> changes,
  ) {
    final latest = <int, CollectedBangumiChange>{};
    for (final change in changes) {
      final previous = latest[change.bangumiID];
      if (previous == null ||
          CollectedBangumiChange.compare(change, previous) > 0) {
        latest[change.bangumiID] = change;
      }
    }
    return latest;
  }

  static BangumiCollectiblesMergePlan planBangumi({
    required List<CollectedBangumi> localCollectibles,
    required List<BangumiCollection> remoteCollections,
    required BangumiSyncPriority priority,
    bool webCalendarDays = false,
  }) {
    final localMap = {
      for (final item in localCollectibles) item.bangumiItem.id: item,
    };
    final remoteMap = <int, BangumiCollection>{};
    for (final item in remoteCollections) {
      final remoteCollectType = item.type.toCollectType();
      if (!remoteCollectType.isCollected) {
        continue;
      }
      remoteMap[item.bangumiId] = item;
    }

    final localOnlyIds = localMap.keys
        .toSet()
        .difference(remoteMap.keys.toSet())
        .toList()
      ..sort();
    final remoteOnlyIds = remoteMap.keys
        .toSet()
        .difference(localMap.keys.toSet())
        .toList()
      ..sort();
    final sharedIds = localMap.keys
        .toSet()
        .intersection(remoteMap.keys.toSet())
        .toList()
      ..sort();
    final mismatchIds = <int>[];
    for (final id in sharedIds) {
      if (localMap[id]!.type != remoteMap[id]!.type.toCollectType().value) {
        mismatchIds.add(id);
      }
    }

    final localOnlyUploads = [
      for (final id in localOnlyIds)
        BangumiUploadMutation(bangumiId: id, type: localMap[id]!.type),
    ];
    final remoteOnlyPuts = [
      for (final id in remoteOnlyIds)
        BangumiLocalMutation(
          collectible: _fromBangumiCollection(remoteMap[id]!),
          changeAction: 1,
        ),
    ];

    final conflictUploads = <BangumiUploadMutation>[];
    final conflictLocalUpdates = <BangumiLocalMutation>[];
    BangumiLocalMutation localUpdate(int id) => BangumiLocalMutation(
          collectible: webCalendarDays
              ? _fromBangumiCollectionKeepingLocalItem(
                    remoteMap[id]!,
                    localMap[id]!,
                  )
              : _fromBangumiCollection(remoteMap[id]!),
          changeAction: 2,
        );
    if (priority == BangumiSyncPriority.localFirst) {
      for (final id in mismatchIds) {
        conflictUploads.add(
          BangumiUploadMutation(bangumiId: id, type: localMap[id]!.type),
        );
      }
    } else if (priority == BangumiSyncPriority.bangumiFirst) {
      for (final id in mismatchIds) {
        conflictLocalUpdates.add(localUpdate(id));
      }
    } else if (priority == BangumiSyncPriority.timeFirst) {
      for (final id in mismatchIds) {
        final local = localMap[id]!;
        final remote = remoteMap[id]!;
        // The website only reports calendar dates in UTC+8.
        final localWins = webCalendarDays
            ? _utc8CalendarDay(local.time) >= _utc8CalendarDay(remote.updatedAt)
            : !local.time.isBefore(remote.updatedAt);
        if (localWins) {
          conflictUploads.add(
            BangumiUploadMutation(bangumiId: id, type: local.type),
          );
        } else {
          conflictLocalUpdates.add(localUpdate(id));
        }
      }
    }

    return BangumiCollectiblesMergePlan(
      localOnlyUploads: localOnlyUploads,
      remoteOnlyPuts: remoteOnlyPuts,
      conflictUploads: conflictUploads,
      conflictLocalUpdates: conflictLocalUpdates,
    );
  }

  static CollectedBangumi _fromBangumiCollection(BangumiCollection remote) {
    final localType = remote.type.toCollectType();
    return CollectedBangumi(
      remote.toBangumiItem(),
      remote.updatedAt,
      localType.value,
    );
  }

  // Web list rows lack the full metadata already stored locally.
  static CollectedBangumi _fromBangumiCollectionKeepingLocalItem(
    BangumiCollection remote,
    CollectedBangumi local,
  ) {
    return CollectedBangumi(
      local.bangumiItem,
      remote.updatedAt,
      remote.type.toCollectType().value,
    );
  }

  static int _utc8CalendarDay(DateTime time) {
    return time.toUtc().add(const Duration(hours: 8)).millisecondsSinceEpoch ~/
        Duration.millisecondsPerDay;
  }

  static CollectedBangumi? _findCollectible(
    List<CollectedBangumi> collectibles,
    int bangumiId,
  ) {
    for (final collectible in collectibles) {
      if (collectible.bangumiItem.id == bangumiId) {
        return collectible;
      }
    }
    return null;
  }

  static CollectedBangumi _copyCollectible(CollectedBangumi collectible) {
    return CollectedBangumi(
      collectible.bangumiItem,
      collectible.time,
      collectible.type,
    );
  }

  CollectSyncMerger._();
}
