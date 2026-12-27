import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../models/friend.dart';
import 'drive_sync_merger.dart';
import 'storage_service.dart';

enum DriveSyncStatus {
  disconnected,
  syncing,
  synced,
  pendingOffline,
  error,
}

class DriveAppDataFile {
  final String id;
  final String name;
  final DateTime modifiedTime;

  const DriveAppDataFile({
    required this.id,
    required this.name,
    required this.modifiedTime,
  });
}

class DriveSnapshotInfo {
  final String fileId;
  final String name;
  final DateTime createdAt;
  final String reason;

  const DriveSnapshotInfo({
    required this.fileId,
    required this.name,
    required this.createdAt,
    required this.reason,
  });
}

class SyncNetworkException implements Exception {
  final String message;
  const SyncNetworkException(this.message);

  @override
  String toString() => message;
}

class SyncAuthException implements Exception {
  final String message;
  const SyncAuthException(this.message);

  @override
  String toString() => message;
}

abstract class GoogleAuthProvider {
  String? get currentUserEmail;
  Future<String?> signInSilently();
  Future<String?> signInInteractive();
  Future<void> signOut();
  Future<Map<String, String>?> getAuthHeaders({bool forceRefresh = false});
}

class GoogleSignInAuthProvider implements GoogleAuthProvider {
  static const String driveAppDataScope =
      'https://www.googleapis.com/auth/drive.appdata';

  final GoogleSignIn _googleSignIn;

  GoogleSignInAuthProvider({GoogleSignIn? googleSignIn})
      : _googleSignIn = googleSignIn ??
            GoogleSignIn(scopes: const <String>[driveAppDataScope]);

  @override
  String? get currentUserEmail => _googleSignIn.currentUser?.email;

  @override
  Future<String?> signInSilently() async {
    try {
      final account = await _googleSignIn.signInSilently();
      return account?.email;
    } on SocketException catch (e) {
      throw SyncNetworkException('Offline: ${e.message}');
    }
  }

  @override
  Future<String?> signInInteractive() async {
    final account = await _googleSignIn.signIn();
    return account?.email;
  }

  @override
  Future<void> signOut() async {
    await _googleSignIn.signOut();
  }

  @override
  Future<Map<String, String>?> getAuthHeaders({
    bool forceRefresh = false,
  }) async {
    GoogleSignInAccount? account = _googleSignIn.currentUser;
    account ??= await _googleSignIn.signInSilently();
    if (account == null) return null;
    if (forceRefresh) {
      await account.clearAuthCache();
    }
    return account.authHeaders;
  }
}

abstract class DriveAppDataTransport {
  Future<List<DriveAppDataFile>> listFiles();
  Future<String> downloadFileText(String fileId);
  Future<DriveAppDataFile> uploadFileText({
    String? existingFileId,
    required String name,
    required String jsonContent,
  });
  Future<void> deleteFile(String fileId);
}

class HttpDriveAppDataTransport implements DriveAppDataTransport {
  static const String _filesEndpoint = 'https://www.googleapis.com/drive/v3/files';
  static const String _uploadEndpoint =
      'https://www.googleapis.com/upload/drive/v3/files';
  static const Duration _timeout = Duration(seconds: 20);

  final GoogleAuthProvider _authProvider;

  HttpDriveAppDataTransport(this._authProvider);

  Future<Map<String, String>> _requireHeaders({
    bool forceRefresh = false,
  }) async {
    final headers = await _authProvider.getAuthHeaders(
      forceRefresh: forceRefresh,
    );
    if (headers == null || headers.isEmpty) {
      throw const SyncAuthException('Google session expired. Please sign in again.');
    }
    return headers;
  }

  Future<T> _withAuthRetry<T>(
    Future<T> Function(Map<String, String> headers) action,
  ) async {
    try {
      final headers = await _requireHeaders();
      return await action(headers);
    } on _UnauthorizedException {
      final refreshedHeaders = await _requireHeaders(forceRefresh: true);
      return await action(refreshedHeaders);
    } on SocketException catch (e) {
      throw SyncNetworkException('No internet connection: ${e.message}');
    } on HandshakeException catch (e) {
      throw SyncNetworkException('Network handshake failed: ${e.message}');
    } on TimeoutException {
      throw const SyncNetworkException('Google Drive request timed out.');
    }
  }

  void _applyHeaders(HttpClientRequest request, Map<String, String> headers) {
    headers.forEach((key, value) {
      request.headers.set(key, value);
    });
    request.headers.set('User-Agent', 'LedgerApp');
  }

  void _checkStatus(HttpClientResponse response, String body, String action) {
    if (response.statusCode == 401) {
      throw const _UnauthorizedException();
    }
    if (response.statusCode >= 500) {
      throw SyncNetworkException(
        'Google Drive temporarily unavailable (${response.statusCode}).',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'Drive $action failed (${response.statusCode}): $body',
      );
    }
  }

