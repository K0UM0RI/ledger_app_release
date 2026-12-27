import 'dart:async';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../config/app_config.dart';
import '../services/drive_sync_service.dart';
import '../services/storage_service.dart';
import '../services/update_service.dart';
import '../theme/ledger_theme.dart';
import '../widgets/ledger_ui.dart';
import 'export_data_screen.dart';
import 'updates_screen.dart';

export 'export_data_screen.dart';
export 'updates_screen.dart';

class SettingsPage extends StatefulWidget {
  final FriendStorage storage;
  final bool isDark;
  final Function(bool) onThemeChanged;
  final DriveSyncService? syncService;
  final String? snapshotRestoreEmail;
  final SettingsStorage? settingsStorage;
  final UpdateService? updateService;

  const SettingsPage({
    super.key,
    required this.storage,
    required this.isDark,
    required this.onThemeChanged,
    this.syncService,
    this.snapshotRestoreEmail,
    this.settingsStorage,
    this.updateService,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  LedgerColors get _colors => LedgerTheme.fallbackFor(isDark: _isDark);

  late bool _isDark;
  bool _isConnectingDrive = false;
  bool _autoCheckUpdates = false;
  bool _updatePrefsTouched = false;
  String? _availableUpdateVersion;
  late final SettingsStorage _settingsStorage =
      widget.settingsStorage ?? SettingsStorage();
  late final UpdateService _updateService =
      widget.updateService ?? UpdateService();
  late final Future<(PackageInfo, String)> _appInfoFuture;

  @override
  void initState() {
    super.initState();
    _isDark = widget.isDark;
    _appInfoFuture = Future.wait([
      PackageInfo.fromPlatform(),
      _updateService.getPrimaryAbi(),
    ]).then((results) => (results[0] as PackageInfo, results[1] as String));
    widget.syncService?.addListener(_onSyncChanged);
    unawaited(_loadUpdatePreferences());
  }

  Future<void> _loadUpdatePreferences() async {
    final enabled = await _settingsStorage.readAutoCheckUpdates();
    final available = enabled
        ? await _settingsStorage.readAvailableUpdateVersion()
        : null;
    if (!mounted || _updatePrefsTouched) return;
    setState(() {
      _autoCheckUpdates = enabled;
      _availableUpdateVersion = available;
    });
  }

  Future<void> _handleToggleAutoCheckUpdates(bool value) async {
    _updatePrefsTouched = true;
    setState(() {
      _autoCheckUpdates = value;
      if (!value) {
        _availableUpdateVersion = null;
      }
    });
    await _settingsStorage.writeAutoCheckUpdates(value);
    if (!value) {
      await _settingsStorage.writeAvailableUpdateVersion(null);
      return;
    }

    final latest = await _updateService.checkForAvailableVersion();
    if (mounted && _autoCheckUpdates) {
      setState(() {
        _availableUpdateVersion = latest;
      });
    }
    await _settingsStorage.writeLastUpdateCheckAt(DateTime.now());
    await _settingsStorage.writeAvailableUpdateVersion(latest);
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.syncService != widget.syncService) {
      oldWidget.syncService?.removeListener(_onSyncChanged);
      widget.syncService?.addListener(_onSyncChanged);
    }
  }

  @override
  void dispose() {
    widget.syncService?.removeListener(_onSyncChanged);
    super.dispose();
  }

  void _onSyncChanged() {
    if (!mounted) return;
    setState(() {});
  }

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return 'Never';
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final h = local.hour.toString().padLeft(2, '0');
    final min = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $h:$min';
  }

