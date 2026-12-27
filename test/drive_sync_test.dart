import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger_app/models/friend.dart';
import 'package:ledger_app/models/transaction.dart';
import 'package:ledger_app/screens/home_screen.dart';
import 'package:ledger_app/screens/settings_screen.dart';
import 'package:ledger_app/services/drive_sync_merger.dart';
import 'package:ledger_app/services/drive_sync_service.dart';
import 'package:ledger_app/services/storage_service.dart';

class FakeGoogleAuthProvider implements GoogleAuthProvider {
  String? email;
  bool shouldFailInteractive = false;
  int signOutCount = 0;

  FakeGoogleAuthProvider({this.email = 'user@example.com'});

  @override
  String? get currentUserEmail => email;

  @override
  Future<String?> signInSilently() async => email;

  @override
  Future<String?> signInInteractive() async {
    if (shouldFailInteractive) {
      throw Exception('Sign-in cancelled or failed');
    }
    return email;
  }

  @override
  Future<void> signOut() async {
    signOutCount++;
    email = null;
  }

  @override
  Future<Map<String, String>?> getAuthHeaders({
    bool forceRefresh = false,
  }) async {
    if (email == null) return null;
    return {'Authorization': 'Bearer fake_token'};
  }
}

class InMemoryDriveFile {
  final String id;
  final String name;
  String content;
  DateTime modifiedTime;

  InMemoryDriveFile({
    required this.id,
    required this.name,
    required this.content,
    required this.modifiedTime,
  });
}

class InMemoryDriveTransport implements DriveAppDataTransport {
  final Map<String, InMemoryDriveFile> files = {};
  int _nextId = 1;
  int _tick = 0;
  bool failWithNetworkError = false;
  int listCount = 0;
  int downloadCount = 0;
  int uploadCount = 0;

  void resetCounts() {
    listCount = 0;
    downloadCount = 0;
    uploadCount = 0;
  }

  @override
  Future<List<DriveAppDataFile>> listFiles() async {
    listCount++;
    if (failWithNetworkError) {
      throw const SyncNetworkException('Offline');
    }
    final list = files.values
        .map(
          (f) => DriveAppDataFile(
            id: f.id,
            name: f.name,
            modifiedTime: f.modifiedTime,
          ),
        )
        .toList()
      ..sort((a, b) => b.modifiedTime.compareTo(a.modifiedTime));
    return list;
  }

  @override
  Future<String> downloadFileText(String fileId) async {
    downloadCount++;
    if (failWithNetworkError) {
      throw const SyncNetworkException('Offline');
    }
    final file = files[fileId];
    if (file == null) {
      throw HttpException('File not found: $fileId');
    }
    return file.content;
  }

  @override
  Future<DriveAppDataFile> uploadFileText({
    String? existingFileId,
    required String name,
    required String jsonContent,
  }) async {
    uploadCount++;
    if (failWithNetworkError) {
      throw const SyncNetworkException('Offline');
    }
    _tick++;
    final modified = DateTime.utc(2026, 12, 22, 12, 0, _tick);
    final id = (existingFileId != null && existingFileId.isNotEmpty)
        ? existingFileId
        : 'file_${_nextId++}';
    files[id] = InMemoryDriveFile(
      id: id,
      name: name,
      content: jsonContent,
      modifiedTime: modified,
    );
    return DriveAppDataFile(id: id, name: name, modifiedTime: modified);
  }

  @override
  Future<void> deleteFile(String fileId) async {
    if (failWithNetworkError) {
      throw const SyncNetworkException('Offline');
    }
    files.remove(fileId);
  }

  CloudSyncPayload? readPrimaryPayload() {
    final primary = files.values
        .where((f) => f.name == DriveSyncService.primaryFileName)
        .firstOrNull;
    if (primary == null) return null;
    return CloudSyncPayload.parseJsonString(primary.content);
  }
}

