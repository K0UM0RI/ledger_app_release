import 'dart:convert';
import '../models/friend.dart';
import '../models/transaction.dart';

class CloudSyncPayload {
  final int schemaVersion;
  final DateTime updatedAt;
  final bool autoArchiveZeroBalance;
  final DateTime? autoArchiveUpdatedAt;
  final Map<String, DateTime> deletedFriends;
  final List<Friend> friends;

  CloudSyncPayload({
    this.schemaVersion = 1,
    required this.updatedAt,
    required this.autoArchiveZeroBalance,
    this.autoArchiveUpdatedAt,
    Map<String, DateTime>? deletedFriends,
    required List<Friend> friends,
  })  : deletedFriends = deletedFriends ?? {},
        friends = friends.map((f) => f.clone()).toList();

  bool get isEmpty => friends.isEmpty && deletedFriends.isEmpty;

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion,
    'updatedAt': updatedAt.toIso8601String(),
    'autoArchiveZeroBalance': autoArchiveZeroBalance,
    if (autoArchiveUpdatedAt != null)
      'autoArchiveUpdatedAt': autoArchiveUpdatedAt!.toIso8601String(),
    'deletedFriends': {
      for (final entry in deletedFriends.entries)
        entry.key: entry.value.toIso8601String(),
    },
    'friends': friends.map((f) => f.toJson()).toList(),
  };

  factory CloudSyncPayload.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic raw) {
      if (raw is String && raw.isNotEmpty) {
        return DateTime.tryParse(raw);
      }
      return null;
    }

    final Map<String, DateTime> parsedDeleted = {};
    final rawDeleted = json['deletedFriends'];
    if (rawDeleted is Map) {
      for (final entry in rawDeleted.entries) {
        final dt = parseDate(entry.value);
        if (entry.key != null && dt != null) {
          parsedDeleted[entry.key.toString()] = dt;
        }
      }
    }

    final rawFriends = json['friends'];
    final List<Friend> parsedFriends = [];
    if (rawFriends is List) {
      for (final item in rawFriends) {
        if (item is Map<String, dynamic>) {
          parsedFriends.add(Friend.fromJson(item));
        } else if (item is Map) {
          parsedFriends.add(Friend.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }

    return CloudSyncPayload(
      schemaVersion: (json['schemaVersion'] as int?) ?? 1,
      updatedAt: parseDate(json['updatedAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      autoArchiveZeroBalance:
          (json['autoArchiveZeroBalance'] as bool?) ?? true,
      autoArchiveUpdatedAt: parseDate(json['autoArchiveUpdatedAt']),
      deletedFriends: parsedDeleted,
      friends: parsedFriends,
    );
  }

  static CloudSyncPayload parseJsonString(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('Cloud sync payload is empty.');
    }
    final decoded = jsonDecode(trimmed);
    if (decoded is Map<String, dynamic>) {
      return CloudSyncPayload.fromJson(decoded);
    }
    if (decoded is Map) {
      return CloudSyncPayload.fromJson(Map<String, dynamic>.from(decoded));
    }
    if (decoded is List) {
      final friends = <Friend>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          friends.add(Friend.fromJson(item));
        } else if (item is Map) {
          friends.add(Friend.fromJson(Map<String, dynamic>.from(item)));
        }
      }
      return CloudSyncPayload(
        schemaVersion: 1,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(0),
        autoArchiveZeroBalance: true,
        friends: friends,
      );
    }
    throw const FormatException('Invalid cloud sync payload format.');
  }
}

class _MergedFriendCandidate {
  Friend? local;
  Friend? remote;
  final Set<String> allIds = {};

  String get canonicalId => local?.id ?? remote!.id;
}

class LedgerSyncMerger {
  static const Duration tombstoneRetention = Duration(days: 180);