  Future<void> _handleConnectDrive() async {
    final syncService = widget.syncService;
    if (syncService == null || _isConnectingDrive) return;

    setState(() => _isConnectingDrive = true);
    try {
      final connected = await syncService.connectAccount();
      if (!mounted) return;
      if (connected) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              syncService.status == DriveSyncStatus.pendingOffline
                  ? 'Connected. Will finish syncing when back online.'
                  : 'Connected to Google Drive!',
            ),
          ),
        );
      } else if (syncService.lastErrorMessage != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(syncService.lastErrorMessage!),
            backgroundColor: LedgerColors.nothingRed,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isConnectingDrive = false);
      }
    }
  }

  Future<void> _handleOpenSnapshots() async {
    final syncService = widget.syncService;
    if (syncService == null || !syncService.isConnected) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: _colors.surfaceElevated,
        content: Row(
          children: [
            const CircularProgressIndicator(color: LedgerColors.nothingRed),
            const SizedBox(width: 20),
            Text(
              "Loading cloud snapshots...",
              style: TextStyle(color: _colors.textPrimary),
            ),
          ],
        ),
      ),
    );

    List<DriveSnapshotInfo> snapshots = const [];
    String? errorMsg;
    try {
      snapshots = await syncService.listSnapshots();
    } catch (e) {
      errorMsg = e.toString();
    }

    if (!mounted) return;
    Navigator.pop(context); // Close loading dialog

    if (errorMsg != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not load snapshots: $errorMsg'),
          backgroundColor: LedgerColors.nothingRed,
        ),
      );
      return;
    }

    await showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: _colors.surfaceElevated,
        title: Text(
          "CLOUD SNAPSHOTS",
          style: TextStyle(
            color: _colors.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
        content: snapshots.isEmpty
            ? Text(
                "No recovery snapshots saved in Google Drive yet.",
                style: TextStyle(color: _colors.textSecondary),
              )
            : SizedBox(
                width: double.maxFinite,
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: snapshots.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (ctx, index) {
                    final snap = snapshots[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.restore,
                        color: _colors.textSecondary,
                      ),
                      title: Text(
                        snap.reason,
                        style: TextStyle(
                          color: _colors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        _formatDateTime(snap.createdAt),
                        style: TextStyle(
                          color: _colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      trailing: TextButton(
                        onPressed: () async {
                          final confirmed = await showDialog<bool>(
                            context: dialogCtx,
                            builder: (confirmCtx) => AlertDialog(
                              backgroundColor: _colors.surfaceElevated,
                              title: Text(
                                "RESTORE SNAPSHOT?",
                                style: TextStyle(
                                  color: _colors.textPrimary,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              content: Text(
                                "Replace current ledger with \"${snap.reason}\" from ${_formatDateTime(snap.createdAt)}?\n\nYour current data will be saved as a recovery snapshot first.",
                                style: TextStyle(color: _colors.textSecondary),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(confirmCtx, false),
                                  child: const Text("CANCEL"),
                                ),
                                ElevatedButton(
                                  onPressed: () =>
                                      Navigator.pop(confirmCtx, true),
                                  child: const Text("RESTORE"),
                                ),
                              ],
                            ),
                          );
                          if (confirmed != true) return;
                          try {
                            await syncService.restoreSnapshot(snap.fileId);
                            if (!mounted || !dialogCtx.mounted) return;
                            Navigator.pop(dialogCtx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Cloud snapshot restored!'),
                              ),
                            );
                            Navigator.pop(context, true);
                          } catch (e) {
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Restore failed: $e'),
                                backgroundColor: LedgerColors.nothingRed,
                              ),
                            );
                          }
                        },
                        child: Text(
                          "RESTORE",
                          style: TextStyle(color: _colors.negative),
                        ),
                      ),
                    );
                  },
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text("CLOSE"),
          ),
        ],
      ),
    );
  }

  Widget _buildSection(
    String title,
    List<Widget> children, {
    bool showDivider = true,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
          child: SectionLabel(title, isDark: _isDark),
        ),
        ...children,
        if (showDivider) const Divider(),
      ],
    );
  }

  List<Widget> _buildCloudSyncSection() {
    final syncService = widget.syncService;
    if (syncService == null) {
      return const [];
    }

    final status = syncService.status;
    final bool connected = syncService.isConnected;

    IconData statusIcon = Icons.cloud_outlined;
    Color statusColor = _colors.textPrimary;
    String statusText = '';

    if (connected) {
      switch (status) {
        case DriveSyncStatus.syncing:
          statusIcon = Icons.cloud_sync_outlined;
          statusColor = _colors.negative;
          statusText = 'Syncing with Google Drive...';
        case DriveSyncStatus.synced:
          statusIcon = Icons.cloud_done_outlined;
          statusColor = _colors.positive;
          statusText = 'Synced • ${_formatDateTime(syncService.lastSyncedAt)}';
        case DriveSyncStatus.pendingOffline:
          statusIcon = Icons.cloud_upload_outlined;
          statusColor = _colors.warning;
          statusText = syncService.lastSyncedAt != null
              ? 'Offline / pending • Last: ${_formatDateTime(syncService.lastSyncedAt)}'
              : 'Offline / waiting to sync';
        case DriveSyncStatus.error:
          statusIcon = Icons.cloud_off;
          statusColor = _colors.negative;
          statusText = syncService.lastErrorMessage ?? 'Sync error';
        case DriveSyncStatus.disconnected:
          break;
      }
    }

    return [
      _buildSection('CLOUD SYNC', [
        if (!connected)
          ListTile(
            leading: Icon(Icons.cloud_outlined, color: _colors.textPrimary),
            title: const Text("Google Drive Sync"),
            trailing: ElevatedButton(
              key: const Key('settings_drive_connect_button'),
              onPressed: _isConnectingDrive ? null : _handleConnectDrive,
              child: _isConnectingDrive
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text("CONNECT"),
            ),
          )
        else ...[
          ListTile(
            leading: Icon(statusIcon, color: statusColor),
            title: Text(
              syncService.connectedEmail ?? 'Connected',
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              statusText,
              style: TextStyle(
                color: status == DriveSyncStatus.error
                    ? _colors.negative
                    : _colors.textSecondary,
              ),
            ),
            trailing: TextButton(
              key: const Key('settings_drive_signout_button'),
              onPressed: () => _handleSignOut(syncService),
              child: Text(
                "SIGN OUT",
                style: TextStyle(color: _colors.negative),
              ),
            ),
          ),
          SwitchListTile(
            title: const Text("Auto-Sync"),
            secondary: Icon(Icons.autorenew, color: _colors.textPrimary),
            value: syncService.autoSyncEnabled,
            onChanged: (bool value) {
              syncService.setAutoSyncEnabled(value);
            },
          ),
          if (!syncService.autoSyncEnabled)
            ListTile(
              leading: Icon(
                Icons.sync,
                color: status == DriveSyncStatus.syncing
                    ? _colors.textSecondary
                    : (_colors.textPrimary),
              ),
              title: const Text("Sync Now"),
              enabled: status != DriveSyncStatus.syncing,
              onTap: () async {
                await syncService.syncNow();
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      syncService.status == DriveSyncStatus.synced
                          ? 'Synced with Google Drive!'
                          : (syncService.lastErrorMessage ?? 'Sync incomplete'),
                    ),
                    backgroundColor: syncService.status == DriveSyncStatus.error
                        ? LedgerColors.nothingRed
                        : null,
                  ),
                );
              },
            ),
          if (AppConfig.canRestoreCloudSnapshots(
            syncService.connectedEmail,
            overrideAllowedEmail: widget.snapshotRestoreEmail,
          ))
            ListTile(
              key: const Key('settings_drive_snapshots_tile'),
              leading: Icon(Icons.history, color: _colors.textPrimary),
              title: const Text("Restore Cloud Snapshot"),
              onTap: _handleOpenSnapshots,
            ),
        ],
      ]),
    ];
  }

  Future<void> _handleSignOut(DriveSyncService syncService) async {
    if (!syncService.hasPendingLocalChanges) {
      await syncService.signOut();
      return;
    }

    final action = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: _colors.surfaceElevated,
        title: Text(
          "UNSYNCED CHANGES",
          style: TextStyle(
            color: _colors.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
        content: Text(
          "You have changes on this device that haven't been synced to Google Drive yet. "
          "Signing out now leaves them on this phone without backing them up online.",
          style: TextStyle(color: _colors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, 'cancel'),
            child: const Text("CANCEL"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, 'signout'),
            child: Text(
              "SIGN OUT ANYWAY",
              style: TextStyle(color: _colors.textPrimary),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogCtx, 'sync_signout'),
            child: const Text("SYNC & SIGN OUT"),
          ),
        ],
      ),
    );

    if (action == 'signout') {
      await syncService.signOut();
    } else if (action == 'sync_signout') {
      await syncService.syncNow();
      if (!mounted) return;
      if (!syncService.hasPendingLocalChanges) {
        await syncService.signOut();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not sync changes — still signed in.'),
            backgroundColor: LedgerColors.nothingRed,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("SETTINGS")),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          _buildSection('APPEARANCE', [
            SwitchListTile(
              title: const Text("Dark Mode"),
              secondary: Icon(Icons.dark_mode, color: _colors.textPrimary),
              value: _isDark,
              onChanged: (bool value) {
                setState(() {
                  _isDark = value;
                });
                widget.onThemeChanged(value);
              },
            ),
          ]),

          ..._buildCloudSyncSection(),

          _buildSection('CREDITS', [
            ListTile(
              leading: const Icon(
                Icons.info_outline,
                color: LedgerColors.nothingRed,
              ),
              title: const Text("Made by"),
              subtitle: Text(
                "koumori@bat",
                style: TextStyle(color: _colors.textSecondary),
              ),
            ),
          ]),

          _buildSection('APP', [
            FutureBuilder<(PackageInfo, String)>(
              future: _appInfoFuture,
              builder: (context, snapshot) {
                final version = snapshot.data?.$1.version ?? '-';
                final build = snapshot.data?.$1.buildNumber ?? '-';
                final abi = snapshot.data?.$2 ?? '';
                final abiSuffix = abi.isNotEmpty ? ' • $abi' : '';
                return ListTile(
                  leading: Icon(Icons.verified, color: _colors.textPrimary),
                  title: const Text("Version"),
                  subtitle: Text(
                    '$version ($build)$abiSuffix',
                    style: TextStyle(color: _colors.textSecondary),
                  ),
                );
              },
            ),
            ListTile(
              key: const Key('settings_updates_tile'),
              leading: Icon(
                Icons.system_update_alt,
                color: _colors.textPrimary,
              ),
              title: const Text("Updates"),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_autoCheckUpdates && _availableUpdateVersion != null) ...[
                    Container(
                      key: const Key('settings_update_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: LedgerColors.nothingRed.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: LedgerColors.nothingRed.withValues(
                            alpha: 0.45,
                          ),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: LedgerColors.nothingRed,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'v$_availableUpdateVersion',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: _colors.negative,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Icon(Icons.chevron_right, color: _colors.textSecondary),
                ],
              ),
              onTap: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => UpdatesPage(
                      isDark: _isDark,
                      settingsStorage: _settingsStorage,
                      updateService: _updateService,
                    ),
                  ),
                );
                if (mounted) {
                  _updatePrefsTouched = false;
                  unawaited(_loadUpdatePreferences());
                }
              },
            ),
            SwitchListTile(
              key: const Key('settings_auto_check_updates_switch'),
              title: const Text("Auto-Check Updates"),
              secondary: Icon(
                Icons.notifications_outlined,
                color: _colors.textPrimary,
              ),
              value: _autoCheckUpdates,
              onChanged: _handleToggleAutoCheckUpdates,
            ),
            ListTile(
              key: const Key('settings_view_data_tile'),
              leading: Icon(Icons.data_object, color: _colors.textPrimary),
              title: const Text("View Data"),
              trailing: Icon(Icons.chevron_right, color: _colors.textSecondary),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => ExportDataPage(
                      storage: widget.storage,
                      isDark: _isDark,
                    ),
                  ),
                );
              },
            ),
          ], showDivider: false),
        ],
      ),
    );
  }
}