  @override
  Future<List<DriveAppDataFile>> listFiles() {
    return _withAuthRetry((headers) async {
      final client = HttpClient()..connectionTimeout = _timeout;
      try {
        final uri = Uri.parse(_filesEndpoint).replace(
          queryParameters: {
            'spaces': 'appDataFolder',
            'pageSize': '100',
            'fields': 'files(id,name,modifiedTime)',
            'orderBy': 'modifiedTime desc',
          },
        );
        final request = await client.getUrl(uri).timeout(_timeout);
        _applyHeaders(request, headers);
        final response = await request.close().timeout(_timeout);
        final body = await response.transform(utf8.decoder).join().timeout(_timeout);
        _checkStatus(response, body, 'listFiles');

        final decoded = jsonDecode(body) as Map<String, dynamic>;
        final rawFiles = decoded['files'] as List<dynamic>? ?? const [];
        return rawFiles.whereType<Map>().map((item) {
          final map = Map<String, dynamic>.from(item);
          return DriveAppDataFile(
            id: (map['id'] as String?) ?? '',
            name: (map['name'] as String?) ?? '',
            modifiedTime:
                DateTime.tryParse((map['modifiedTime'] as String?) ?? '') ??
                DateTime.fromMillisecondsSinceEpoch(0),
          );
        }).where((f) => f.id.isNotEmpty).toList();
      } finally {
        client.close();
      }
    });
  }

  @override
  Future<String> downloadFileText(String fileId) {
    return _withAuthRetry((headers) async {
      final client = HttpClient()..connectionTimeout = _timeout;
      try {
        final uri = Uri.parse('$_filesEndpoint/$fileId').replace(
          queryParameters: {'alt': 'media'},
        );
        final request = await client.getUrl(uri).timeout(_timeout);
        _applyHeaders(request, headers);
        final response = await request.close().timeout(_timeout);
        final body = await response.transform(utf8.decoder).join().timeout(_timeout);
        _checkStatus(response, body, 'downloadFileText');
        return body;
      } finally {
        client.close();
      }
    });
  }

  @override
  Future<DriveAppDataFile> uploadFileText({
    String? existingFileId,
    required String name,
    required String jsonContent,
  }) {
    return _withAuthRetry((headers) async {
      final client = HttpClient()..connectionTimeout = _timeout;
      try {
        final boundary =
            'ledger_sync_${DateTime.now().microsecondsSinceEpoch}';
        final metadata = jsonEncode({
          'name': name,
          if (existingFileId == null) 'parents': ['appDataFolder'],
          'mimeType': 'application/json',
        });

        final multipartBody = StringBuffer()
          ..write('--$boundary\r\n')
          ..write('Content-Type: application/json; charset=UTF-8\r\n\r\n')
          ..write('$metadata\r\n')
          ..write('--$boundary\r\n')
          ..write('Content-Type: application/json; charset=UTF-8\r\n\r\n')
          ..write('$jsonContent\r\n')
          ..write('--$boundary--\r\n');
        final bodyBytes = utf8.encode(multipartBody.toString());

        final Uri uri;
        final HttpClientRequest request;
        if (existingFileId != null && existingFileId.isNotEmpty) {
          uri = Uri.parse('$_uploadEndpoint/$existingFileId').replace(
            queryParameters: {
              'uploadType': 'multipart',
              'fields': 'id,name,modifiedTime',
            },
          );
          request = await client.patchUrl(uri).timeout(_timeout);
        } else {
          uri = Uri.parse(_uploadEndpoint).replace(
            queryParameters: {
              'uploadType': 'multipart',
              'fields': 'id,name,modifiedTime',
            },
          );
          request = await client.postUrl(uri).timeout(_timeout);
        }

        _applyHeaders(request, headers);
        request.headers.set(
          HttpHeaders.contentTypeHeader,
          'multipart/related; boundary=$boundary',
        );
        request.contentLength = bodyBytes.length;
        request.add(bodyBytes);

        final response = await request.close().timeout(_timeout);
        final body = await response.transform(utf8.decoder).join().timeout(_timeout);
        _checkStatus(response, body, 'uploadFileText');

        final map = jsonDecode(body) as Map<String, dynamic>;
        return DriveAppDataFile(
          id: (map['id'] as String?) ?? (existingFileId ?? ''),
          name: (map['name'] as String?) ?? name,
          modifiedTime:
              DateTime.tryParse((map['modifiedTime'] as String?) ?? '') ??
              DateTime.now(),
        );
      } finally {
        client.close();
      }
    });
  }