  /// Deterministically merges [local] and [remote] ledger states without data loss:
  /// - New transactions are unioned by [Transaction.id].
  /// - Concurrent corrections pick the newer [Transaction.updatedAt] while keeping
  ///   any superseded edit in [Transaction.editHistory].
  /// - Same-name friends created offline on two devices unify into one record.
  /// - Friend deletions propagate via tombstones unless a transaction newer than
  ///   `deletedAt` exists on either device.
  static CloudSyncPayload merge({
    required CloudSyncPayload local,
    required CloudSyncPayload remote,
    DateTime? now,
  }) {
    final DateTime referenceNow = now ?? DateTime.now();
    final DateTime cutoff = referenceNow.subtract(tombstoneRetention);

    // 1. Union tombstones, keeping newer deletedAt per friendId and pruning stale entries.
    final Map<String, DateTime> mergedTombstones = {};
    void addTombstones(Map<String, DateTime> source) {
      for (final entry in source.entries) {
        if (entry.value.isBefore(cutoff)) continue;
        final existing = mergedTombstones[entry.key];
        if (existing == null || entry.value.isAfter(existing)) {
          mergedTombstones[entry.key] = entry.value;
        }
      }
    }

    addTombstones(local.deletedFriends);
    addTombstones(remote.deletedFriends);

    // 2. Match friends by ID first, then unify unmatched same-name friends.
    final List<_MergedFriendCandidate> candidates = [];
    final Map<String, _MergedFriendCandidate> byId = {};

    for (final lf in local.friends) {
      final candidate = _MergedFriendCandidate()
        ..local = lf
        ..allIds.add(lf.id);
      candidates.add(candidate);
      byId[lf.id] = candidate;
    }

    final Map<String, _MergedFriendCandidate> unmatchedLocalByName = {
      for (final c in candidates) c.local!.name.trim().toLowerCase(): c,
    };

    for (final rf in remote.friends) {
      final existingById = byId[rf.id];
      if (existingById != null) {
        existingById.remote = rf;
        existingById.allIds.add(rf.id);
        unmatchedLocalByName.remove(existingById.local!.name.trim().toLowerCase());
        continue;
      }

      final normalizedName = rf.name.trim().toLowerCase();
      final existingByName = unmatchedLocalByName[normalizedName];
      if (existingByName != null && existingByName.remote == null) {
        existingByName.remote = rf;
        existingByName.allIds.add(rf.id);
        byId[rf.id] = existingByName;
        unmatchedLocalByName.remove(normalizedName);
        continue;
      }

      final candidate = _MergedFriendCandidate()
        ..remote = rf
        ..allIds.add(rf.id);
      candidates.add(candidate);
      byId[rf.id] = candidate;
    }

    // 3. Resolve autoArchiveZeroBalance preference (newer timestamp wins).
    final bool mergedAutoArchive;
    final DateTime? mergedAutoArchiveUpdatedAt;
    if (local.autoArchiveUpdatedAt != null &&
        remote.autoArchiveUpdatedAt != null) {
      if (remote.autoArchiveUpdatedAt!.isAfter(local.autoArchiveUpdatedAt!)) {
        mergedAutoArchive = remote.autoArchiveZeroBalance;
        mergedAutoArchiveUpdatedAt = remote.autoArchiveUpdatedAt;
      } else {
        mergedAutoArchive = local.autoArchiveZeroBalance;
        mergedAutoArchiveUpdatedAt = local.autoArchiveUpdatedAt;
      }
    } else if (remote.autoArchiveUpdatedAt != null) {
      mergedAutoArchive = remote.autoArchiveZeroBalance;
      mergedAutoArchiveUpdatedAt = remote.autoArchiveUpdatedAt;
    } else if (local.autoArchiveUpdatedAt != null) {
      mergedAutoArchive = local.autoArchiveZeroBalance;
      mergedAutoArchiveUpdatedAt = local.autoArchiveUpdatedAt;
    } else {
      mergedAutoArchive = local.autoArchiveZeroBalance;
      mergedAutoArchiveUpdatedAt = null;
    }

    // 4. Merge each friend candidate, applying tombstones and transaction union.
    final List<Friend> mergedFriends = [];
    for (final candidate in candidates) {
      final localFriend = candidate.local;
      final remoteFriend = candidate.remote;

      DateTime? deletedAt;
      for (final id in candidate.allIds) {
        final t = mergedTombstones[id];
        if (t != null && (deletedAt == null || t.isAfter(deletedAt))) {
          deletedAt = t;
        }
      }

      final List<Transaction> mergedTxs = _mergeTransactions(
        localFriend?.transactions ?? const [],
        remoteFriend?.transactions ?? const [],
      );

      final DateTime? latestTxActivity = _latestTransactionActivity(mergedTxs);

      if (deletedAt != null) {
        if (latestTxActivity != null && latestTxActivity.isAfter(deletedAt)) {
          // A newer transaction was added after deletion — keep the friend
          // so financial history is never silently lost.
          for (final id in candidate.allIds) {
            mergedTombstones.remove(id);
          }
        } else {
          continue;
        }
      }

      final Friend metaSource;
      if (localFriend != null && remoteFriend != null) {
        metaSource = remoteFriend.updatedAt.isAfter(localFriend.updatedAt)
            ? remoteFriend
            : localFriend;
      } else {
        metaSource = localFriend ?? remoteFriend!;
      }

      DateTime mergedUpdatedAt = metaSource.updatedAt;
      if (latestTxActivity != null && latestTxActivity.isAfter(mergedUpdatedAt)) {
        mergedUpdatedAt = latestTxActivity;
      }

      final mergedFriend = Friend.fromJson({
        'id': candidate.canonicalId,
        'name': metaSource.name,
        'emoji': metaSource.emoji,
        'amountOwed': 0.0,
        'isArchived': metaSource.isArchived,
        'isManuallyUnarchived': metaSource.isManuallyUnarchived,
        'updatedAt': mergedUpdatedAt.toIso8601String(),
        'transactions': mergedTxs.map((t) => t.toJson()).toList(),
      });

      mergedFriend.recalculateBalance();

      // Enforce auto-archive invariants after recalculating balance.
      if (!mergedFriend.hasZeroBalance) {
        mergedFriend.isArchived = false;
        mergedFriend.isManuallyUnarchived = false;
      } else if (mergedAutoArchive && !mergedFriend.isManuallyUnarchived) {
        mergedFriend.isArchived = true;
      }

      mergedFriends.add(mergedFriend);
    }

    // 5. Compute latest updatedAt across merged state.
    DateTime mergedPayloadUpdatedAt = local.updatedAt.isAfter(remote.updatedAt)
        ? local.updatedAt
        : remote.updatedAt;
    if (mergedPayloadUpdatedAt.millisecondsSinceEpoch == 0) {
      mergedPayloadUpdatedAt = referenceNow;
    }

    return CloudSyncPayload(
      schemaVersion: 1,
      updatedAt: mergedPayloadUpdatedAt,
      autoArchiveZeroBalance: mergedAutoArchive,
      autoArchiveUpdatedAt: mergedAutoArchiveUpdatedAt,
      deletedFriends: mergedTombstones,
      friends: mergedFriends,
    );
  }

