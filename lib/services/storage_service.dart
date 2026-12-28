import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../models/friend.dart';

/*NOTES:
- The OS assigns a random protected allowed folder for each app.
- async/await: on mobile, finding a path requires IPC (inter process communication)
  call to the OS. Await pauses this function until the OS replies,
  while keeping the rest of the app running.
- Future<T>: placeholder for a single value of type T that will be available in the future.
  Used for handling asynchronous operations such as fetching data.
*/

int _atomicTempSeq = 0;
final Map<String, Future<void>> _atomicWriteLocks = {};

Future<void> _atomicWriteString(File targetFile, String contents) {
  final key = targetFile.path;
  final previous = _atomicWriteLocks[key] ?? Future<void>.value();
  late final Future<void> current;
  current = previous.catchError((_) {}).then((_) async {
    final tmpFile = File('$key.${_atomicTempSeq++}.tmp');
    final bakFile = File('$key.bak');
    try {
      tmpFile.writeAsStringSync(contents, flush: true);
      if (targetFile.existsSync()) {
        try {
          targetFile.copySync(bakFile.path);
        } catch (_) {}
      }
      try {
        tmpFile.renameSync(targetFile.path);
      } on FileSystemException {
        tmpFile.copySync(targetFile.path);
      }
    } finally {
      try {
        if (tmpFile.existsSync()) {
          tmpFile.deleteSync();
        }
      } catch (_) {}
    }
  });
  _atomicWriteLocks[key] = current;
  current.whenComplete(() {
    if (identical(_atomicWriteLocks[key], current)) {
      _atomicWriteLocks.remove(key);
    }
  });
  return current;
}

class FriendStorage {
  final Future<Directory> Function()? _directoryProvider;

  FriendStorage({Future<Directory> Function()? directoryProvider})
    : _directoryProvider = directoryProvider;

  Future<Directory> _getDirectory() {
    final provider = _directoryProvider;
    return provider != null ? provider() : getApplicationDocumentsDirectory();
  }