  @override
  Future<void> deleteFile(String fileId) {
    return _withAuthRetry((headers) async {
      final client = HttpClient()..connectionTimeout = _timeout;
      try {
        final uri = Uri.parse('$_filesEndpoint/$fileId');
        final request = await client.deleteUrl(uri).timeout(_timeout);
        _applyHeaders(request, headers);
        final response = await request.close().timeout(_timeout);
        final body = await response.transform(utf8.decoder).join().timeout(_timeout);
        if (response.statusCode == 404) return;
        _checkStatus(response, body, 'deleteFile');
      } finally {
        client.close();
      }
    });
  }
}

class _UnauthorizedException implements Exception {
  const _UnauthorizedException();
}

class DriveSyncService extends ChangeNotifier {
  static const String primaryFileName = 'ledger_sync_v1.json';
  static const String snapshotPrefix = 'ledger_snapshot_';
  static const int maxSnapshots = 5;
  static const Duration autoSnapshotInterval = Duration(hours: 24);

  final FriendStorage friendStorage;
  final SettingsStorage settingsStorage;
  final SyncMetadataStorage metaStorage;
  final GoogleAuthProvider authProvider;
  final DriveAppDataTransport transport;
  final Duration debounceDuration;
  final Duration resumeCheckCooldown;

  VoidCallback? onLocalDataUpdated;

  SyncMetadata _meta = const SyncMetadata();
  DriveSyncStatus _status = DriveSyncStatus.disconnected;
  String? _lastErrorMessage;
  bool _isSyncing = false;
  bool _queuedFollowUpSync = false;
  Completer<void>? _activeSyncCompleter;
  bool _disposed = false;
  Timer? _debounceTimer;
  DateTime? _lastCheckAt;

  DriveSyncService({
    FriendStorage? friendStorage,
    SettingsStorage? settingsStorage,
    SyncMetadataStorage? metaStorage,
    GoogleAuthProvider? authProvider,
    DriveAppDataTransport? transport,
    this.debounceDuration = const Duration(milliseconds: 2500),
    this.resumeCheckCooldown = const Duration(seconds: 60),
    this.onLocalDataUpdated,
  })  : friendStorage = friendStorage ?? FriendStorage(),
        settingsStorage = settingsStorage ?? SettingsStorage(),
        metaStorage = metaStorage ?? SyncMetadataStorage(),
        authProvider = authProvider ?? GoogleSignInAuthProvider(),
        transport = transport ?? _createDefaultTransport(authProvider);

  static DriveAppDataTransport _createDefaultTransport(
    GoogleAuthProvider? providedAuth,
  ) {
    return HttpDriveAppDataTransport(providedAuth ?? GoogleSignInAuthProvider());
  }

  /// Convenience factory that shares a single [GoogleSignInAuthProvider] between
  /// authentication and HTTP transport.
  factory DriveSyncService.production({
    FriendStorage? friendStorage,
    SettingsStorage? settingsStorage,
    SyncMetadataStorage? metaStorage,
    VoidCallback? onLocalDataUpdated,
  }) {
    final auth = GoogleSignInAuthProvider();
    return DriveSyncService(
      friendStorage: friendStorage,
      settingsStorage: settingsStorage,
      metaStorage: metaStorage,
      authProvider: auth,
      transport: HttpDriveAppDataTransport(auth),
      onLocalDataUpdated: onLocalDataUpdated,
    );
  }

  SyncMetadata get metadata => _meta;
  DriveSyncStatus get status => _status;
  String? get connectedEmail => _meta.connectedEmail;
  bool get isConnected =>
      _meta.connectedEmail != null && _meta.connectedEmail!.isNotEmpty;
  bool get autoSyncEnabled => _meta.autoSyncEnabled;
  bool get hasPendingLocalChanges => _meta.hasPendingLocalChanges;
  DateTime? get lastSyncedAt => _meta.lastSyncedAt;
  String? get lastErrorMessage => _lastErrorMessage;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> initialize() async {
    _meta = await metaStorage.read();
    if (!isConnected) {
      _status = DriveSyncStatus.disconnected;
      _safeNotify();
      return;
    }

    _status = _meta.hasPendingLocalChanges
        ? DriveSyncStatus.pendingOffline
        : DriveSyncStatus.synced;
    _safeNotify();

    if (_meta.autoSyncEnabled) {
      unawaited(syncNow(isAutomatic: true));
    }
  }

  bool _payloadDataEquals(CloudSyncPayload a, CloudSyncPayload b) {
    if (a.autoArchiveZeroBalance != b.autoArchiveZeroBalance) return false;
    if (a.deletedFriends.length != b.deletedFriends.length) return false;
    for (final entry in a.deletedFriends.entries) {
      final other = b.deletedFriends[entry.key];
      if (other == null || !other.isAtSameMomentAs(entry.value)) {
        return false;
      }
    }
    String canonicalFriendsJson(List<Friend> friends) {
      return jsonEncode(
        friends.map((f) => f.toJson()..remove('updatedAt')).toList(),
      );
    }

    return canonicalFriendsJson(a.friends) == canonicalFriendsJson(b.friends);
  }

