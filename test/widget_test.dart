import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger_app/config/app_config.dart';
import 'package:ledger_app/main.dart';
import 'package:ledger_app/models/friend.dart';
import 'package:ledger_app/models/transaction.dart';
import 'package:ledger_app/screens/friend_details_screen.dart';
import 'package:ledger_app/screens/home_screen.dart';
import 'package:ledger_app/screens/settings_screen.dart';
import 'package:ledger_app/services/apk_delta.dart';
import 'package:ledger_app/services/pdf_service.dart';
import 'package:ledger_app/services/storage_service.dart';
import 'package:ledger_app/services/update_service.dart';
import 'package:ledger_app/widgets/add_friend_dialog.dart';
import 'package:ledger_app/widgets/ledger_ui.dart';
import 'package:ledger_app/widgets/quick_calculator_tab.dart';
import 'package:ledger_app/widgets/transaction_dialogs.dart';
import 'package:ledger_app/widgets/update_info_card.dart';
import 'package:ledger_app/widgets/wavy_progress_indicator.dart';

class _FakeUpdateService extends UpdateService {
  final String abi;
  final UpdateInfo info;

  _FakeUpdateService({
    required this.abi,
    required this.info,
  });

  @override
  Future<String> getPrimaryAbi() async => abi;

  @override
  Future<UpdateInfo> checkForUpdate() async => info;
}

