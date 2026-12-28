import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger_app/models/friend.dart';
import 'package:ledger_app/screens/friend_details_screen.dart';
import 'package:ledger_app/screens/home_screen.dart';
import 'package:ledger_app/screens/settings_screen.dart';
import 'package:ledger_app/services/storage_service.dart';
import 'package:ledger_app/services/update_service.dart';
import 'package:ledger_app/theme/ledger_theme.dart';
import 'package:ledger_app/widgets/ledger_ui.dart';

class _FailingUpdateService extends UpdateService {
  final Object error;

  _FailingUpdateService(this.error);

  @override
  Future<String> getPrimaryAbi() async => 'arm64-v8a';

  @override
  Future<UpdateInfo> checkForUpdate() async => throw error;
}

class _StubVersionUpdateService extends UpdateService {
  final String? availableVersion;
  int checkCalls = 0;

  _StubVersionUpdateService(this.availableVersion);

  @override
  Future<String> getPrimaryAbi() async => 'arm64-v8a';

  @override
  Future<String?> checkForAvailableVersion() async {
    checkCalls++;
    return availableVersion;
  }
}

void main() {
  group('formatMad', () {
    test('formats thousands separators', () {
      expect(formatMad(12450.75), '12,450.75 MAD');
      expect(formatMad(1000000), '1,000,000.00 MAD');
      expect(formatMad(999.5), '999.50 MAD');
    });

    test('formats negative values', () {
      expect(formatMad(-75.0), '-75.00 MAD');
      expect(formatMad(-12450.75), '-12,450.75 MAD');
    });

    test('formats signed values when requested', () {
      expect(formatMad(85.5, signed: true), '+85.50 MAD');
      expect(formatMad(-60, signed: true), '-60.00 MAD');
      expect(formatMad(0.0, signed: true), '0.00 MAD');
    });

    test('treats near-zero values below epsilon as unsigned zero', () {
      expect(formatMad(0.004), '0.00 MAD');
      expect(formatMad(-0.004), '0.00 MAD');
      expect(formatMad(0.004, signed: true), '0.00 MAD');
      expect(formatMad(-0.004, signed: true), '0.00 MAD');
    });
  });

  group('formatRelativeDay', () {
    test('formats same day, yesterday, and 2-6 days ago', () {
      final now = DateTime(2026, 12, 27, 14, 30);
      expect(
        formatRelativeDay(DateTime(2026, 12, 27, 0, 5), now: now),
        'Today',
      );
      expect(
        formatRelativeDay(DateTime(2026, 12, 26, 23, 55), now: now),
        'Yesterday',
      );
      expect(
        formatRelativeDay(DateTime(2026, 12, 25, 12, 0), now: now),
        '2 days ago',
      );
      expect(
        formatRelativeDay(DateTime(2026, 12, 21, 12, 0), now: now),
        '6 days ago',
      );
    });

    test('formats 7+ days ago and future dates as ISO date', () {
      final now = DateTime(2026, 12, 27, 14, 30);
      expect(
        formatRelativeDay(DateTime(2026, 12, 20, 12, 0), now: now),
        '2026-12-20',
      );
      expect(
        formatRelativeDay(DateTime(2026, 12, 29, 12, 0), now: now),
        '2026-12-29',
      );
    });

    test('normalizes explicit UTC now to local calendar day', () {
      final localDate = DateTime(2026, 12, 27, 12, 0);
      final utcNow = localDate.toUtc();
      expect(formatRelativeDay(localDate, now: utcNow), 'Today');
      expect(
        formatRelativeDay(
          localDate.subtract(const Duration(days: 1)),
          now: utcNow,
        ),
        'Yesterday',
      );
    });
  });

  for (final isDark in [true, false]) {
    final mode = isDark ? 'dark' : 'light';

    testWidgets('DirectionToggle switches between lent and borrowed ($mode)', (
      WidgetTester tester,
    ) async {
      bool? lastValue;
      bool isGiving = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: isDark ? LedgerTheme.dark() : LedgerTheme.light(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return DirectionToggle(
                  isGiving: isGiving,
                  isDark: isDark,
                  onChanged: (val) {
                    lastValue = val;
                    setState(() => isGiving = val);
                  },
                );
              },
            ),
          ),
        ),
      );

      expect(find.text('They owe me'), findsOneWidget);
      expect(find.text('I lent (+)'), findsOneWidget);
      expect(find.text('I owe them'), findsOneWidget);
      expect(find.text('I borrowed (-)'), findsOneWidget);

      await tester.tap(find.text('I owe them'));
      await tester.pump();
      expect(lastValue, isTrue);

      await tester.tap(find.text('They owe me'));
      await tester.pump();
      expect(lastValue, isFalse);
    });

    testWidgets('FriendTile displays balances, direction, and badges ($mode)', (
      WidgetTester tester,
    ) async {
      final positive = Friend(
        id: 'pos_1',
        name: 'Alice',
        initialTransaction: 1250.0,
        initialReason: 'Rent',
      );
      final negative = Friend(
        id: 'neg_1',
        name: 'Bob',
        initialTransaction: -75.0,
        initialReason: 'Dinner',
      );
      final zero = Friend(id: 'zero_1', name: 'Cara');
      final archivedSelected = Friend(
        id: 'arch_1',
        name: 'Dan',
        isArchived: true,
        initialTransaction: 20.0,
        initialReason: 'Coffee',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: isDark ? LedgerTheme.dark() : LedgerTheme.light(),
          home: Scaffold(
            body: ListView(
              children: [
                FriendTile(
                  friend: positive,
                  isDark: isDark,
                  isSelected: false,
                  onTap: () {},
                  onLongPress: () {},
                ),
                FriendTile(
                  friend: negative,
                  isDark: isDark,
                  isSelected: false,
                  onTap: () {},
                  onLongPress: () {},
                ),
                FriendTile(
                  friend: zero,
                  isDark: isDark,
                  isSelected: false,
                  onTap: () {},
                  onLongPress: () {},
                ),
                FriendTile(
                  friend: archivedSelected,
                  isDark: isDark,
                  isSelected: true,
                  onTap: () {},
                  onLongPress: () {},
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('1,250.00 MAD'), findsOneWidget);
      expect(find.text('owes you'), findsNWidgets(2));
      expect(find.text('75.00 MAD'), findsOneWidget);
      expect(find.text('you owe'), findsOneWidget);
      expect(find.text('settled'), findsOneWidget);
      expect(find.text('No entries yet'), findsOneWidget);
      expect(find.byIcon(Icons.archive_outlined), findsOneWidget);
      expect(find.byIcon(Icons.check), findsOneWidget);
    });
  }

  testWidgets('LedgerHome ChoiceChip filters filter friends by balance', (
    WidgetTester tester,
  ) async {
    final owedToMe = Friend(
      id: 'f_pos',
      name: 'Nadia',
      initialTransaction: 200.0,
      initialReason: 'Tickets',
    );
    final iOwe = Friend(
      id: 'f_neg',
      name: 'Mehdi',
      initialTransaction: -90.0,
      initialReason: 'Lunch',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: LedgerTheme.dark(),
        home: LedgerHome(
          isDark: true,
          onThemeChanged: (_) {},
          initialFriends: [owedToMe, iOwe],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.widgetWithText(ListTile, 'Nadia'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Mehdi'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'They owe me'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Nadia'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Mehdi'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'I owe'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Nadia'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Mehdi'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Nadia'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Mehdi'), findsOneWidget);
  });

  testWidgets('FriendDetailsPage balance card and SETTLE UP flow', (
    WidgetTester tester,
  ) async {
    final friend = Friend(
      id: 'settle_1',
      name: 'Alice',
      initialTransaction: 150.0,
      initialReason: 'Trip',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: LedgerTheme.dark(),
        home: FriendDetailsPage(friend: friend, onSave: () {}, isDark: true),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Alice owes you'), findsOneWidget);
    expect(find.text('SETTLE UP'), findsOneWidget);

    await tester.tap(find.text('SETTLE UP'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SETTLE'));
    await tester.pumpAndSettle();

    expect(friend.hasZeroBalance, isTrue);
    expect(find.text('All settled'), findsOneWidget);
    expect(find.text('SETTLE UP'), findsNothing);
  });

  for (final isDark in [true, false]) {
    final mode = isDark ? 'dark' : 'light';

    testWidgets('UpdatesPage renders error banner clearly ($mode)', (
      WidgetTester tester,
    ) async {
      const packageInfoChannel = MethodChannel(
        'dev.fluttercommunity.plus/package_info',
      );
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(packageInfoChannel, (call) async {
            if (call.method == 'getAll') {
              return <String, dynamic>{
                'appName': 'Ledger',
                'packageName': 'com.koumori.ledger',
                'version': '1.5.3',
                'buildNumber': '1017',
                'buildSignature': '',
                'installerStore': null,
              };
            }
            return null;
          });

      final tempDir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('ledger_updates_err_'),
      ))!;
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(packageInfoChannel, null);
        try {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final settingsStorage = SettingsStorage(
        directoryProvider: () async => tempDir,
      );
      final failingService = _FailingUpdateService(
        Exception('Network unreachable'),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: isDark ? LedgerTheme.dark() : LedgerTheme.light(),
          home: UpdatesPage(
            isDark: isDark,
            settingsStorage: settingsStorage,
            updateService: failingService,
          ),
        ),
      );

      for (int i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        if (find
            .byKey(const Key('updates_error_banner'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
      }

      expect(find.text('Update failed'), findsOneWidget);
      expect(find.byKey(const Key('updates_error_banner')), findsOneWidget);
      expect(find.textContaining('Network unreachable'), findsOneWidget);
    });
  }

  group('Archive badge and opt-in update notifications', () {
    test(
      'SettingsStorage persists autoCheckUpdates and availableUpdateVersion',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'ledger_update_prefs_',
        );
        addTearDown(() {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });

        final storage = SettingsStorage(directoryProvider: () async => tempDir);
        expect(await storage.readAutoCheckUpdates(), isFalse);
        expect(await storage.readAvailableUpdateVersion(), isNull);

        await storage.writeAutoCheckUpdates(true);
        await storage.writeAvailableUpdateVersion('1.6.0');
        expect(await storage.readAutoCheckUpdates(), isTrue);
        expect(await storage.readAvailableUpdateVersion(), '1.6.0');

        await storage.writeAvailableUpdateVersion(null);
        expect(await storage.readAvailableUpdateVersion(), isNull);
      },
    );

    test(
      'SettingsStorage serializes concurrent writes without losing fields',
      () async {
        final tempDir = await Directory.systemTemp.createTemp(
          'ledger_settings_race_',
        );
        addTearDown(() {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });

        final storage = SettingsStorage(directoryProvider: () async => tempDir);
        final now = DateTime(2026, 12, 28, 3, 30);
        await Future.wait([
          storage.writeDarkMode(true),
          storage.writeAutoCheckUpdates(true),
          storage.writeLastUpdateCheckAt(now),
          storage.writeAvailableUpdateVersion('1.6.0'),
          storage.writeAutoCheckUpdates(false),
        ]);

        expect(await storage.readDarkMode(), isTrue);
        expect(await storage.readAutoCheckUpdates(), isFalse);
        expect(await storage.readAvailableUpdateVersion(), '1.6.0');
        expect(await storage.readLastUpdateCheckAt(), now);
      },
    );

    for (final isDark in [true, false]) {
      final mode = isDark ? 'dark' : 'light';

      testWidgets('LedgerHome uses neutral archive badge ($mode)', (
        WidgetTester tester,
      ) async {
        final colors = LedgerTheme.fallbackFor(isDark: isDark);
        final archivedFriend = Friend(id: 'arch_badge_1', name: 'Settled');

        await tester.pumpWidget(
          MaterialApp(
            theme: isDark ? LedgerTheme.dark() : LedgerTheme.light(),
            home: LedgerHome(
              isDark: isDark,
              onThemeChanged: (_) {},
              initialFriends: [archivedFriend],
              initialAutoArchive: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final badge = tester.widget<Badge>(
          find.byKey(const Key('home_archive_badge')),
        );
        expect(badge.isLabelVisible, isTrue);
        expect(badge.backgroundColor, colors.surfaceSubtle);
        expect(badge.backgroundColor, isNot(LedgerColors.nothingRed));
      });

      testWidgets(
        'SettingsPage toggles auto-check and shows update badge ($mode)',
        (WidgetTester tester) async {
          const packageInfoChannel = MethodChannel(
            'dev.fluttercommunity.plus/package_info',
          );
          const updaterChannel = MethodChannel('com.koumori.ledger/updater');
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(packageInfoChannel, (call) async {
                if (call.method == 'getAll') {
                  return <String, dynamic>{
                    'appName': 'Ledger',
                    'packageName': 'com.koumori.ledger',
                    'version': '1.5.3',
                    'buildNumber': '1017',
                    'buildSignature': '',
                    'installerStore': null,
                  };
                }
                return null;
              });
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(updaterChannel, (call) async {
                if (call.method == 'getDeviceAbi') return 'arm64-v8a';
                return null;
              });

          final tempDir = (await tester.runAsync(
            () => Directory.systemTemp.createTemp('ledger_settings_badge_'),
          ))!;
          addTearDown(() {
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(packageInfoChannel, null);
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(updaterChannel, null);
            try {
              if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
            } catch (_) {}
          });

          final settingsStorage = SettingsStorage(
            directoryProvider: () async => tempDir,
          );
          final fakeService = _StubVersionUpdateService('1.6.0');

          await tester.pumpWidget(
            MaterialApp(
              theme: isDark ? LedgerTheme.dark() : LedgerTheme.light(),
              home: SettingsPage(
                storage: FriendStorage(),
                isDark: isDark,
                onThemeChanged: (_) {},
                settingsStorage: settingsStorage,
                updateService: fakeService,
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(fakeService.checkCalls, 0);
          expect(find.byKey(const Key('settings_update_badge')), findsNothing);

          await tester.tap(
            find.byKey(const Key('settings_auto_check_updates_switch')),
          );
          for (int i = 0; i < 20; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)),
            );
            await tester.pump(const Duration(milliseconds: 30));
            if (find
                .byKey(const Key('settings_update_badge'))
                .evaluate()
                .isNotEmpty) {
              break;
            }
          }

          expect(fakeService.checkCalls, 1);
          expect(
            find.byKey(const Key('settings_update_badge')),
            findsOneWidget,
          );
          expect(find.text('v1.6.0'), findsOneWidget);

          await tester.tap(
            find.byKey(const Key('settings_auto_check_updates_switch')),
          );
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('settings_update_badge')), findsNothing);
          bool persisted = true;
          for (int i = 0; i < 20; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)),
            );
            persisted =
                (await tester.runAsync(
                  () => settingsStorage.readAutoCheckUpdates(),
                )) ??
                true;
            if (!persisted) break;
          }
          expect(persisted, isFalse);
        },
      );
    }

    testWidgets(
      'LedgerHome shows settings update dot only when auto-check finds an update',
      (WidgetTester tester) async {
        const packageInfoChannel = MethodChannel(
          'dev.fluttercommunity.plus/package_info',
        );
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(packageInfoChannel, (call) async {
              if (call.method == 'getAll') {
                return <String, dynamic>{
                  'appName': 'Ledger',
                  'packageName': 'com.koumori.ledger',
                  'version': '1.5.3',
                  'buildNumber': '1017',
                  'buildSignature': '',
                  'installerStore': null,
                };
              }
              return null;
            });

        final tempDir = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('ledger_home_badge_'),
        ))!;
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(packageInfoChannel, null);
          try {
            if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
          } catch (_) {}
        });

        final settingsStorage = SettingsStorage(
          directoryProvider: () async => tempDir,
        );
        final fakeService = _StubVersionUpdateService('1.6.0');

        // Disabled by default -> no check, no dot
        await tester.pumpWidget(
          MaterialApp(
            theme: LedgerTheme.dark(),
            home: LedgerHome(
              isDark: true,
              onThemeChanged: (_) {},
              initialFriends: const [],
              settingsStorage: settingsStorage,
              updateService: fakeService,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(fakeService.checkCalls, 0);
        expect(
          tester
              .widget<Badge>(
                find.byKey(const Key('home_settings_update_badge')),
              )
              .isLabelVisible,
          isFalse,
        );

        // Enable auto-check -> shows notification dot
        await tester.runAsync(
          () => settingsStorage.writeAutoCheckUpdates(true),
        );
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: LedgerTheme.dark(),
            home: LedgerHome(
              isDark: true,
              onThemeChanged: (_) {},
              initialFriends: const [],
              settingsStorage: settingsStorage,
              updateService: fakeService,
            ),
          ),
        );
        for (int i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 30));
          final badge = tester.widget<Badge>(
            find.byKey(const Key('home_settings_update_badge')),
          );
          if (badge.isLabelVisible) break;
        }
        expect(fakeService.checkCalls, 1);
        expect(
          tester
              .widget<Badge>(
                find.byKey(const Key('home_settings_update_badge')),
              )
              .isLabelVisible,
          isTrue,
        );
      },
    );
  });
}