  Future<bool> connectAccount() async {
    _lastErrorMessage = null;
    final String? email;
    try {
      email = await authProvider.signInInteractive();
    } catch (e) {
      _lastErrorMessage = 'Sign-in failed: $e';
      _status = DriveSyncStatus.error;
      _safeNotify();
      return false;
    }

    if (email == null || email.trim().isEmpty) {
      return false;
    }

    _status = DriveSyncStatus.syncing;
    _safeNotify();

    _meta = _meta.copyWith(
      connectedEmail: email.trim(),
      hasCompletedInitialSync: false,
    );
    await metaStorage.write(_meta);

    try {
      final localFriends = await friendStorage.readFile();
      final currentAutoArchive =
          await settingsStorage.readAutoArchiveZeroBalance();
      final localPayload = CloudSyncPayload(
        updatedAt: DateTime.now(),
        autoArchiveZeroBalance: currentAutoArchive,
        autoArchiveUpdatedAt: _meta.autoArchiveUpdatedAt,
        deletedFriends: _meta.deletedFriends,
        friends: localFriends,
      );

      final files = await transport.listFiles();
      final primaryFiles =
          files.where((f) => f.name == primaryFileName).toList();
      final remoteResult = await _downloadAndMergePrimaryFiles(primaryFiles);
      final remotePayload = remoteResult.payload;
      final primaryFileId = remoteResult.primaryFileId;

      final bool localHasData = localFriends.isNotEmpty;
      final bool remoteHasData =
          remotePayload != null && remotePayload.friends.isNotEmpty;
      final now = DateTime.now();

      if (!localHasData && remoteHasData) {
        await _applyPayloadLocally(remotePayload);
        final remoteModified = primaryFiles.isNotEmpty
            ? primaryFiles.first.modifiedTime
            : now;
        _meta = _meta.copyWith(
          hasCompletedInitialSync: true,
          hasPendingLocalChanges: false,
          lastSyncedAt: now,
          lastRemoteModifiedTime: remoteModified,
          autoArchiveUpdatedAt: remotePayload.autoArchiveUpdatedAt,
          deletedFriends: remotePayload.deletedFriends,
        );
        _lastCheckAt = now;
        await metaStorage.write(_meta);
        _status = DriveSyncStatus.synced;
        _lastErrorMessage = null;
        _safeNotify();
        onLocalDataUpdated?.call();
        return true;
      }

      if (!remoteHasData) {
        final uploaded = await transport.uploadFileText(
          existingFileId: primaryFileId,
          name: primaryFileName,
          jsonContent: jsonEncode(localPayload.toJson()),
        );
        _meta = _meta.copyWith(
          hasCompletedInitialSync: true,
          hasPendingLocalChanges: false,
          lastSyncedAt: now,
          lastRemoteModifiedTime: uploaded.modifiedTime,
        );
        _lastCheckAt = now;
        await metaStorage.write(_meta);
        _status = DriveSyncStatus.synced;
        _lastErrorMessage = null;
        _safeNotify();
        return true;
      }

      // Both local and remote contain data — always merge automatically so
      // users can never accidentally wipe their data on first sign-in.
      final mergedPayload = LedgerSyncMerger.merge(
        local: localPayload,
        remote: remotePayload,
        now: now,
      );
      await _applyPayloadLocally(mergedPayload);

      final bool needsUpload =
          remoteResult.duplicateFileIds.isNotEmpty ||
          !_payloadDataEquals(mergedPayload, remotePayload);

      DateTime remoteModified = primaryFiles.isNotEmpty
          ? primaryFiles.first.modifiedTime
          : now;
      if (needsUpload) {
        final uploaded = await transport.uploadFileText(
          existingFileId: primaryFileId,
          name: primaryFileName,
          jsonContent: jsonEncode(mergedPayload.toJson()),
        );
        remoteModified = uploaded.modifiedTime;
      }

      for (final duplicateId in remoteResult.duplicateFileIds) {
        try {
          await transport.deleteFile(duplicateId);
        } catch (_) {}
      }

      _meta = _meta.copyWith(
        hasCompletedInitialSync: true,
        hasPendingLocalChanges: false,
        lastSyncedAt: now,
        lastRemoteModifiedTime: remoteModified,
        autoArchiveUpdatedAt: mergedPayload.autoArchiveUpdatedAt,
        deletedFriends: mergedPayload.deletedFriends,
      );
      _lastCheckAt = now;
      await metaStorage.write(_meta);
      _status = DriveSyncStatus.synced;
      _lastErrorMessage = null;
      _safeNotify();
      onLocalDataUpdated?.call();
      return true;
    } on SyncNetworkException catch (e) {
      _meta = _meta.copyWith(hasPendingLocalChanges: true);
      await metaStorage.write(_meta);
      _lastErrorMessage = e.message;
      _status = DriveSyncStatus.pendingOffline;
      _safeNotify();
      return true;
    } catch (e) {
      _lastErrorMessage = 'Sync setup failed: $e';
      _status = DriveSyncStatus.error;
      _safeNotify();
      return false;
    }
  }