void main() {
  group('Friend and Transaction Unit Tests', () {
    test('Transaction serialization and deserialization', () {
      final tx = Transaction(
        amount: 150.50,
        date: DateTime.parse('2026-09-21T12:00:00.000Z'),
        reason: 'Lunch bill',
      );

      final json = tx.toJson();
      expect(json['amount'], 150.50);
      expect(json['reason'], 'Lunch bill');

      final deserialized = Transaction.fromJson(json);
      expect(deserialized.amount, 150.50);
      expect(deserialized.reason, 'Lunch bill');
    });

    test('Friend serialization and backward compatibility', () {
      final friend = Friend(
        id: '101',
        name: 'Alice',
        initialTransaction: 50.0,
        initialReason: 'Coffee',
      );

      final json = friend.toJson();
      expect(json.containsKey('borrowedItems'), false);

      final deserialized = Friend.fromJson(json);
      expect(deserialized.name, 'Alice');
      expect(deserialized.amountOwed, 50.0);
      expect(deserialized.transactions.length, 1);

      // Backward compatibility: JSON with legacy borrowedItems field
      final legacyJson = {
        'id': 'legacy_1',
        'name': 'Charlie',
        'amountOwed': 100.0,
        'transactions': [],
        'borrowedItems': [
          {'id': 'b1', 'name': 'Old Item'}
        ],
      };
      final legacyFriend = Friend.fromJson(legacyJson);
      expect(legacyFriend.name, 'Charlie');
      expect(legacyFriend.amountOwed, 100.0);
    });

    test('FriendStorage parseBackupJson valid input', () {
      final sampleBackup = jsonEncode([
        {
          'id': '1',
          'name': 'Bob',
          'amountOwed': 200.0,
          'transactions': [
            {'amount': 200.0, 'date': '2026-09-21T10:00:00.000', 'reason': 'Loan'}
          ]
        }
      ]);

      final friends = FriendStorage.parseBackupJson(sampleBackup);
      expect(friends.length, 1);
      expect(friends.first.name, 'Bob');
      expect(friends.first.amountOwed, 200.0);
    });

    test('Transaction correction records editHistory and preserves audit trail', () {
      final tx = Transaction(
        amount: 100.0,
        date: DateTime.parse('2026-10-01T10:00:00.000Z'),
        reason: 'Dinner',
      );

      expect(tx.isEdited, false);
      expect(tx.editHistory, isEmpty);

      tx.correct(
        newAmount: 120.0,
        newReason: 'Dinner + drinks',
        note: 'Forgot to add drinks',
      );

      expect(tx.isEdited, true);
      expect(tx.amount, 120.0);
      expect(tx.reason, 'Dinner + drinks');
      expect(tx.editHistory.length, 1);
      expect(tx.editHistory.first.previousAmount, 100.0);
      expect(tx.editHistory.first.previousReason, 'Dinner');
      expect(tx.editHistory.first.editNote, 'Forgot to add drinks');

      final json = tx.toJson();
      expect(json.containsKey('editHistory'), true);

      final deserialized = Transaction.fromJson(json);
      expect(deserialized.isEdited, true);
      expect(deserialized.amount, 120.0);
      expect(deserialized.editHistory.length, 1);
      expect(deserialized.editHistory.first.previousAmount, 100.0);
      expect(deserialized.editHistory.first.editNote, 'Forgot to add drinks');
    });

    test('Friend.correctTransaction recalculates amountOwed accurately', () {
      final friend = Friend(
        id: '201',
        name: 'David',
        initialTransaction: 100.0,
        initialReason: 'Concert ticket',
      );

      expect(friend.amountOwed, 100.0);
      expect(friend.transactions.first.amount, 100.0);

      friend.correctTransaction(
        friend.transactions.first,
        70.0,
        'Discounted ticket',
        note: 'Applied student discount',
      );

      expect(friend.amountOwed, 70.0);
      expect(friend.transactions.first.amount, 70.0);
      expect(friend.transactions.first.isEdited, true);
      expect(friend.transactions.first.editHistory.length, 1);
      expect(friend.transactions.first.editHistory.first.previousAmount, 100.0);

      friend.correctTransaction(
        friend.transactions.first,
        60.0,
        'VIP student ticket',
      );

      expect(friend.amountOwed, 60.0);
      expect(friend.transactions.first.amount, 60.0);
      expect(friend.transactions.first.editHistory.length, 2);
      expect(friend.transactions.first.editHistory[1].previousAmount, 70.0);

      friend.correctTransaction(
        friend.transactions.first,
        85.0,
        'Final ticket price',
      );

      expect(friend.amountOwed, 85.0);
      expect(friend.transactions.first.amount, 85.0);
      expect(friend.transactions.first.editHistory.length, 3);
      expect(friend.transactions.first.editHistory[2].previousAmount, 60.0);
    });

    test('PdfService generates valid PDF bytes with transactions', () async {
      final friend = Friend(
        id: 'pdf_test',
        name: 'Sara',
        initialTransaction: 250.0,
        initialReason: 'Hotel deposit',
      );

      final pdfBytes = await PdfService.generateStatementPdf(friend);
      expect(pdfBytes, isNotEmpty);
      expect(pdfBytes.length, greaterThan(1000));
    });

    test('FriendStorage parseBackupJson invalid input throws FormatException', () {
      expect(() => FriendStorage.parseBackupJson(''), throwsFormatException);
      expect(() => FriendStorage.parseBackupJson('{ "invalid": true }'), throwsFormatException);
      expect(() => FriendStorage.parseBackupJson('[{"no_name": 123}]'), throwsFormatException);
    });

    test('Friend creation with 0 initial transaction when amount and reason are empty', () {
      final friend = Friend(
        id: 'zero_1',
        name: 'ZeroTxFriend',
      );
      expect(friend.amountOwed, 0.0);
      expect(friend.transactions, isEmpty);
      expect(friend.transactionCycles, isEmpty);
    });

    test('Friend.transactionCycles groups settled cycles and trailing active cycle', () {
      final friend = Friend(id: 'cyc_1', name: 'Nadia');
      friend.addTransaction(Transaction(
        amount: 10.10,
        date: DateTime(2026, 10, 1, 10, 0),
        reason: 'Coffee',
      ));
      friend.addTransaction(Transaction(
        amount: 20.20,
        date: DateTime(2026, 10, 2, 12, 0),
        reason: 'Lunch',
      ));
      friend.addTransaction(Transaction(
        amount: -30.30,
        date: DateTime(2026, 10, 3, 18, 0),
        reason: 'Settled up',
      ));
      friend.addTransaction(Transaction(
        amount: -50.0,
        date: DateTime(2026, 10, 5, 9, 0),
        reason: 'Taxi',
      ));
      friend.addTransaction(Transaction(
        amount: 50.0,
        date: DateTime(2026, 10, 6, 15, 0),
        reason: 'Paid back',
      ));
      friend.addTransaction(Transaction(
        amount: 75.0,
        date: DateTime(2026, 10, 8, 20, 0),
        reason: 'Groceries',
      ));

      final cycles = friend.transactionCycles;
      expect(cycles.length, 3);

      expect(cycles[0].cycleNumber, 1);
      expect(cycles[0].isSettled, isTrue);
      expect(cycles[0].transactions.length, 3);
      expect(cycles[0].totalVolume, closeTo(30.30, 0.001));
      expect(cycles[0].netAmount, 0.0);

      expect(cycles[1].cycleNumber, 2);
      expect(cycles[1].isSettled, isTrue);
      expect(cycles[1].transactions.length, 2);
      expect(cycles[1].totalVolume, closeTo(50.0, 0.001));
      expect(cycles[1].netAmount, 0.0);

      expect(cycles[2].cycleNumber, 3);
      expect(cycles[2].isSettled, isFalse);
      expect(cycles[2].transactions.length, 1);
      expect(cycles[2].netAmount, closeTo(75.0, 0.001));
    });

    test('ApkDelta createPatch and applyPatch reconstruct modified binary accurately and save space', () {
      // Simulate a 64 KB binary with mostly unchanged data + a small modified section
      final oldBytes = Uint8List.fromList(
        List<int>.generate(65536, (i) => (i * 31 + (i >> 4)) & 0xFF),
      );
      final newBytes = Uint8List.fromList(oldBytes);
      // Modify 512 bytes in the middle and append 256 new bytes
      for (int i = 20000; i < 20512; i++) {
        newBytes[i] = (newBytes[i] ^ 0xA5) & 0xFF;
      }
      final extendedNew = Uint8List(newBytes.length + 256);
      extendedNew.setRange(0, newBytes.length, newBytes);
      for (int i = 0; i < 256; i++) {
        extendedNew[newBytes.length + i] = i;
      }

      final patch = ApkDelta.createPatch(oldBytes, extendedNew);
      expect(patch.length, lessThan(extendedNew.length ~/ 10));

      final reconstructed = ApkDelta.applyPatch(oldBytes, patch);
      expect(reconstructed, orderedEquals(extendedNew));

      // Corrupted magic throws FormatException
      final badPatch = Uint8List.fromList(patch)..[0] = 0x00;
      expect(() => ApkDelta.applyPatch(oldBytes, badPatch), throwsFormatException);
    });

    test('UpdateService.parseVersionJson selects matching ABI split APK and delta patch', () {
      final versionJson = <String, dynamic>{
        'version': '1.4.8',
        'buildNumber': 1012,
        'downloadUrl': 'https://example.com/ledger-v1.4.8-arm64-v8a.apk',
        'releaseNotes': 'Split APK + Delta patch test',
        'apks': {
          'arm64-v8a': {
            'url': 'https://example.com/ledger-v1.4.8-arm64-v8a.apk',
            'sha256': 'target_arm64_sha',
            'size': 20000000,
          },
          'armeabi-v7a': {
            'url': 'https://example.com/ledger-v1.4.8-armeabi-v7a.apk',
            'sha256': 'target_v7a_sha',
            'size': 18000000,
          },
        },
        'patches': [
          {
            'abi': 'arm64-v8a',
            'fromVersion': '1.4.7',
            'baseSha256': 'installed_arm64_sha',
            'targetSha256': 'target_arm64_sha',
            'url': 'https://example.com/patch-arm64.ldgpatch',
            'size': 2500000,
          },
        ],
      };

      // Device with matching arm64-v8a and matching installed SHA-256 -> gets delta patch
      final arm64Info = UpdateService.parseVersionJson(
        json: versionJson,
        currentVersion: '1.4.7',
        currentBuildNumber: 3011, // ABI-offset versionCode!
        device: const DeviceUpdateInfo(
          primaryAbi: 'arm64-v8a',
          supportedAbis: ['arm64-v8a', 'armeabi-v7a'],
          sourceApkPath: '/data/app/base.apk',
          installedApkSha256: 'installed_arm64_sha',
        ),
      );

      expect(arm64Info.hasUpdate, isTrue);
      expect(arm64Info.selectedAbi, 'arm64-v8a');
      expect(arm64Info.hasDeltaPatch, isTrue);
      expect(arm64Info.deltaPatchUrl, 'https://example.com/patch-arm64.ldgpatch');
      expect(arm64Info.savedBytes, 17500000);

      // Device with non-matching SHA-256 -> falls back cleanly to full split APK for its ABI
      final v7aInfo = UpdateService.parseVersionJson(
        json: versionJson,
        currentVersion: '1.4.5',
        currentBuildNumber: 1009,
        device: const DeviceUpdateInfo(
          primaryAbi: 'armeabi-v7a',
          supportedAbis: ['armeabi-v7a'],
          sourceApkPath: '/data/app/base.apk',
          installedApkSha256: 'older_sha',
        ),
      );

      expect(v7aInfo.hasUpdate, isTrue);
      expect(v7aInfo.selectedAbi, 'armeabi-v7a');
      expect(v7aInfo.downloadUrl, 'https://example.com/ledger-v1.4.8-armeabi-v7a.apk');
      expect(v7aInfo.hasDeltaPatch, isFalse);
    });
  });

  group('Widget Smoke Tests', () {
    testWidgets('App renders Ledger title screen', (WidgetTester tester) async {
      await tester.pumpWidget(const MyApp());
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(MyApp), findsOneWidget);
    });

    testWidgets('AddFriendDialog shows duplicate error in input bar and allows empty amount/reason', (WidgetTester tester) async {
      String? addedName;
      String? addedAmount;
      String? addedReason;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AddFriendDialog(
              isDark: false,
              existingNames: const ['Alice'],
              onAdd: (name, amount, reason, isGiving) {
                addedName = name;
                addedAmount = amount;
                addedReason = reason;
              },
            ),
          ),
        ),
      );

      await tester.enterText(find.widgetWithText(TextField, 'NAME'), 'alice');
      await tester.tap(find.text('SAVE'));
      await tester.pump();

      expect(find.text('alice already exists.'), findsOneWidget);
      expect(addedName, isNull);

      await tester.enterText(find.widgetWithText(TextField, 'NAME'), 'Bob');
      await tester.pump();
      expect(find.text('alice already exists.'), findsNothing);

      await tester.tap(find.text('SAVE'));
      await tester.pump();

      expect(addedName, 'Bob');
      expect(addedAmount, '');
      expect(addedReason, '');
    });

    testWidgets('Calculator tab calculates amount and opens Add Transaction pre-filled', (WidgetTester tester) async {
      final friend = Friend(id: 'calc_1', name: 'Karim');
      bool saved = false;

      await tester.pumpWidget(
        MaterialApp(
          home: FriendDetailsPage(
            friend: friend,
            onSave: () => saved = true,
            isDark: true,
          ),
        ),
      );

      // Switch to CALCULATOR tab
      await tester.tap(find.text('CALCULATOR'));
      await tester.pumpAndSettle();

      // Calculate 25 + 15 = 40
      await tester.tap(find.widgetWithText(ElevatedButton, '2'));
      await tester.tap(find.widgetWithText(ElevatedButton, '5'));
      await tester.tap(find.widgetWithText(ElevatedButton, '+'));
      await tester.tap(find.widgetWithText(ElevatedButton, '1'));
      await tester.tap(find.widgetWithText(ElevatedButton, '5'));
      await tester.pump();

      expect(find.text('40.00 MAD'), findsOneWidget);

      // Validate calculation via the check button -> opens ADD TRANSACTION dialog with 40 pre-filled
      await tester.tap(find.byIcon(Icons.check));
      await tester.pumpAndSettle();

      expect(find.text('ADD TRANSACTION'), findsOneWidget);
      final amountField = tester.widget<TextField>(
        find.widgetWithText(TextField, 'AMOUNT (MAD)'),
      );
      expect(amountField.controller?.text, '40');

      // Enter reason and save
      await tester.enterText(find.widgetWithText(TextField, 'REASON'), 'Shared taxi');
      await tester.tap(find.text('SAVE'));
      await tester.pumpAndSettle();

      expect(saved, isTrue);
      expect(friend.amountOwed, 40.0);
      expect(friend.transactions.length, 1);
      expect(friend.transactions.first.reason, 'Shared taxi');
    });

    testWidgets('Archive feature: auto-archive 0 balance, manual long-press archive, search symbol, and archive screen', (WidgetTester tester) async {
      final activeFriend = Friend(
        id: 'f1',
        name: 'ActiveSam',
        initialTransaction: 120.0,
        initialReason: 'Groceries',
      );
      final zeroFriend = Friend(
        id: 'f2',
        name: 'SettledZack',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LedgerHome(
            isDark: true,
            onThemeChanged: (_) {},
            initialFriends: [activeFriend, zeroFriend],
            initialAutoArchive: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. SettledZack (0 balance) is automatically archived and hidden from main list
      expect(find.widgetWithText(ListTile, 'ActiveSam'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'SettledZack'), findsNothing);
      expect(zeroFriend.isArchived, isTrue);

      // 2. Searching shows archived friends with an archive symbol to the right
      await tester.enterText(find.byType(TextField), 'SettledZack');
      await tester.pumpAndSettle();

      final zackTile = find.widgetWithText(ListTile, 'SettledZack');
      expect(zackTile, findsOneWidget);
      expect(
        find.descendant(of: zackTile, matching: find.byIcon(Icons.archive_outlined)),
        findsOneWidget,
      );

      // Clear search
      await tester.tap(find.byIcon(Icons.clear));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'SettledZack'), findsNothing);

      // 3. Long-press (hold) on ActiveSam and click Archive in the contextual AppBar
      await tester.longPress(find.widgetWithText(ListTile, 'ActiveSam'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Archive'), findsOneWidget);
      await tester.tap(find.byTooltip('Archive'));
      await tester.pumpAndSettle();

      expect(activeFriend.isArchived, isTrue);
      expect(find.widgetWithText(ListTile, 'ActiveSam'), findsNothing);

      // 4. Open Archive screen via the Archive button next to the filter buttons
      await tester.tap(find.byTooltip('Archived'));
      await tester.pumpAndSettle();

      expect(find.text('ARCHIVED'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'ActiveSam'), findsOneWidget);
      expect(find.widgetWithText(ListTile, 'SettledZack'), findsOneWidget);

      // 5. Long-press ActiveSam in Archive screen and click Unarchive
      await tester.longPress(find.widgetWithText(ListTile, 'ActiveSam'));
      await tester.pumpAndSettle();

      expect(find.byTooltip('Unarchive'), findsOneWidget);
      await tester.tap(find.byTooltip('Unarchive'));
      await tester.pumpAndSettle();

      expect(activeFriend.isArchived, isFalse);
      expect(find.widgetWithText(ListTile, 'ActiveSam'), findsNothing); // Removed from Archive view

      // Navigate back to Home screen
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'ActiveSam'), findsOneWidget);
    });

    testWidgets('SettingsPage shows simplified Dark Mode and hides Auto-Archive toggle and button descriptions', (WidgetTester tester) async {
      bool? toggledDark;
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsPage(
            storage: FriendStorage(),
            isDark: true,
            onThemeChanged: (val) => toggledDark = val,
          ),
        ),
      );
      await tester.pump();

      final darkModeSwitch = find.widgetWithText(SwitchListTile, 'Dark Mode');
      expect(darkModeSwitch, findsOneWidget);
      expect(find.text('Nothing Dark Mode'), findsNothing);
      expect(find.text('Monochrome with Red Accents'), findsNothing);
      expect(find.text('Auto-Archive 0 Balance'), findsNothing);
      expect(find.text('Open copyable text'), findsNothing);
      expect(find.text('Paste backup text to restore data'), findsNothing);
      expect(find.text('Fetch latest release from GitHub'), findsNothing);

      await tester.tap(darkModeSwitch);
      await tester.pump();
      expect(toggledDark, isFalse);
    });

    testWidgets('FriendDetailsPage folds settled cycles and unfolds on click', (WidgetTester tester) async {
      final friend = Friend(id: 'fold_1', name: 'Youssef');
      // Cycle 1 (settled)
      friend.addTransaction(Transaction(
        amount: 60.0,
        date: DateTime(2026, 10, 1, 10, 0),
        reason: 'Old Coffee',
      ));
      friend.addTransaction(Transaction(
        amount: -60.0,
        date: DateTime(2026, 10, 2, 11, 0),
        reason: 'Settled up',
      ));
      // Cycle 2 (settled)
      friend.addTransaction(Transaction(
        amount: 100.0,
        date: DateTime(2026, 10, 4, 14, 0),
        reason: 'Old Dinner',
      ));
      friend.addTransaction(Transaction(
        amount: -100.0,
        date: DateTime(2026, 10, 5, 16, 0),
        reason: 'Settled up',
      ));
      // Active cycle
      friend.addTransaction(Transaction(
        amount: 45.0,
        date: DateTime(2026, 10, 7, 19, 0),
        reason: 'Active Snacks',
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: FriendDetailsPage(
            friend: friend,
            onSave: () {},
            isDark: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Active transaction is visible immediately and no gray LedgerCard boxes are rendered
      expect(find.text('Active Snacks'), findsOneWidget);
      expect(find.byType(LedgerCard), findsNothing);
      expect(find.text('EXPAND ALL'), findsNothing);
      expect(find.text('FOLD ALL'), findsNothing);

      // Multiple settled cycles are compacted under a single collapsed "Settled history" row
      expect(find.text('Settled history'), findsOneWidget);
      expect(find.text('2 cycles · 4 transactions'), findsOneWidget);
      expect(find.text('2026-10-04 → 2026-10-05'), findsNothing);
      expect(find.text('2026-10-01 → 2026-10-02'), findsNothing);
      expect(find.text('Old Dinner'), findsNothing);
      expect(find.text('Old Coffee'), findsNothing);

      // Expand "Settled history" to reveal the settled cycles (still folded individually)
      await tester.tap(find.byKey(const Key('settled_history_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('2026-10-04 → 2026-10-05'), findsOneWidget);
      expect(find.text('2026-10-01 → 2026-10-02'), findsOneWidget);
      expect(find.text('2 transactions'), findsNWidgets(2));
      expect(find.text('SETTLED CYCLE #2'), findsNothing);
      expect(find.text('SETTLED CYCLE #1'), findsNothing);
      expect(find.text('Old Dinner'), findsNothing);
      expect(find.text('Old Coffee'), findsNothing);

      // Tap Cycle #2 date range to unfold it
      await tester.tap(find.text('2026-10-04 → 2026-10-05'));
      await tester.pumpAndSettle();
      expect(find.text('Old Dinner'), findsOneWidget);
      expect(find.text('Old Coffee'), findsNothing);

      // Folding "Settled history" compacts everything back to 1 row and resets inner expansion
      await tester.tap(find.byKey(const Key('settled_history_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('2026-10-04 → 2026-10-05'), findsNothing);
      expect(find.text('Old Dinner'), findsNothing);

      // Re-opening "Settled history" shows individual cycles cleanly folded
      await tester.tap(find.byKey(const Key('settled_history_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('2026-10-04 → 2026-10-05'), findsOneWidget);
      expect(find.text('Old Dinner'), findsNothing);

      // Verify simplified Settle Up dialog message
      await tester.tap(find.byIcon(Icons.handshake));
      await tester.pumpAndSettle();
      expect(find.text('Settle difference with 45.00 MAD'), findsOneWidget);
      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();

      // Verify Delete Friend is inside the overflow menu (not directly beside Settle Up)
      // and warns when the friend still has an active balance.
      expect(find.byIcon(Icons.delete_forever), findsNothing);
      await tester.tap(find.byKey(const Key('friend_more_menu_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Friend'));
      await tester.pumpAndSettle();
      expect(
        find.text('Warning: Youssef still has an active balance of +45.00 MAD.'),
        findsOneWidget,
      );
      await tester.tap(find.text('CANCEL'));
      await tester.pumpAndSettle();
    });

    testWidgets('FriendDetailsPage shows single settled cycle directly without group wrapper', (WidgetTester tester) async {
      final friend = Friend(id: 'fold_single', name: 'Nadia');
      friend.addTransaction(Transaction(
        amount: 80.0,
        date: DateTime(2026, 10, 1, 10, 0),
        reason: 'Lunch',
      ));
      friend.addTransaction(Transaction(
        amount: -80.0,
        date: DateTime(2026, 10, 2, 11, 0),
        reason: 'Settled up',
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: FriendDetailsPage(
            friend: friend,
            onSave: () {},
            isDark: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(LedgerCard), findsNothing);
      expect(find.text('Settled history'), findsNothing);
      expect(find.text('2026-10-01 → 2026-10-02'), findsOneWidget);
      expect(find.text('Lunch'), findsNothing);

      await tester.tap(find.text('2026-10-01 → 2026-10-02'));
      await tester.pumpAndSettle();
      expect(find.text('Lunch'), findsOneWidget);
    });

    testWidgets('SettingsPage shows View Data and hides Import, Export, and Wipe Data', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsPage(
            storage: FriendStorage(),
            isDark: true,
            onThemeChanged: (_) {},
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Import Data'), findsNothing);
      expect(find.text('Export Data'), findsNothing);
      expect(find.text('Wipe Data'), findsNothing);
      expect(find.byKey(const Key('settings_view_data_tile')), findsOneWidget);
      expect(find.text('View Data'), findsOneWidget);
    });

    test('FriendStorage recovers automatically from .bak when primary JSON is corrupted', () async {
      final tempDir = await Directory.systemTemp.createTemp('ledger_bak_test_');
      addTearDown(() {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final storage = FriendStorage(directoryProvider: () async => tempDir);
      final f1 = Friend(id: 'f1', name: 'Amina', initialTransaction: 120.0, initialReason: 'Rent');
      await storage.writeToFile([f1]);

      // Second write rotates the first valid file into friends_data.json.bak.
      final f2 = Friend(id: 'f2', name: 'Hassan', initialTransaction: 50.0, initialReason: 'Tea');
      await storage.writeToFile([f1, f2]);

      final mainFile = File('${tempDir.path}/friends_data.json');
      await mainFile.writeAsString('{"broken":', flush: true);

      final recovered = await storage.readFile();
      expect(recovered.length, 1);
      expect(recovered.single.name, 'Amina');
      expect(recovered.single.amountOwed, 120.0);
    });

    testWidgets('LedgerHome delete friend shows 5s UNDO bar and restores friend on tap', (WidgetTester tester) async {
      final friend = Friend(
        id: 'undo_1',
        name: 'Tarik',
        initialTransaction: 80.0,
        initialReason: 'Fuel',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LedgerHome(
            isDark: true,
            onThemeChanged: (_) {},
            initialFriends: [friend],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ListTile, 'Tarik'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('friend_more_menu_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Friend'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('DELETE'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ListTile, 'Tarik'), findsNothing);
      expect(find.text('Deleted Tarik'), findsOneWidget);
      expect(find.text('UNDO'), findsOneWidget);

      await tester.tap(find.text('UNDO'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Tarik'), findsOneWidget);
    });

    test('Friend.generateId produces unique fr_ IDs without spaces', () {
      final ids = List.generate(20, (_) => Friend.generateId());
      expect(ids.toSet().length, 20);
      for (final id in ids) {
        expect(id.startsWith('fr_'), isTrue);
        expect(id.contains(' '), isFalse);
      }
    });

    test('Transaction.fromJson and TransactionEdit.fromJson recover from malformed dates', () {
      final tx = Transaction.fromJson({
        'amount': 42.0,
        'date': 'not-a-valid-date',
        'reason': 'Coffee',
        'editHistory': [
          {
            'previousAmount': 40.0,
            'previousReason': 'Tea',
            'editedAt': 'also-invalid',
          },
        ],
      });
      expect(tx.amount, 42.0);
      expect(tx.reason, 'Coffee');
      expect(tx.editHistory.length, 1);
      expect(tx.editHistory.first.previousAmount, 40.0);
    });

    test('PdfService generates PDF cleanly for out-of-order and settled transactions', () async {
      final friend = Friend(id: 'pdf_order', name: 'Mona');
      friend.addTransaction(Transaction(
        amount: -100.0,
        date: DateTime(2026, 10, 5),
        reason: 'Later payment',
      ));
      friend.addTransaction(Transaction(
        amount: 100.0,
        date: DateTime(2026, 10, 1),
        reason: 'Earlier loan',
      ));
      final bytes = await PdfService.generateStatementPdf(friend);
      expect(bytes, isNotEmpty);
      expect(bytes.length, greaterThan(1000));
    });

    test('Concurrent FriendStorage.writeToFile calls serialize cleanly', () async {
      final tempDir = await Directory.systemTemp.createTemp('ledger_concurrent_');
      addTearDown(() {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final storage = FriendStorage(directoryProvider: () async => tempDir);
      await Future.wait(
        List.generate(
          8,
          (i) => storage.writeToFile([
            Friend(id: 'f_$i', name: 'Friend $i', initialTransaction: i + 1.0),
          ]),
        ),
      );
      final loaded = await storage.readFile();
      expect(loaded.length, 1);
    });

    test('AppConfig.canRestoreCloudSnapshots checks allow-list case-insensitively', () {
      expect(AppConfig.canRestoreCloudSnapshots('user@example.com'), isFalse);
      expect(
        AppConfig.canRestoreCloudSnapshots(
          'Admin@Example.COM ',
          overrideAllowedEmail: 'admin@example.com',
        ),
        isTrue,
      );
      expect(
        AppConfig.canRestoreCloudSnapshots(
          'other@example.com',
          overrideAllowedEmail: 'admin@example.com',
        ),
        isFalse,
      );
    });

    testWidgets('EditTransactionDialog shows inline error and skips no-op edits', (WidgetTester tester) async {
      final tx = Transaction(
        amount: 50.0,
        date: DateTime(2026, 10, 1),
        reason: 'Taxi',
      );
      double? savedAmt;
      String? savedReason;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EditTransactionDialog(
              transaction: tx,
              isDark: true,
              onShowHistory: () {},
              onSave: (amt, reason) {
                savedAmt = amt;
                savedReason = reason;
              },
            ),
          ),
        ),
      );

      // Invalid amount shows inline error instead of failing silently
      await tester.enterText(find.widgetWithText(TextField, 'AMOUNT'), '-5');
      await tester.tap(find.text('SAVE'));
      await tester.pump();
      expect(find.text('Please enter a valid amount greater than 0.'), findsOneWidget);
      expect(savedAmt, isNull);

      // Valid unchanged values still call onSave cleanly (guarded in FriendDetailsPage)
      await tester.enterText(find.widgetWithText(TextField, 'AMOUNT'), '50.00');
      await tester.tap(find.text('SAVE'));
      await tester.pump();
      expect(savedAmt, 50.0);
      expect(savedReason, 'Taxi');
    });

    testWidgets('FriendDetailsPage skips editHistory entry on unchanged save', (WidgetTester tester) async {
      final friend = Friend(
        id: 'noop_1',
        name: 'Salma',
        initialTransaction: 75.0,
        initialReason: 'Books',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: FriendDetailsPage(
            friend: friend,
            onSave: () {},
            isDark: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Books'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SAVE'));
      await tester.pumpAndSettle();
      expect(friend.transactions.first.isEdited, isFalse);
      expect(friend.transactions.first.editHistory, isEmpty);
    });

    testWidgets('QuickCalculatorTab caps long input and guards divide by zero', (WidgetTester tester) async {
      final controller = QuickCalculatorController();
      String? validated;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuickCalculatorTab(
              isDark: true,
              controller: controller,
              onValidate: (amt, _) => validated = amt,
            ),
          ),
        ),
      );

      // Tap '9' 16 times -> capped at 12 digits
      for (int i = 0; i < 16; i++) {
        await tester.tap(find.widgetWithText(ElevatedButton, '9'));
      }
      await tester.pump();
      expect(controller.currentInput.length, 12);

      // Reset, compute 8 ÷ 0, validate -> shows SnackBar, does not validate
      await tester.tap(find.widgetWithText(ElevatedButton, 'C'));
      await tester.tap(find.widgetWithText(ElevatedButton, '8'));
      await tester.tap(find.widgetWithText(ElevatedButton, '÷'));
      await tester.tap(find.widgetWithText(ElevatedButton, '0'));
      await tester.tap(find.byIcon(Icons.check));
      await tester.pump();
      expect(find.text('Cannot divide by zero.'), findsOneWidget);
      expect(validated, isNull);
    });

    testWidgets('LedgerHome Date sort uses true latest transaction date', (WidgetTester tester) async {
      final olderLastButNewerTx = Friend(id: 'd1', name: 'FirstLatest');
      olderLastButNewerTx.transactions.addAll([
        Transaction(amount: 10, date: DateTime(2026, 12, 20), reason: 'Newer'),
        Transaction(amount: 20, date: DateTime(2026, 10, 1), reason: 'Older'),
      ]);
      olderLastButNewerTx.recalculateBalance();

      final midFriend = Friend(id: 'd2', name: 'SecondLatest');
      midFriend.transactions.add(
        Transaction(amount: 15, date: DateTime(2026, 11, 15), reason: 'Mid'),
      );
      midFriend.recalculateBalance();

      await tester.pumpWidget(
        MaterialApp(
          home: LedgerHome(
            isDark: true,
            onThemeChanged: (_) {},
            initialFriends: [midFriend, olderLastButNewerTx],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Sort'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sort by Date'));
      await tester.pumpAndSettle();

      final firstY = tester.getTopLeft(find.widgetWithText(ListTile, 'FirstLatest')).dy;
      final secondY = tester.getTopLeft(find.widgetWithText(ListTile, 'SecondLatest')).dy;
      expect(firstY, lessThan(secondY));
    });

    testWidgets('SettingsPage caches getDeviceAbi and never calls getDeviceUpdateInfo', (WidgetTester tester) async {
      const packageInfoChannel = MethodChannel('dev.fluttercommunity.plus/package_info');
      const updaterChannel = MethodChannel('com.koumori.ledger/updater');
      int abiCalls = 0;
      int fullInfoCalls = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(packageInfoChannel, (call) async {
        if (call.method == 'getAll') {
          return <String, dynamic>{
            'appName': 'Ledger',
            'packageName': 'com.koumori.ledger',
            'version': '1.5.1',
            'buildNumber': '1015',
            'buildSignature': '',
            'installerStore': null,
          };
        }
        return null;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(updaterChannel, (call) async {
        if (call.method == 'getDeviceAbi') {
          abiCalls++;
          return 'arm64-v8a';
        }
        if (call.method == 'getDeviceUpdateInfo') {
          fullInfoCalls++;
          return <String, dynamic>{'primaryAbi': 'arm64-v8a'};
        }
        return null;
      });

      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(packageInfoChannel, null);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(updaterChannel, null);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: SettingsPage(
            storage: FriendStorage(),
            isDark: false,
            onThemeChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Toggle Dark Mode to force rebuild
      await tester.tap(find.widgetWithText(SwitchListTile, 'Dark Mode'));
      await tester.pumpAndSettle();

      expect(abiCalls, 1);
      expect(fullInfoCalls, 0);
      expect(find.text('1.5.1 (1015) • arm64-v8a'), findsOneWidget);
    });

    test('SettingsStorage persists lastUpdateCheckAt round-trip', () async {
      final tempDir = await Directory.systemTemp.createTemp('ledger_check_');
      addTearDown(() {
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final storage = SettingsStorage(directoryProvider: () async => tempDir);
      expect(await storage.readLastUpdateCheckAt(), isNull);
      final ts = DateTime.utc(2026, 12, 27, 0, 30);
      await storage.writeLastUpdateCheckAt(ts);
      final read = await storage.readLastUpdateCheckAt();
      expect(read, isNotNull);
      expect(read!.toUtc(), ts);
    });

    test('UpdateCancelToken flips cancelled state', () {
      final token = UpdateCancelToken();
      expect(token.isCancelled, isFalse);
      token.cancel();
      expect(token.isCancelled, isTrue);
    });

    testWidgets('WavyProgressIndicator renders determinate and indeterminate states', (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                WavyProgressIndicator(
                  value: 0.65,
                  color: Color(0xFFD71921),
                  trackColor: Colors.white24,
                ),
                WavyProgressIndicator(
                  value: null,
                  color: Color(0xFFD71921),
                  trackColor: Colors.white24,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(WavyProgressIndicator), findsNWidgets(2));
    });

    for (final isDark in [true, false]) {
      testWidgets('UpdateInfoCard renders version, delta badge, and details (${isDark ? 'dark' : 'light'})', (WidgetTester tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: isDark ? ThemeData.dark() : ThemeData.light(),
            home: Scaffold(
              body: UpdateInfoCard(
                isDark: isDark,
                versionLabel: 'New version',
                versionValue: 'v1.5.1 → v1.5.2',
                badgeText: 'Delta −90%',
                badgeColor: Colors.green,
                details: const [
                  UpdateDetailTileData(
                    label: 'Patch size',
                    value: '1.80 MB',
                    sublabel: 'Full: 18.00 MB',
                  ),
                  UpdateDetailTileData(
                    label: 'Arch',
                    value: 'arm64-v8a',
                  ),
                ],
              ),
            ),
          ),
        );
        expect(find.text('v1.5.1 → v1.5.2'), findsOneWidget);
        expect(find.text('DELTA −90%'), findsOneWidget);
        expect(find.text('1.80 MB'), findsOneWidget);
        expect(find.text('Full: 18.00 MB'), findsOneWidget);
        expect(find.text('arm64-v8a'), findsOneWidget);
      });
    }

    testWidgets('UpdatesPage renders up-to-date and available delta states cleanly', (WidgetTester tester) async {
      const packageInfoChannel = MethodChannel('dev.fluttercommunity.plus/package_info');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(packageInfoChannel, (call) async {
        if (call.method == 'getAll') {
          return <String, dynamic>{
            'appName': 'Ledger',
            'packageName': 'com.koumori.ledger',
            'version': '1.5.1',
            'buildNumber': '1015',
            'buildSignature': '',
            'installerStore': null,
          };
        }
        return null;
      });

      final tempDir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('ledger_updates_ui_'),
      ))!;
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(packageInfoChannel, null);
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final settingsStorage = SettingsStorage(directoryProvider: () async => tempDir);

      // 1. Up to date
      final upToDateService = _FakeUpdateService(
        abi: 'arm64-v8a',
        info: UpdateInfo(
          latestVersion: '1.5.1',
          latestBuildNumber: 1015,
          downloadUrl: '',
          releaseNotes: '',
          hasUpdate: false,
          currentVersion: '1.5.1',
          currentBuildNumber: 1015,
          selectedAbi: 'arm64-v8a',
        ),
      );
      Future<void> waitForText(String text) async {
        for (int i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await tester.pump(const Duration(milliseconds: 50));
          if (find.text(text).evaluate().isNotEmpty) return;
        }
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: UpdatesPage(
            isDark: true,
            settingsStorage: settingsStorage,
            updateService: upToDateService,
          ),
        ),
      );
      await waitForText("You're up to date");
      final visibleTexts = find
          .byType(Text)
          .evaluate()
          .map((e) => (e.widget as Text).data ?? '')
          .where((s) => s.isNotEmpty)
          .toList();
      expect(
        find.text("You're up to date"),
        findsOneWidget,
        reason: 'Visible texts: $visibleTexts',
      );
      expect(find.text('CHECK FOR UPDATES'), findsOneWidget);
      expect(find.text('Build'), findsOneWidget);
      expect(find.text('1015'), findsWidgets);
      expect(find.text('LATEST'), findsOneWidget);
      expect(find.byIcon(Icons.verified_rounded), findsNothing);

      // 2. Update available with delta patch (light mode)
      final availableService = _FakeUpdateService(
        abi: 'arm64-v8a',
        info: UpdateInfo(
          latestVersion: '1.5.2',
          latestBuildNumber: 1016,
          downloadUrl: 'https://example.com/ledger-v1.5.2-arm64-v8a.apk',
          releaseNotes: 'Smoother updates with wavy progress bar.',
          hasUpdate: true,
          currentVersion: '1.5.1',
          currentBuildNumber: 1015,
          selectedAbi: 'arm64-v8a',
          fullApkSizeBytes: 18000000,
          deltaPatchUrl: 'https://example.com/patch.ldgpatch',
          deltaPatchSizeBytes: 1800000,
          deltaTargetSha256: 'abc123',
          sourceApkPath: '/data/app/base.apk',
          publishedAt: '2026-12-27T00:00:00Z',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: ThemeData.light(),
          home: UpdatesPage(
            isDark: false,
            settingsStorage: settingsStorage,
            updateService: availableService,
          ),
        ),
      );
      await waitForText('Update available');
      final availTexts = find
          .byType(Text)
          .evaluate()
          .map((e) => (e.widget as Text).data ?? '')
          .where((s) => s.isNotEmpty)
          .toList();
      expect(
        find.text('Update available'),
        findsOneWidget,
        reason: 'Visible texts: $availTexts',
      );
      expect(find.text('DELTA −90%'), findsOneWidget);
      expect(find.text('Architecture'), findsOneWidget);
      expect(find.text('arm64-v8a'), findsOneWidget);
      expect(find.text('Released'), findsOneWidget);
      expect(find.text("WHAT'S NEW"), findsOneWidget);
      expect(find.text('Smoother updates with wavy progress bar.'), findsOneWidget);
      expect(find.textContaining('DOWNLOAD ('), findsOneWidget);
    });
  });
}