  Future<void> _appendErrorLog(String source, Object error) async {
    try {
      final directory = await _getDirectory();
      final logFile = File('${directory.path}/app_errors.log');
      final line = '[${DateTime.now().toIso8601String()}] $source: $error\n';
      await logFile.writeAsString(line, mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  Future<String> get _localPath async {
    final directory = await _getDirectory();
    return directory.path;
  }

  Future<File> get _localFile async {
    final path = await _localPath;
    return File('$path/friends_data.json');
  }

  Future<List<Friend>> readFile() async {
    final file = await _localFile;
    try {
      if (!await file.exists()) {
        return [];
      }

      final contents = await file.readAsString();
      final List<dynamic> jsonList = jsonDecode(contents);

      return jsonList
          .map((json) => Friend.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      await _appendErrorLog('FriendStorage.readFile', e);
      // Recover automatically from the last known good backup file.
      final bakFile = File('${file.path}.bak');
      try {
        if (await bakFile.exists()) {
          final bakContents = await bakFile.readAsString();
          final List<dynamic> bakList = jsonDecode(bakContents);
          final recovered = bakList
              .map((json) => Friend.fromJson(json as Map<String, dynamic>))
              .toList();
          await _atomicWriteString(file, bakContents);
          return recovered;
        }
      } catch (bakError) {
        await _appendErrorLog('FriendStorage.readFile.bakRecovery', bakError);
      }
      return [];
    }
  }

  Future<File> writeToFile(List<Friend> friends) async {
    try {
      final file = await _localFile;
      String jsonString = jsonEncode(friends.map((f) => f.toJson()).toList());
      await _atomicWriteString(file, jsonString);
      return file;
    } catch (e) {
      await _appendErrorLog('FriendStorage.writeToFile', e);
      rethrow;
    }
  }

  Future<String> exportBackup(List<Friend> friends) async {
    try {
      final path = await _localPath;
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      final file = File('$path/ledger_backup_$stamp.json');
      final jsonString = jsonEncode(friends.map((f) => f.toJson()).toList());
      await file.writeAsString(jsonString, flush: true);
      return file.path;
    } catch (e) {
      await _appendErrorLog('FriendStorage.exportBackup', e);
      rethrow;
    }
  }

  /// Validates a raw JSON string and returns parsed `List<Friend>` if valid.
  /// Throws FormatException if invalid.
  static List<Friend> parseBackupJson(String rawJson) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      throw FormatException('JSON text is empty.');
    }

    final dynamic decoded = jsonDecode(trimmed);
    final List<dynamic> list;

    if (decoded is List) {
      list = decoded;
    } else if (decoded is Map &&
        decoded.containsKey('friends') &&
        decoded['friends'] is List) {
      list = decoded['friends'] as List;
    } else {
      throw FormatException('JSON content must be a list of friends.');
    }

    List<Friend> parsedFriends = [];
    for (int i = 0; i < list.length; i++) {
      final item = list[i];
      if (item is! Map) {
        throw FormatException('Item #${i + 1} is not a valid object.');
      }
      final mapItem = Map<String, dynamic>.from(item);
      if (!mapItem.containsKey('name')) {
        throw FormatException('Item #${i + 1} is missing a "name" field.');
      }
      parsedFriends.add(Friend.fromJson(mapItem));
    }

    return parsedFriends;
  }

  /// Imports backup list into app storage.
  /// If [merge] is true, existing friends with matching names are merged.
  /// If [merge] is false, current data is replaced.
  Future<File> importBackupJson(String rawJson, {bool merge = false}) async {
    try {
      final newFriends = parseBackupJson(rawJson);
      if (!merge) {
        return writeToFile(newFriends);
      }

      final existingFriends = await readFile();
      final Map<String, Friend> friendMap = {
        for (var f in existingFriends) f.name.toLowerCase(): f,
      };

      for (var imported in newFriends) {
        final key = imported.name.toLowerCase();
        if (friendMap.containsKey(key)) {
          final existing = friendMap[key]!;
          bool added = false;
          for (var tx in imported.transactions) {
            bool exists = existing.transactions.any(
              (eTx) =>
                  eTx.id == tx.id ||
                  (eTx.amount == tx.amount &&
                      eTx.reason == tx.reason &&
                      eTx.date.isAtSameMomentAs(tx.date)),
            );
            if (!exists) {
              existing.addTransaction(tx);
              added = true;
            }
          }
          if (added) {
            existing.recalculateBalance();
          }
        } else {
          friendMap[key] = imported;
        }
      }

      return writeToFile(friendMap.values.toList());
    } catch (e) {
      await _appendErrorLog('FriendStorage.importBackupJson', e);
      rethrow;
    }
  }
}

class SettingsStorage {
  final Future<Directory> Function()? _directoryProvider;

  SettingsStorage({Future<Directory> Function()? directoryProvider})
    : _directoryProvider = directoryProvider;

  Future<Directory> _getDirectory() {
    final provider = _directoryProvider;
    return provider != null ? provider() : getApplicationDocumentsDirectory();
  }

  Future<void> _appendErrorLog(String source, Object error) async {
    try {
      final directory = await _getDirectory();
      final logFile = File('${directory.path}/app_errors.log');
      final line = '[${DateTime.now().toIso8601String()}] $source: $error\n';
      await logFile.writeAsString(line, mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  Future<String> get _localPath async {
    final directory = await _getDirectory();
    return directory.path;
  }

  Future<File> get _localFile async {
    final path = await _localPath;
    return File('$path/settings.json');
  }

  static final Map<String, Future<void>> _settingsUpdateLocks = {};

  Future<Map<String, dynamic>> _readSettingsMapUnlocked(File file) async {
    try {
      if (!await file.exists()) return {};

      final contents = await file.readAsString();
      final decoded = jsonDecode(contents);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      return {};
    } catch (e) {
      await _appendErrorLog('SettingsStorage._readSettingsMap', e);
      final bakFile = File('${file.path}.bak');
      try {
        if (await bakFile.exists()) {
          final bakContents = await bakFile.readAsString();
          final decoded = jsonDecode(bakContents);
          if (decoded is Map<String, dynamic>) {
            await _atomicWriteString(file, bakContents);
            return decoded;
          }
        }
      } catch (bakError) {
        await _appendErrorLog('SettingsStorage._readSettingsMap.bak', bakError);
      }
      return {};
    }
  }

  Future<Map<String, dynamic>> _readSettingsMap() async {
    try {
      final file = await _localFile;
      return await _readSettingsMapUnlocked(file);
    } catch (e) {
      await _appendErrorLog('SettingsStorage._readSettingsMap', e);
      return {};
    }
  }

  /// Serializes read-modify-write mutations per settings file so concurrent
  /// writes (e.g. toggling auto-check while an update check persists its result)
  /// never clobber each other.
  Future<void> _updateSettings(
    String source,
    void Function(Map<String, dynamic> map) mutate,
  ) async {
    File file;
    try {
      file = await _localFile;
    } catch (e) {
      await _appendErrorLog(source, e);
      return;
    }

    final key = file.path;
    final previous = _settingsUpdateLocks[key] ?? Future<void>.value();
    late final Future<void> current;
    current = previous.catchError((_) {}).then((_) async {
      try {
        final map = await _readSettingsMapUnlocked(file);
        mutate(map);
        await _atomicWriteString(file, jsonEncode(map));
      } catch (e) {
        await _appendErrorLog(source, e);
      }
    });
    _settingsUpdateLocks[key] = current;
    try {
      await current;
    } finally {
      if (identical(_settingsUpdateLocks[key], current)) {
        _settingsUpdateLocks.remove(key);
      }
    }
  }

  // LOAD: Returns true if Dark Mode was on, false otherwise
  Future<bool> readDarkMode() async {
    final map = await _readSettingsMap();
    return (map['isDark'] as bool?) ?? false;
  }

  // SAVE: Writes the boolean to disk
  Future<void> writeDarkMode(bool isDark) {
    return _updateSettings('SettingsStorage.writeDarkMode', (map) {
      map['isDark'] = isDark;
    });
  }

  // LOAD: Returns true if auto-archive for 0 balance friends is on (defaults to true)
  Future<bool> readAutoArchiveZeroBalance() async {
    final map = await _readSettingsMap();
    return (map['autoArchiveZeroBalance'] as bool?) ?? true;
  }

  // SAVE: Writes the auto-archive setting to disk
  Future<void> writeAutoArchiveZeroBalance(bool autoArchive) {
    return _updateSettings('SettingsStorage.writeAutoArchiveZeroBalance', (
      map,
    ) {
      map['autoArchiveZeroBalance'] = autoArchive;
    });
  }

  // LOAD: Returns last time user checked for updates, or null if never
  Future<DateTime?> readLastUpdateCheckAt() async {
    final map = await _readSettingsMap();
    final raw = map['lastUpdateCheckAt'];
    if (raw is String && raw.isNotEmpty) {
      return DateTime.tryParse(raw);
    }
    return null;
  }

  // SAVE: Persists the last update check timestamp atomically
  Future<void> writeLastUpdateCheckAt(DateTime timestamp) {
    return _updateSettings('SettingsStorage.writeLastUpdateCheckAt', (map) {
      map['lastUpdateCheckAt'] = timestamp.toIso8601String();
    });
  }

  // LOAD: Returns true if automatic update checks are enabled (opt-in, defaults to false)
  Future<bool> readAutoCheckUpdates() async {
    final map = await _readSettingsMap();
    return (map['autoCheckUpdates'] as bool?) ?? false;
  }

  // SAVE: Persists the opt-in automatic update check preference
  Future<void> writeAutoCheckUpdates(bool enabled) {
    return _updateSettings('SettingsStorage.writeAutoCheckUpdates', (map) {
      map['autoCheckUpdates'] = enabled;
    });
  }

  // LOAD: Returns cached available update version string, or null if none
  Future<String?> readAvailableUpdateVersion() async {
    final map = await _readSettingsMap();
    final raw = map['availableUpdateVersion'];
    if (raw is String && raw.trim().isNotEmpty) {
      return raw.trim();
    }
    return null;
  }

  // SAVE: Persists or clears the cached available update version
  Future<void> writeAvailableUpdateVersion(String? version) {
    return _updateSettings('SettingsStorage.writeAvailableUpdateVersion', (
      map,
    ) {
      if (version != null && version.trim().isNotEmpty) {
        map['availableUpdateVersion'] = version.trim();
      } else {
        map.remove('availableUpdateVersion');
      }
    });
  }
}

class SyncMetadata {
  final String? connectedEmail;
  final bool autoSyncEnabled;
  final bool hasCompletedInitialSync;
  final bool hasPendingLocalChanges;
  final DateTime? lastSyncedAt;
  final DateTime? lastRemoteModifiedTime;
  final DateTime? lastSnapshotAt;
  final DateTime? autoArchiveUpdatedAt;
  final Map<String, DateTime> deletedFriends;

  const SyncMetadata({
    this.connectedEmail,
    this.autoSyncEnabled = true,
    this.hasCompletedInitialSync = false,
    this.hasPendingLocalChanges = false,
    this.lastSyncedAt,
    this.lastRemoteModifiedTime,
    this.lastSnapshotAt,
    this.autoArchiveUpdatedAt,
    this.deletedFriends = const {},
  });

  SyncMetadata copyWith({
    String? connectedEmail,
    bool clearConnectedEmail = false,
    bool? autoSyncEnabled,
    bool? hasCompletedInitialSync,
    bool? hasPendingLocalChanges,
    DateTime? lastSyncedAt,
    bool clearLastSyncedAt = false,
    DateTime? lastRemoteModifiedTime,
    bool clearLastRemoteModifiedTime = false,
    DateTime? lastSnapshotAt,
    bool clearLastSnapshotAt = false,
    DateTime? autoArchiveUpdatedAt,
    bool clearAutoArchiveUpdatedAt = false,
    Map<String, DateTime>? deletedFriends,
  }) {
    return SyncMetadata(
      connectedEmail: clearConnectedEmail
          ? null
          : (connectedEmail ?? this.connectedEmail),
      autoSyncEnabled: autoSyncEnabled ?? this.autoSyncEnabled,
      hasCompletedInitialSync:
          hasCompletedInitialSync ?? this.hasCompletedInitialSync,
      hasPendingLocalChanges:
          hasPendingLocalChanges ?? this.hasPendingLocalChanges,
      lastSyncedAt: clearLastSyncedAt
          ? null
          : (lastSyncedAt ?? this.lastSyncedAt),
      lastRemoteModifiedTime: clearLastRemoteModifiedTime
          ? null
          : (lastRemoteModifiedTime ?? this.lastRemoteModifiedTime),
      lastSnapshotAt: clearLastSnapshotAt
          ? null
          : (lastSnapshotAt ?? this.lastSnapshotAt),
      autoArchiveUpdatedAt: clearAutoArchiveUpdatedAt
          ? null
          : (autoArchiveUpdatedAt ?? this.autoArchiveUpdatedAt),
      deletedFriends:
          deletedFriends ?? Map<String, DateTime>.from(this.deletedFriends),
    );
  }

  Map<String, dynamic> toJson() => {
    if (connectedEmail != null) 'connectedEmail': connectedEmail,
    'autoSyncEnabled': autoSyncEnabled,
    'hasCompletedInitialSync': hasCompletedInitialSync,
    'hasPendingLocalChanges': hasPendingLocalChanges,
    if (lastSyncedAt != null) 'lastSyncedAt': lastSyncedAt!.toIso8601String(),
    if (lastRemoteModifiedTime != null)
      'lastRemoteModifiedTime': lastRemoteModifiedTime!.toIso8601String(),
    if (lastSnapshotAt != null)
      'lastSnapshotAt': lastSnapshotAt!.toIso8601String(),
    if (autoArchiveUpdatedAt != null)
      'autoArchiveUpdatedAt': autoArchiveUpdatedAt!.toIso8601String(),
    'deletedFriends': {
      for (final entry in deletedFriends.entries)
        entry.key: entry.value.toIso8601String(),
    },
  };

  factory SyncMetadata.fromJson(Map<String, dynamic> json) {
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

    final rawEmail = json['connectedEmail'];
    final email = (rawEmail is String && rawEmail.trim().isNotEmpty)
        ? rawEmail.trim()
        : null;

    return SyncMetadata(
      connectedEmail: email,
      autoSyncEnabled: (json['autoSyncEnabled'] as bool?) ?? true,
      hasCompletedInitialSync:
          (json['hasCompletedInitialSync'] as bool?) ?? false,
      hasPendingLocalChanges:
          (json['hasPendingLocalChanges'] as bool?) ?? false,
      lastSyncedAt: parseDate(json['lastSyncedAt']),
      lastRemoteModifiedTime: parseDate(json['lastRemoteModifiedTime']),
      lastSnapshotAt: parseDate(json['lastSnapshotAt']),
      autoArchiveUpdatedAt: parseDate(json['autoArchiveUpdatedAt']),
      deletedFriends: parsedDeleted,
    );
  }
}

class SyncMetadataStorage {
  final Future<Directory> Function()? _directoryProvider;

  SyncMetadataStorage({Future<Directory> Function()? directoryProvider})
    : _directoryProvider = directoryProvider;

  Future<Directory> _getDirectory() {
    final provider = _directoryProvider;
    return provider != null ? provider() : getApplicationDocumentsDirectory();
  }

  Future<void> _appendErrorLog(String source, Object error) async {
    try {
      final directory = await _getDirectory();
      final logFile = File('${directory.path}/app_errors.log');
      final line = '[${DateTime.now().toIso8601String()}] $source: $error\n';
      await logFile.writeAsString(line, mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  Future<File> get _localFile async {
    final directory = await _getDirectory();
    return File('${directory.path}/sync_meta.json');
  }

  Future<SyncMetadata> read() async {
    final file = await _localFile;
    try {
      if (!await file.exists()) {
        return const SyncMetadata();
      }
      final contents = await file.readAsString();
      final decoded = jsonDecode(contents);
      if (decoded is Map<String, dynamic>) {
        return SyncMetadata.fromJson(decoded);
      }
      if (decoded is Map) {
        return SyncMetadata.fromJson(Map<String, dynamic>.from(decoded));
      }
      return const SyncMetadata();
    } catch (e) {
      await _appendErrorLog('SyncMetadataStorage.read', e);
      final bakFile = File('${file.path}.bak');
      try {
        if (await bakFile.exists()) {
          final bakContents = await bakFile.readAsString();
          final decoded = jsonDecode(bakContents);
          if (decoded is Map) {
            final recovered = SyncMetadata.fromJson(
              Map<String, dynamic>.from(decoded),
            );
            await _atomicWriteString(file, bakContents);
            return recovered;
          }
        }
      } catch (bakError) {
        await _appendErrorLog('SyncMetadataStorage.read.bak', bakError);
      }
      return const SyncMetadata();
    }
  }

  Future<void> write(SyncMetadata metadata) async {
    try {
      final file = await _localFile;
      await _atomicWriteString(file, jsonEncode(metadata.toJson()));
    } catch (e) {
      await _appendErrorLog('SyncMetadataStorage.write', e);
      rethrow;
    }
  }
}