  Future<void> signOut() async {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _queuedFollowUpSync = false;
    _lastCheckAt = null;
    try {
      await authProvider.signOut();
    } catch (_) {}

    _meta = _meta.copyWith(
      clearConnectedEmail: true,
      clearLastRemoteModifiedTime: true,
      hasCompletedInitialSync: false,
      hasPendingLocalChanges: false,
    );
    await metaStorage.write(_meta);
    _lastErrorMessage = null;
    _status = DriveSyncStatus.disconnected;
    _safeNotify();
  }

  Future<void> setAutoSyncEnabled(bool enabled) async {
    _meta = _meta.copyWith(autoSyncEnabled: enabled);
    if (!enabled) {
      _debounceTimer?.cancel();
      _debounceTimer = null;
    }
    _safeNotify();
    await metaStorage.write(_meta);
    if (enabled && isConnected && _meta.hasPendingLocalChanges) {
      unawaited(syncNow(isAutomatic: true));
    }
  }

  Future<void> recordLocalChange({
    String? deletedFriendId,
    bool autoArchiveChanged = false,
  }) async {
    final now = DateTime.now();
    final updatedDeleted = Map<String, DateTime>.from(_meta.deletedFriends);
    if (deletedFriendId != null && deletedFriendId.isNotEmpty) {
      updatedDeleted[deletedFriendId] = now;
    }

    _meta = _meta.copyWith(
      deletedFriends: updatedDeleted,
      autoArchiveUpdatedAt:
          autoArchiveChanged ? now : _meta.autoArchiveUpdatedAt,
      hasPendingLocalChanges: isConnected ? true : _meta.hasPendingLocalChanges,
    );
    await metaStorage.write(_meta);

    if (!isConnected) return;

    if (!_isSyncing && _status != DriveSyncStatus.syncing) {
      _status = DriveSyncStatus.pendingOffline;
      _safeNotify();
    }

    if (_meta.autoSyncEnabled && !_disposed) {
      _debounceTimer?.cancel();
      _debounceTimer = Timer(debounceDuration, () {
        if (!_disposed && isConnected && _meta.autoSyncEnabled) {
          unawaited(syncNow(isAutomatic: true));
        }
      });
    }
  }