Future<({
  Directory tempDir,
  FriendStorage friendStorage,
  SettingsStorage settingsStorage,
  SyncMetadataStorage metaStorage,
  FakeGoogleAuthProvider auth,
  InMemoryDriveTransport transport,
  DriveSyncService service,
})> _createTestHarness() async {
  final tempDir = await Directory.systemTemp.createTemp('ledger_sync_test_');
  final friendStorage = FriendStorage(directoryProvider: () async => tempDir);
  final settingsStorage =
      SettingsStorage(directoryProvider: () async => tempDir);
  final metaStorage =
      SyncMetadataStorage(directoryProvider: () async => tempDir);
  final auth = FakeGoogleAuthProvider();
  final transport = InMemoryDriveTransport();
  final service = DriveSyncService(
    friendStorage: friendStorage,
    settingsStorage: settingsStorage,
    metaStorage: metaStorage,
    authProvider: auth,
    transport: transport,
    debounceDuration: const Duration(milliseconds: 20),
  );
  return (
    tempDir: tempDir,
    friendStorage: friendStorage,
    settingsStorage: settingsStorage,
    metaStorage: metaStorage,
    auth: auth,
    transport: transport,
    service: service,
  );
}

void main() {
  group('LedgerSyncMerger & legacy ID compatibility', () {
    test(
        'Legacy Transaction.fromJson derives deterministic ID even after correction',
        () {
      final baseDate = DateTime.utc(2026, 5, 1, 10, 30, 0);
      final legacyJsonDeviceA = {
        'amount': 50.0,
        'date': baseDate.toIso8601String(),
        'reason': 'Coffee',
      };
      final txA = Transaction.fromJson(legacyJsonDeviceA);

      final txB = Transaction.fromJson(Map<String, dynamic>.from(legacyJsonDeviceA));
      txB.correct(newAmount: 65.0, newReason: 'Coffee + Pastry');
      final reloadedTxB = Transaction.fromJson(
        Map<String, dynamic>.from(txB.toJson())..remove('id'),
      );

      expect(txA.id, startsWith('legacy_'));
      expect(txA.id, equals(reloadedTxB.id));
    });

    test(
        'Multi-device additive merge unions transactions and snaps near-zero balance',
        () {
      final t1 = DateTime.utc(2026, 6, 1, 12, 0);
      final t2 = DateTime.utc(2026, 6, 2, 12, 0);

      final localFriend = Friend(id: 'f1', name: 'Amine', updatedAt: t1);
      localFriend.addTransaction(
        Transaction(id: 'tx1', amount: 100.0, date: t1, reason: 'Dinner'),
      );

      final remoteFriend = Friend(id: 'f1', name: 'Amine', updatedAt: t2);
      remoteFriend.addTransaction(
        Transaction(id: 'tx2', amount: -100.002, date: t2, reason: 'Settled'),
      );

      final merged = LedgerSyncMerger.merge(
        local: CloudSyncPayload(
          updatedAt: t1,
          autoArchiveZeroBalance: true,
          friends: [localFriend],
        ),
        remote: CloudSyncPayload(
          updatedAt: t2,
          autoArchiveZeroBalance: true,
          friends: [remoteFriend],
        ),
      );

      expect(merged.friends.length, 1);
      expect(merged.friends.first.transactions.map((t) => t.id), ['tx1', 'tx2']);
      expect(merged.friends.first.amountOwed, 0.0);
      expect(merged.friends.first.hasZeroBalance, isTrue);
      expect(merged.friends.first.isArchived, isTrue);
    });

    test(
        'Concurrent corrections keep newer updatedAt and preserve superseded edit in editHistory',
        () {
      final baseTime = DateTime.utc(2026, 7, 1, 9, 0);
      final olderEditTime = DateTime.utc(2026, 7, 1, 10, 0);
      final newerEditTime = DateTime.utc(2026, 7, 1, 11, 0);

      final localFriend = Friend(id: 'f1', name: 'Sara', updatedAt: olderEditTime);
      localFriend.addTransaction(
        Transaction(
          id: 'tx_shared',
          amount: 120.0,
          date: baseTime,
          reason: 'Groceries (old edit)',
          updatedAt: olderEditTime,
          editHistory: [
            TransactionEdit(
              previousAmount: 100.0,
              previousReason: 'Groceries',
              editedAt: olderEditTime,
            ),
          ],
        ),
      );

      final remoteFriend = Friend(id: 'f1', name: 'Sara', updatedAt: newerEditTime);
      remoteFriend.addTransaction(
        Transaction(
          id: 'tx_shared',
          amount: 150.0,
          date: baseTime,
          reason: 'Groceries (new edit)',
          updatedAt: newerEditTime,
          editHistory: [
            TransactionEdit(
              previousAmount: 100.0,
              previousReason: 'Groceries',
              editedAt: newerEditTime,
            ),
          ],
        ),
      );

      final merged = LedgerSyncMerger.merge(
        local: CloudSyncPayload(
          updatedAt: olderEditTime,
          autoArchiveZeroBalance: true,
          friends: [localFriend],
        ),
        remote: CloudSyncPayload(
          updatedAt: newerEditTime,
          autoArchiveZeroBalance: true,
          friends: [remoteFriend],
        ),
      );

      final tx = merged.friends.first.transactions.single;
      expect(tx.amount, 150.0);
      expect(tx.reason, 'Groceries (new edit)');
      expect(merged.friends.first.amountOwed, 150.0);
      expect(
        tx.editHistory.any(
          (e) =>
              e.previousAmount == 120.0 &&
              e.previousReason == 'Groceries (old edit)',
        ),
        isTrue,
      );
    });

    test('Same-name friends created offline on two devices unify cleanly', () {
      final t1 = DateTime.utc(2026, 8, 1, 10, 0);
      final t2 = DateTime.utc(2026, 8, 1, 11, 0);

      final localFriend = Friend(id: 'local_1', name: 'Youssef', updatedAt: t1);
      localFriend.addTransaction(
        Transaction(id: 'tx_l', amount: 40.0, date: t1, reason: 'Tea'),
      );

      final remoteFriend = Friend(id: 'remote_9', name: 'youssef', updatedAt: t2);
      remoteFriend.addTransaction(
        Transaction(id: 'tx_r', amount: 60.0, date: t2, reason: 'Taxi'),
      );

      final merged = LedgerSyncMerger.merge(
        local: CloudSyncPayload(
          updatedAt: t1,
          autoArchiveZeroBalance: true,
          friends: [localFriend],
        ),
        remote: CloudSyncPayload(
          updatedAt: t2,
          autoArchiveZeroBalance: true,
          friends: [remoteFriend],
        ),
      );

      expect(merged.friends.length, 1);
      expect(merged.friends.first.amountOwed, 100.0);
      expect(merged.friends.first.transactions.length, 2);
    });

    test(
        'Tombstone deletes friend unless a newer transaction was added after deletedAt',
        () {
      final tTxOld = DateTime.utc(2026, 9, 1, 8, 0);
      final tDeleted = DateTime.utc(2026, 9, 1, 10, 0);
      final tTxNew = DateTime.utc(2026, 9, 1, 12, 0);

      final oldFriend = Friend(id: 'f_del', name: 'Omar', updatedAt: tTxOld);
      oldFriend.addTransaction(
        Transaction(id: 'tx_old', amount: 30.0, date: tTxOld, reason: 'Snack'),
      );

      // Deleted after last transaction -> should be removed
      final mergedDeleted = LedgerSyncMerger.merge(
        local: CloudSyncPayload(
          updatedAt: tDeleted,
          autoArchiveZeroBalance: true,
          deletedFriends: {'f_del': tDeleted},
          friends: const [],
        ),
        remote: CloudSyncPayload(
          updatedAt: tTxOld,
          autoArchiveZeroBalance: true,
          friends: [oldFriend],
        ),
        now: tTxNew,
      );
      expect(mergedDeleted.friends, isEmpty);
      expect(mergedDeleted.deletedFriends.containsKey('f_del'), isTrue);

      // Newer transaction after deletedAt -> friend is preserved and tombstone cleared
      final resurrectedFriend = Friend(id: 'f_del', name: 'Omar', updatedAt: tTxNew);
      resurrectedFriend.addTransaction(
        Transaction(
          id: 'tx_new',
          amount: 75.0,
          date: tTxNew,
          reason: 'Tickets',
        ),
      );

      final mergedKept = LedgerSyncMerger.merge(
        local: CloudSyncPayload(
          updatedAt: tDeleted,
          autoArchiveZeroBalance: true,
          deletedFriends: {'f_del': tDeleted},
          friends: const [],
        ),
        remote: CloudSyncPayload(
          updatedAt: tTxNew,
          autoArchiveZeroBalance: true,
          friends: [resurrectedFriend],
        ),
        now: tTxNew,
      );
      expect(mergedKept.friends.length, 1);
      expect(mergedKept.friends.first.amountOwed, 75.0);
      expect(mergedKept.deletedFriends.containsKey('f_del'), isFalse);
    });
  });

  group('DriveSyncService end-to-end flows', () {
    test('First connect auto-restores when local is empty and cloud has data',
        () async {
      final h = await _createTestHarness();
      addTearDown(() {
        h.service.dispose();
        h.tempDir.deleteSync(recursive: true);
      });

      final cloudFriend = Friend(
        id: 'cf1',
        name: 'Nadia',
        initialTransaction: 200.0,
        initialReason: 'Rent split',
      );
      await h.transport.uploadFileText(
        name: DriveSyncService.primaryFileName,
        jsonContent: jsonEncode(
          CloudSyncPayload(
            updatedAt: DateTime.utc(2026, 12, 20),
            autoArchiveZeroBalance: false,
            autoArchiveUpdatedAt: DateTime.utc(2026, 12, 20),
            friends: [cloudFriend],
          ).toJson(),
        ),
      );

      bool reloadCalled = false;
      h.service.onLocalDataUpdated = () => reloadCalled = true;

      final ok = await h.service.connectAccount();

      expect(ok, isTrue);
      expect(reloadCalled, isTrue);
      expect(h.service.status, DriveSyncStatus.synced);
      final restored = await h.friendStorage.readFile();
      expect(restored.single.name, 'Nadia');
      expect(restored.single.amountOwed, 200.0);
      expect(await h.settingsStorage.readAutoArchiveZeroBalance(), isFalse);
    });

    test('First connect uploads local ledger when cloud is empty', () async {
      final h = await _createTestHarness();
      addTearDown(() {
        h.service.dispose();
        h.tempDir.deleteSync(recursive: true);
      });

      await h.friendStorage.writeToFile([
        Friend(
          id: 'lf1',
          name: 'Karim',
          initialTransaction: 50.0,
          initialReason: 'Lunch',
        ),
      ]);

      final ok = await h.service.connectAccount();

      expect(ok, isTrue);
      expect(h.service.status, DriveSyncStatus.synced);
      final cloud = h.transport.readPrimaryPayload();
      expect(cloud, isNotNull);
      expect(cloud!.friends.single.name, 'Karim');
    });

    test(
        'First connect automatically merges when both local and cloud have data',
        () async {
      final h = await _createTestHarness();
      addTearDown(() {
        h.service.dispose();
        h.tempDir.deleteSync(recursive: true);
      });

      await h.friendStorage.writeToFile([
        Friend(
          id: 'lf1',
          name: 'LocalFriend',
          initialTransaction: 10.0,
          initialReason: 'L',
        ),
      ]);
      await h.transport.uploadFileText(
        name: DriveSyncService.primaryFileName,
        jsonContent: jsonEncode(
          CloudSyncPayload(
            updatedAt: DateTime.utc(2026, 12, 21),
            autoArchiveZeroBalance: true,
            friends: [
              Friend(
                id: 'rf1',
                name: 'RemoteFriend',
                initialTransaction: 20.0,
                initialReason: 'R',
              ),
            ],
          ).toJson(),
        ),
      );

      final ok = await h.service.connectAccount();

      expect(ok, isTrue);
      final localFriends = await h.friendStorage.readFile();
      final cloudFriends = h.transport.readPrimaryPayload()!.friends;
      expect(localFriends.length, 2);
      expect(cloudFriends.length, 2);
      expect(
        localFriends.map((f) => f.name).toSet(),
        {'LocalFriend', 'RemoteFriend'},
      );
    });

    test('Snapshots prune to max 5 and restoreSnapshot rolls back data safely',
        () async {
      final h = await _createTestHarness();
      addTearDown(() {
        h.service.dispose();
        h.tempDir.deleteSync(recursive: true);
      });

      await h.friendStorage.writeToFile([
        Friend(
          id: 'f1',
          name: 'Salma',
          initialTransaction: 100.0,
          initialReason: 'v1',
        ),
      ]);
      await h.service.connectAccount();

      // Seed 6 historical snapshots to verify pruning keeps newest 5.
      for (int i = 1; i <= 6; i++) {
        await h.transport.uploadFileText(
          name: 'ledger_snapshot_2026-12-0${i}T00-00-00.000Z_auto.json',
          jsonContent: jsonEncode(
            CloudSyncPayload(
              updatedAt: DateTime.utc(2026, 12, i),
              autoArchiveZeroBalance: true,
              friends: [
                Friend(
                  id: 'f1',
                  name: 'Salma',
                  initialTransaction: i * 10.0,
                  initialReason: 'snap_$i',
                ),
              ],
            ).toJson(),
          ),
        );
      }

      // Trigger syncNow with stale lastSnapshotAt to trigger snapshot creation & pruning.
      await h.metaStorage.write(
        h.service.metadata.copyWith(
          lastSnapshotAt: DateTime.now().subtract(const Duration(hours: 30)),
        ),
      );
      await h.service.initialize();
      await h.service.syncNow();

      final snapshots = await h.service.listSnapshots();
      expect(snapshots.length, lessThanOrEqualTo(DriveSyncService.maxSnapshots));

      final targetSnap = snapshots.firstWhere((s) => s.name.contains('06T'));
      await h.service.restoreSnapshot(targetSnap.fileId);

      final restored = await h.friendStorage.readFile();
      expect(restored.single.amountOwed, 60.0);
    });

    test(
        'Offline sync enters pendingOffline, wipeLocalOnly preserves Drive, wipeEverywhere saves pre_wipe snapshot',
        () async {
      final h = await _createTestHarness();
      addTearDown(() {
        h.service.dispose();
        h.tempDir.deleteSync(recursive: true);
      });

      await h.friendStorage.writeToFile([
        Friend(
          id: 'f1',
          name: 'Hicham',
          initialTransaction: 90.0,
          initialReason: 'Fuel',
        ),
      ]);
      await h.service.connectAccount();

      // Go offline and verify syncNow transitions to pendingOffline cleanly.
      h.transport.failWithNetworkError = true;
      await h.service.syncNow();
      expect(h.service.status, DriveSyncStatus.pendingOffline);
      h.transport.failWithNetworkError = false;

      // Wipe local only -> Drive still retains Hicham.
      await h.service.wipeLocalOnlyAndSignOut();
      expect(h.service.isConnected, isFalse);
      expect(await h.friendStorage.readFile(), isEmpty);
      expect(h.transport.readPrimaryPayload()!.friends.single.name, 'Hicham');

      // Reconnect -> restores Hicham automatically, then wipe everywhere.
      h.auth.email = 'user@example.com';
      await h.service.connectAccount();
      expect((await h.friendStorage.readFile()).single.name, 'Hicham');

      await h.service.wipeEverywhere();
      expect(await h.friendStorage.readFile(), isEmpty);
      expect(h.transport.readPrimaryPayload()!.friends, isEmpty);
      final snaps = await h.service.listSnapshots();
      expect(snaps.any((s) => s.reason == 'Before wipe'), isTrue);
    });

    test(
        'syncNow skips download and upload when remote timestamp is unchanged and skips re-upload on remote-only pull',
        () async {
      final h = await _createTestHarness();
      addTearDown(() {
        h.service.dispose();
        h.tempDir.deleteSync(recursive: true);
      });

      final initialFriend = Friend(
        id: 'f1',
        name: 'Bilal',
        initialTransaction: 80.0,
        initialReason: 'Dinner',
      );
      await h.friendStorage.writeToFile([initialFriend]);
      await h.service.connectAccount();
      // Run one syncNow to establish lastSnapshotAt.
      await h.service.syncNow();
      h.transport.resetCounts();

      // 1. Automatic check within 60s cooldown skips even listFiles().
      await h.service.syncNow(isAutomatic: true);
      expect(h.transport.listCount, 0);
      expect(h.transport.downloadCount, 0);
      expect(h.transport.uploadCount, 0);

      // 2. Manual check when remote modifiedTime is unchanged skips download & upload.
      await h.service.syncNow(isAutomatic: false);
      expect(h.transport.listCount, 1);
      expect(h.transport.downloadCount, 0);
      expect(h.transport.uploadCount, 0);

      // 3. Remote-only update (another device added a transaction) downloads
      //    and applies locally WITHOUT re-uploading unchanged merged data.
      final remoteTxTime = DateTime.now().toUtc().add(const Duration(minutes: 1));
      final updatedRemoteFriend = initialFriend.clone()
        ..addTransaction(
          Transaction(
            id: 'tx_remote_new',
            amount: 20.0,
            date: remoteTxTime,
            reason: 'Dessert',
          ),
        );
      final primaryId = h.transport.files.values
          .firstWhere((f) => f.name == DriveSyncService.primaryFileName)
          .id;
      await h.transport.uploadFileText(
        existingFileId: primaryId,
        name: DriveSyncService.primaryFileName,
        jsonContent: jsonEncode(
          CloudSyncPayload(
            updatedAt: remoteTxTime,
            autoArchiveZeroBalance: true,
            friends: [updatedRemoteFriend],
          ).toJson(),
        ),
      );
      h.transport.resetCounts();

      await h.service.syncNow(isAutomatic: false);
      expect(h.transport.downloadCount, 1);
      expect(h.transport.uploadCount, 0);
      final localAfterPull = await h.friendStorage.readFile();
      expect(localAfterPull.single.amountOwed, 100.0);

      // 4. Phantom recordLocalChange() with no real data diff skips upload.
      await h.service.recordLocalChange();
      h.transport.resetCounts();
      await h.service.syncNow(isAutomatic: true);
      expect(h.transport.uploadCount, 0);

      // 5. Real local edit bypasses cooldown and uploads immediately.
      localAfterPull.single.addTransaction(
        Transaction(
          id: 'tx_local_new',
          amount: 35.0,
          date: remoteTxTime.add(const Duration(minutes: 1)),
          reason: 'Movie',
        ),
      );
      await h.friendStorage.writeToFile(localAfterPull);
      await h.service.recordLocalChange();
      h.transport.resetCounts();
      await h.service.syncNow(isAutomatic: true);
      expect(h.transport.uploadCount, 1);
      expect(h.transport.readPrimaryPayload()!.friends.single.amountOwed, 135.0);
    });
  });

  group('Cloud Sync UI widget tests', () {
    testWidgets(
        'LedgerHome shows cloud status icon reflecting disconnected and synced states',
        (WidgetTester tester) async {
      final h = (await tester.runAsync(() => _createTestHarness()))!;
      addTearDown(() async {
        h.service.dispose();
        if (h.tempDir.existsSync()) {
          h.tempDir.deleteSync(recursive: true);
        }
      });

      await tester.pumpWidget(
        MaterialApp(
          home: LedgerHome(
            isDark: true,
            onThemeChanged: (_) {},
            initialFriends: const [],
            syncService: h.service,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('home_cloud_status_button')), findsOneWidget);
      expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);

      await tester.runAsync(() => h.service.connectAccount());
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.cloud_done_outlined), findsOneWidget);
    });

    for (final isDark in [true, false]) {
      testWidgets(
          'SettingsPage shows CLOUD SYNC controls, unsynced sign-out warning, and View Data (${isDark ? 'dark' : 'light'} mode)',
          (WidgetTester tester) async {
        const packageInfoChannel =
            MethodChannel('dev.fluttercommunity.plus/package_info');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(packageInfoChannel, (call) async {
          if (call.method == 'getAll') {
            return <String, dynamic>{
              'appName': 'Ledger',
              'packageName': 'com.koumori.ledger',
              'version': '1.4.9',
              'buildNumber': '1013',
              'buildSignature': '',
              'installerStore': null,
            };
          }
          return null;
        });

        final h = (await tester.runAsync(() => _createTestHarness()))!;
        addTearDown(() async {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(packageInfoChannel, null);
          h.service.dispose();
          try {
            if (h.tempDir.existsSync()) {
              h.tempDir.deleteSync(recursive: true);
            }
          } catch (_) {}
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: isDark ? ThemeData.dark() : ThemeData.light(),
            home: SettingsPage(
              storage: h.friendStorage,
              isDark: isDark,
              onThemeChanged: (_) {},
              syncService: h.service,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('CLOUD SYNC'), findsOneWidget);
        expect(
          find.byKey(const Key('settings_drive_connect_button')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('settings_drive_connect_button')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pumpAndSettle();

        expect(find.text('user@example.com'), findsOneWidget);
        expect(find.text('Auto-Sync'), findsOneWidget);
        // Sync Now is hidden when Auto-Sync is enabled, and shown when disabled.
        expect(find.text('Sync Now'), findsNothing);
        expect(
          find.text('Sync changes automatically in the background'),
          findsNothing,
        );
        expect(
          find.text('Roll back to a recent automatic recovery point'),
          findsNothing,
        );

        await tester.tap(find.widgetWithText(SwitchListTile, 'Auto-Sync'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(find.text('Sync Now'), findsOneWidget);

        // Restore Cloud Snapshot is hidden for regular users (shown only to snapshot-admin@example.com).
        expect(find.text('Restore Cloud Snapshot'), findsNothing);
        expect(find.text('Wipe Data'), findsNothing);
        expect(find.text('Import Data'), findsNothing);
        expect(find.text('Export Data'), findsNothing);

        // Unsynced changes trigger a warning before signing out.
        await tester.runAsync(() => h.service.recordLocalChange());
        await tester.tap(find.byKey(const Key('settings_drive_signout_button')));
        await tester.pumpAndSettle();
        expect(find.text('UNSYNCED CHANGES'), findsOneWidget);
        expect(find.text('SIGN OUT ANYWAY'), findsOneWidget);
        expect(find.text('SYNC & SIGN OUT'), findsOneWidget);
        await tester.tap(find.text('CANCEL'));
        await tester.pumpAndSettle();

        // Clear the "Connected to Google Drive!" SnackBar so it doesn't cover the bottom row.
        ScaffoldMessenger.of(
          tester.element(find.byType(SettingsPage)),
        ).clearSnackBars();
        await tester.pumpAndSettle();

        // Scroll to View Data at the bottom and verify it opens the copyable viewer.
        final viewDataTile = find.byKey(const Key('settings_view_data_tile'));
        await tester.scrollUntilVisible(viewDataTile, 200);
        await tester.ensureVisible(viewDataTile);
        await tester.pumpAndSettle();
        expect(viewDataTile, findsOneWidget);
        await tester.tap(viewDataTile);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();
        expect(find.text('VIEW DATA'), findsOneWidget);
        expect(find.text('COPY'), findsOneWidget);
      });
    }

    testWidgets(
        'SettingsPage shows Restore Cloud Snapshot only for configured snapshotRestoreEmail',
        (WidgetTester tester) async {
      final h = (await tester.runAsync(() => _createTestHarness()))!;
      h.auth.email = 'snapshot-admin@example.com';
      addTearDown(() async {
        h.service.dispose();
        try {
          if (h.tempDir.existsSync()) {
            h.tempDir.deleteSync(recursive: true);
          }
        } catch (_) {}
      });

      await tester.runAsync(() => h.service.connectAccount());
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: SettingsPage(
            storage: h.friendStorage,
            isDark: true,
            onThemeChanged: (_) {},
            syncService: h.service,
            snapshotRestoreEmail: 'snapshot-admin@example.com',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('snapshot-admin@example.com'), findsOneWidget);
      expect(find.text('Restore Cloud Snapshot'), findsOneWidget);

      // Hidden when allowed email is empty or differs.
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: SettingsPage(
            storage: h.friendStorage,
            isDark: true,
            onThemeChanged: (_) {},
            syncService: h.service,
            snapshotRestoreEmail: '',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Restore Cloud Snapshot'), findsNothing);
    });
  });
}