  static DateTime? _latestTransactionActivity(List<Transaction> txs) {
    if (txs.isEmpty) return null;
    DateTime latest = txs.first.date.isAfter(txs.first.updatedAt)
        ? txs.first.date
        : txs.first.updatedAt;
    for (final tx in txs.skip(1)) {
      if (tx.date.isAfter(latest)) latest = tx.date;
      if (tx.updatedAt.isAfter(latest)) latest = tx.updatedAt;
    }
    return latest;
  }

  static List<Transaction> _mergeTransactions(
    List<Transaction> localTxs,
    List<Transaction> remoteTxs,
  ) {
    final Map<String, Transaction> byId = {};

    for (final ltx in localTxs) {
      byId[ltx.id] = ltx.clone();
    }

    for (final rtx in remoteTxs) {
      final existing = byId[rtx.id];
      if (existing == null) {
        byId[rtx.id] = rtx.clone();
      } else {
        byId[rtx.id] = _mergeTransactionPair(existing, rtx);
      }
    }

    final indexed = byId.values.toList().asMap().entries.toList()
      ..sort((a, b) {
        final cmp = a.value.date.compareTo(b.value.date);
        return cmp != 0 ? cmp : a.key.compareTo(b.key);
      });

    return indexed.map((e) => e.value).toList();
  }

  static Transaction _mergeTransactionPair(
    Transaction localTx,
    Transaction remoteTx,
  ) {
    final bool remoteWins = remoteTx.updatedAt.isAfter(localTx.updatedAt);
    final Transaction winner = remoteWins ? remoteTx : localTx;
    final Transaction loser = remoteWins ? localTx : remoteTx;

    final Map<String, TransactionEdit> dedupedHistory = {};
    void addEdits(List<TransactionEdit> edits) {
      for (final edit in edits) {
        final key =
            '${edit.editedAt.toUtc().microsecondsSinceEpoch}_${edit.previousAmount.toStringAsFixed(2)}_${edit.previousReason}';
        dedupedHistory.putIfAbsent(key, () => edit.clone());
      }
    }

    addEdits(localTx.editHistory);
    addEdits(remoteTx.editHistory);

    final bool hasValueConflict =
        (winner.amount - loser.amount).abs() >= 0.0001 ||
        winner.reason != loser.reason;
    if (hasValueConflict) {
      final alreadyRecorded = dedupedHistory.values.any(
        (e) =>
            (e.previousAmount - loser.amount).abs() < 0.0001 &&
            e.previousReason == loser.reason,
      );
      if (!alreadyRecorded) {
        final supersededEdit = TransactionEdit(
          previousAmount: loser.amount,
          previousReason: loser.reason,
          editedAt: loser.updatedAt,
          editNote: 'Superseded during multi-device sync',
        );
        final key =
            '${supersededEdit.editedAt.toUtc().microsecondsSinceEpoch}_${supersededEdit.previousAmount.toStringAsFixed(2)}_${supersededEdit.previousReason}';
        dedupedHistory.putIfAbsent(key, () => supersededEdit);
      }
    }

    final sortedHistory = dedupedHistory.values.toList()
      ..sort((a, b) => a.editedAt.compareTo(b.editedAt));

    final DateTime mergedUpdatedAt = winner.updatedAt.isAfter(loser.updatedAt)
        ? winner.updatedAt
        : loser.updatedAt;

    return Transaction(
      id: winner.id,
      amount: winner.amount,
      date: winner.date,
      reason: winner.reason,
      editHistory: sortedHistory,
      updatedAt: mergedUpdatedAt,
    );
  }
}