  Future<void> syncNow({bool isAutomatic = false}) {
    if (!isConnected) return Future.value();
    _debounceTimer?.cancel();
    _debounceTimer = null;

    if (isAutomatic &&
        !_meta.hasPendingLocalChanges &&
        _lastCheckAt != null &&
        DateTime.now().difference(_lastCheckAt!) < resumeCheckCooldown) {
      return Future.value();
    }

    if (_isSyncing) {
      _queuedFollowUpSync = true;
      return _activeSyncCompleter?.future ?? Future.value();
    }

    _isSyncing = true;
    final completer = Completer<void>();
    _activeSyncCompleter = completer;

    () async {
      try {
        while (true) {
          final bool showSyncingUpfront =
              !isAutomatic || _meta.hasPendingLocalChanges;
          if (showSyncingUpfront) {
            _status = DriveSyncStatus.syncing;
            _lastErrorMessage = null;
            _safeNotify();
          }

          try {
            final silentEmail = await authProvider.signInSilently();
            if (silentEmail == null && authProvider.currentUserEmail == null) {
              throw const SyncAuthException(
                'Google session expired. Please reconnect in Settings.',
              );
            }

            final files = await transport.listFiles();
            final primaryFiles =
                files.where((f) => f.name == primaryFileName).toList()
                  ..sort((a, b) => b.modifiedTime.compareTo(a.modifiedTime));

            final now = DateTime.now();
            final bool snapshotDue =
                _meta.lastSnapshotAt == null ||
                now.difference(_meta.lastSnapshotAt!) >= autoSnapshotInterval;

            final bool remoteUnchanged =
                primaryFiles.length == 1 &&
                _meta.lastRemoteModifiedTime != null &&
                primaryFiles.first.modifiedTime
                    .isAtSameMomentAs(_meta.lastRemoteModifiedTime!);

            // Fast path: no local edits and Drive file timestamp is unchanged.
            // Skip downloading AND skip re-uploading completely.
            if (!_meta.hasPendingLocalChanges &&
                remoteUnchanged &&
                !snapshotDue) {
              _lastCheckAt = now;
              _lastErrorMessage = null;
              if (_status != DriveSyncStatus.synced) {
                _status = DriveSyncStatus.synced;
                _safeNotify();
              }
            } else {
              if (_status != DriveSyncStatus.syncing) {
                _status = DriveSyncStatus.syncing;
                _lastErrorMessage = null;
                _safeNotify();
              }

              final localFriends = await friendStorage.readFile();
              final currentAutoArchive =
                  await settingsStorage.readAutoArchiveZeroBalance();
              final localPayload = CloudSyncPayload(
                updatedAt: now,
                autoArchiveZeroBalance: currentAutoArchive,
                autoArchiveUpdatedAt: _meta.autoArchiveUpdatedAt,
                deletedFriends: _meta.deletedFriends,
                friends: localFriends,
              );
              final localSnapshotJson = jsonEncode(
                localFriends.map((f) => f.toJson()).toList(),
              );

              final remoteResult =
                  await _downloadAndMergePrimaryFiles(primaryFiles);

              final CloudSyncPayload merged;
              if (remoteResult.payload != null) {
                merged = LedgerSyncMerger.merge(
                  local: localPayload,
                  remote: remoteResult.payload!,
                  now: now,
                );
              } else {
                merged = localPayload;
              }

              final mergedFriendsJson = jsonEncode(
                merged.friends.map((f) => f.toJson()).toList(),
              );
              final bool localChanged = mergedFriendsJson != localSnapshotJson;

              if (localChanged) {
                await _applyPayloadLocally(merged);
              }

              final bool needsUpload =
                  remoteResult.payload == null ||
                  remoteResult.duplicateFileIds.isNotEmpty ||
                  !_payloadDataEquals(merged, remoteResult.payload!);

              DateTime remoteModifiedTime = primaryFiles.isNotEmpty
                  ? primaryFiles.first.modifiedTime
                  : now;
              if (needsUpload) {
                final uploaded = await transport.uploadFileText(
                  existingFileId: remoteResult.primaryFileId,
                  name: primaryFileName,
                  jsonContent: jsonEncode(merged.toJson()),
                );
                remoteModifiedTime = uploaded.modifiedTime;
              }

              // Clean up any duplicate primary files created by concurrent first-uploads.
              for (final duplicateId in remoteResult.duplicateFileIds) {
                try {
                  await transport.deleteFile(duplicateId);
                } catch (_) {}
              }

              DateTime? updatedSnapshotAt = _meta.lastSnapshotAt;
              if (merged.friends.isNotEmpty && snapshotDue) {
                await _createAndPruneSnapshot(merged, reason: 'auto', now: now);
                updatedSnapshotAt = now;
              }

              _meta = _meta.copyWith(
                hasCompletedInitialSync: true,
                hasPendingLocalChanges: false,
                lastSyncedAt: needsUpload || localChanged
                    ? now
                    : (_meta.lastSyncedAt ?? now),
                lastRemoteModifiedTime: remoteModifiedTime,
                lastSnapshotAt: updatedSnapshotAt,
                autoArchiveUpdatedAt: merged.autoArchiveUpdatedAt,
                deletedFriends: merged.deletedFriends,
              );
              _lastCheckAt = now;
              await metaStorage.write(_meta);

              _status = DriveSyncStatus.synced;
              _lastErrorMessage = null;
              _safeNotify();

              if (localChanged) {
                onLocalDataUpdated?.call();
              }
            }
          } on SyncNetworkException catch (e) {
            _lastErrorMessage = e.message;
            _status = DriveSyncStatus.pendingOffline;
            _safeNotify();
          } on SyncAuthException catch (e) {
            _lastErrorMessage = e.message;
            _status = DriveSyncStatus.error;
            _safeNotify();
          } catch (e) {
            _lastErrorMessage = 'Sync error: $e';
            _status = DriveSyncStatus.error;
            _safeNotify();
          }

          if (_queuedFollowUpSync && !_disposed && isConnected) {
            _queuedFollowUpSync = false;
            continue;
          }
          break;
        }
      } finally {
        _isSyncing = false;
        _activeSyncCompleter = null;
        if (!completer.isCompleted) {
          completer.complete();
        }
      }
    }();

    return completer.future;
  }

  Future<List<DriveSnapshotInfo>> listSnapshots() async {
    if (!isConnected) return const [];
    final files = await transport.listFiles();
    final snapshots = files
        .where((f) => f.name.startsWith(snapshotPrefix) && f.name.endsWith('.json'))
        .map((f) {
          final reason = _parseSnapshotReason(f.name);
          return DriveSnapshotInfo(
            fileId: f.id,
            name: f.name,
            createdAt: f.modifiedTime,
            reason: reason,
          );
        })
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return snapshots;
  }

  Future<void> restoreSnapshot(String fileId) async {
    if (!isConnected) {
      throw const SyncAuthException('Not connected to Google Drive.');
    }

    _status = DriveSyncStatus.syncing;
    _lastErrorMessage = null;
    _safeNotify();

    try {
      final raw = await transport.downloadFileText(fileId);
      final snapshotPayload = CloudSyncPayload.parseJsonString(raw);

      final currentFriends = await friendStorage.readFile();
      final currentAutoArchive =
          await settingsStorage.readAutoArchiveZeroBalance();
      if (currentFriends.isNotEmpty) {
        await _createAndPruneSnapshot(
          CloudSyncPayload(
            updatedAt: DateTime.now(),
            autoArchiveZeroBalance: currentAutoArchive,
            autoArchiveUpdatedAt: _meta.autoArchiveUpdatedAt,
            deletedFriends: _meta.deletedFriends,
            friends: currentFriends,
          ),
          reason: 'pre_restore',
        );
      }

      final now = DateTime.now();
      final restoredPayload = CloudSyncPayload(
        updatedAt: now,
        autoArchiveZeroBalance: snapshotPayload.autoArchiveZeroBalance,
        autoArchiveUpdatedAt: now,
        deletedFriends: const {},
        friends: snapshotPayload.friends,
      );

      await _applyPayloadLocally(restoredPayload);

      final files = await transport.listFiles();
      final primary =
          files.where((f) => f.name == primaryFileName).firstOrNull;
      final uploaded = await transport.uploadFileText(
        existingFileId: primary?.id,
        name: primaryFileName,
        jsonContent: jsonEncode(restoredPayload.toJson()),
      );

      _meta = _meta.copyWith(
        hasCompletedInitialSync: true,
        hasPendingLocalChanges: false,
        lastSyncedAt: now,
        lastRemoteModifiedTime: uploaded.modifiedTime,
        autoArchiveUpdatedAt: now,
        deletedFriends: const {},
      );
      _lastCheckAt = now;
      await metaStorage.write(_meta);

      _status = DriveSyncStatus.synced;
      _safeNotify();
      onLocalDataUpdated?.call();
    } on SyncNetworkException catch (e) {
      _lastErrorMessage = e.message;
      _status = DriveSyncStatus.pendingOffline;
      _safeNotify();
      rethrow;
    } catch (e) {
      _lastErrorMessage = 'Restore failed: $e';
      _status = DriveSyncStatus.error;
      _safeNotify();
      rethrow;
    }
  }

  Future<void> wipeLocalOnlyAndSignOut() async {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _lastCheckAt = null;
    await friendStorage.writeToFile(const []);
    _meta = _meta.copyWith(
      clearConnectedEmail: true,
      clearLastRemoteModifiedTime: true,
      hasCompletedInitialSync: false,
      hasPendingLocalChanges: false,
      deletedFriends: const {},
    );
    await metaStorage.write(_meta);
    try {
      await authProvider.signOut();
    } catch (_) {}
    _status = DriveSyncStatus.disconnected;
    _lastErrorMessage = null;
    _safeNotify();
  }

  Future<void> wipeEverywhere() async {
    _debounceTimer?.cancel();
    _debounceTimer = null;

    final now = DateTime.now();
    final localFriends = await friendStorage.readFile();
    final localAutoArchive = await settingsStorage.readAutoArchiveZeroBalance();
    final tombstones = Map<String, DateTime>.from(_meta.deletedFriends);
    for (final f in localFriends) {
      tombstones[f.id] = now;
    }

    if (isConnected) {
      _status = DriveSyncStatus.syncing;
      _safeNotify();
      try {
        final files = await transport.listFiles();
        final primaryFiles =
            files.where((f) => f.name == primaryFileName).toList();
        final remoteResult = await _downloadAndMergePrimaryFiles(primaryFiles);

        if (remoteResult.payload != null) {
          for (final rf in remoteResult.payload!.friends) {
            tombstones[rf.id] = now;
          }
        }

        final backupFriends = localFriends.isNotEmpty
            ? localFriends
            : (remoteResult.payload?.friends ?? const <Friend>[]);
        if (backupFriends.isNotEmpty) {
          await _createAndPruneSnapshot(
            CloudSyncPayload(
              updatedAt: now,
              autoArchiveZeroBalance: localAutoArchive,
              autoArchiveUpdatedAt: _meta.autoArchiveUpdatedAt,
              deletedFriends: const {},
              friends: backupFriends,
            ),
            reason: 'pre_wipe',
            now: now,
          );
        }

        final emptyPayload = CloudSyncPayload(
          updatedAt: now,
          autoArchiveZeroBalance: localAutoArchive,
          autoArchiveUpdatedAt: _meta.autoArchiveUpdatedAt ?? now,
          deletedFriends: tombstones,
          friends: const [],
        );

        final uploaded = await transport.uploadFileText(
          existingFileId: remoteResult.primaryFileId,
          name: primaryFileName,
          jsonContent: jsonEncode(emptyPayload.toJson()),
        );

        _meta = _meta.copyWith(
          hasPendingLocalChanges: false,
          lastSyncedAt: now,
          lastRemoteModifiedTime: uploaded.modifiedTime,
          deletedFriends: tombstones,
        );
        _lastCheckAt = now;
        _status = DriveSyncStatus.synced;
      } on SyncNetworkException catch (e) {
        _meta = _meta.copyWith(
          hasPendingLocalChanges: true,
          deletedFriends: tombstones,
        );
        _lastErrorMessage = e.message;
        _status = DriveSyncStatus.pendingOffline;
      } catch (e) {
        _meta = _meta.copyWith(
          hasPendingLocalChanges: true,
          deletedFriends: tombstones,
        );
        _lastErrorMessage = 'Cloud wipe failed: $e';
        _status = DriveSyncStatus.error;
      }
    } else {
      _meta = _meta.copyWith(
        hasPendingLocalChanges: false,
        deletedFriends: tombstones,
      );
    }

    await friendStorage.writeToFile(const []);
    await metaStorage.write(_meta);
    _safeNotify();
  }

  Future<void> _applyPayloadLocally(CloudSyncPayload payload) async {
    await friendStorage.writeToFile(payload.friends);
    await settingsStorage.writeAutoArchiveZeroBalance(
      payload.autoArchiveZeroBalance,
    );
  }

  Future<_PrimaryFetchResult> _downloadAndMergePrimaryFiles(
    List<DriveAppDataFile> primaryFiles,
  ) async {
    if (primaryFiles.isEmpty) {
      return const _PrimaryFetchResult();
    }

    primaryFiles.sort((a, b) => b.modifiedTime.compareTo(a.modifiedTime));
    final primaryId = primaryFiles.first.id;
    CloudSyncPayload? merged;
    final List<String> duplicates = [];

    for (int i = 0; i < primaryFiles.length; i++) {
      final file = primaryFiles[i];
      if (i > 0) duplicates.add(file.id);
      try {
        final content = await transport.downloadFileText(file.id);
        final payload = CloudSyncPayload.parseJsonString(content);
        if (merged == null) {
          merged = payload;
        } else {
          merged = LedgerSyncMerger.merge(local: merged, remote: payload);
        }
      } catch (e) {
        // Re-throw network/auth errors; ignore malformed duplicate payloads if a valid one exists.
        if (e is SyncNetworkException || e is SyncAuthException) rethrow;
        if (primaryFiles.length == 1) rethrow;
      }
    }

    return _PrimaryFetchResult(
      primaryFileId: primaryId,
      payload: merged,
      duplicateFileIds: duplicates,
    );
  }

  Future<void> _createAndPruneSnapshot(
    CloudSyncPayload payload, {
    required String reason,
    DateTime? now,
  }) async {
    final ts = now ?? DateTime.now();
    final stamp = ts.toUtc().toIso8601String().replaceAll(':', '-');
    final fileName = '$snapshotPrefix${stamp}_$reason.json';
    await transport.uploadFileText(
      name: fileName,
      jsonContent: jsonEncode(payload.toJson()),
    );

    final files = await transport.listFiles();
    final snapshots = files
        .where(
          (f) => f.name.startsWith(snapshotPrefix) && f.name.endsWith('.json'),
        )
        .toList()
      ..sort((a, b) => b.modifiedTime.compareTo(a.modifiedTime));

    if (snapshots.length > maxSnapshots) {
      for (final old in snapshots.skip(maxSnapshots)) {
        try {
          await transport.deleteFile(old.id);
        } catch (_) {}
      }
    }
  }

  String _parseSnapshotReason(String fileName) {
    final withoutExt = fileName.replaceAll('.json', '');
    final parts = withoutExt.split('_');
    if (parts.length < 4) return 'backup';
    final tail = parts.sublist(3).join('_');
    switch (tail) {
      case 'auto':
        return 'Auto backup';
      case 'pre_replace':
        return 'Before overwrite';
      case 'pre_restore':
        return 'Before restore';
      case 'pre_wipe':
        return 'Before wipe';
      default:
        return tail.replaceAll('_', ' ');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    super.dispose();
  }
}

class _PrimaryFetchResult {
  final String? primaryFileId;
  final CloudSyncPayload? payload;
  final List<String> duplicateFileIds;

  const _PrimaryFetchResult({
    this.primaryFileId,
    this.payload,
    this.duplicateFileIds = const [],
  });
}
