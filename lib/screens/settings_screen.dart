import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../models/friend.dart';
import '../services/drive_sync_service.dart';
import '../services/storage_service.dart';
import '../services/update_service.dart';

class SettingsPage extends StatefulWidget {
  final FriendStorage storage;
  final bool isDark;
  final Function(bool) onThemeChanged;
  final bool autoArchiveZeroBalance;
  final Function(bool)? onAutoArchiveChanged;
  final DriveSyncService? syncService;

  const SettingsPage({
    super.key,
    required this.storage,
    required this.isDark,
    required this.onThemeChanged,
    this.autoArchiveZeroBalance = true,
    this.onAutoArchiveChanged,
    this.syncService,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late bool _isDark;
  late bool _autoArchiveZeroBalance;
  final SettingsStorage _settingsStorage = SettingsStorage();
  bool _isConnectingDrive = false;

  @override
  void initState() {
    super.initState();
    _isDark = widget.isDark;
    _autoArchiveZeroBalance = widget.autoArchiveZeroBalance;
    widget.syncService?.addListener(_onSyncChanged);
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

  Future<FirstSyncChoice> _showFirstSyncConflictDialog(
    FirstSyncPromptInfo info,
  ) async {
    final result = await showDialog<FirstSyncChoice>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: _isDark ? const Color(0xFF111111) : Colors.white,
        title: Text(
          "EXISTING DATA FOUND",
          style: TextStyle(
            color: _isDark ? Colors.white : Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
        content: Text(
          "Both this device and Google Drive already have ledger data.\n\n"
          "• This device: ${info.localFriendCount} friend(s), ${info.localTxCount} transaction(s)\n"
          "• Google Drive: ${info.remoteFriendCount} friend(s), ${info.remoteTxCount} transaction(s)\n"
          "  (Last updated: ${_formatDateTime(info.remoteUpdatedAt)})\n\n"
          "Choose how to link them (a recovery snapshot is saved before overwriting):",
          style: TextStyle(
            color: _isDark ? Colors.white70 : Colors.black87,
            fontSize: 13,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, FirstSyncChoice.cancel),
            child: const Text("CANCEL", style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, FirstSyncChoice.useLocal),
            child: Text(
              "USE THIS DEVICE",
              style: TextStyle(color: _isDark ? Colors.white : Colors.black),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, FirstSyncChoice.useRemote),
            child: Text(
              "USE CLOUD",
              style: TextStyle(color: _isDark ? Colors.white : Colors.black),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD71921),
            ),
            onPressed: () => Navigator.pop(dialogCtx, FirstSyncChoice.merge),
            child: const Text(
              "MERGE BOTH",
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );
    return result ?? FirstSyncChoice.cancel;
  }

  Future<void> _handleConnectDrive() async {
    final syncService = widget.syncService;
    if (syncService == null || _isConnectingDrive) return;

    setState(() => _isConnectingDrive = true);
    try {
      final connected = await syncService.connectAccount(
        onFirstSyncConflict: _showFirstSyncConflictDialog,
      );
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
            backgroundColor: const Color(0xFFD71921),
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
        backgroundColor: _isDark ? const Color(0xFF111111) : Colors.white,
        content: Row(
          children: [
            const CircularProgressIndicator(color: Color(0xFFD71921)),
            const SizedBox(width: 20),
            Text(
              "Loading cloud snapshots...",
              style: TextStyle(color: _isDark ? Colors.white : Colors.black),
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
          backgroundColor: const Color(0xFFD71921),
        ),
      );
      return;
    }

    await showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: _isDark ? const Color(0xFF111111) : Colors.white,
        title: Text(
          "CLOUD SNAPSHOTS",
          style: TextStyle(
            color: _isDark ? Colors.white : Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
        content: snapshots.isEmpty
            ? Text(
                "No recovery snapshots saved in Google Drive yet.",
                style: TextStyle(color: _isDark ? Colors.grey : Colors.black87),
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
                        color: _isDark ? Colors.white70 : Colors.black87,
                      ),
                      title: Text(
                        snap.reason,
                        style: TextStyle(
                          color: _isDark ? Colors.white : Colors.black,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        _formatDateTime(snap.createdAt),
                        style: TextStyle(
                          color: _isDark ? Colors.grey : Colors.black54,
                          fontSize: 12,
                        ),
                      ),
                      trailing: TextButton(
                        onPressed: () async {
                          final confirmed = await showDialog<bool>(
                            context: dialogCtx,
                            builder: (confirmCtx) => AlertDialog(
                              backgroundColor: _isDark
                                  ? const Color(0xFF111111)
                                  : Colors.white,
                              title: Text(
                                "RESTORE SNAPSHOT?",
                                style: TextStyle(
                                  color: _isDark ? Colors.white : Colors.black,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              content: Text(
                                "Replace current ledger with \"${snap.reason}\" from ${_formatDateTime(snap.createdAt)}?\n\nYour current data will be saved as a recovery snapshot first.",
                                style: TextStyle(
                                  color: _isDark ? Colors.white70 : Colors.black87,
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(confirmCtx, false),
                                  child: const Text(
                                    "CANCEL",
                                    style: TextStyle(color: Colors.grey),
                                  ),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFFD71921),
                                  ),
                                  onPressed: () =>
                                      Navigator.pop(confirmCtx, true),
                                  child: const Text(
                                    "RESTORE",
                                    style: TextStyle(color: Colors.white),
                                  ),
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
                                backgroundColor: const Color(0xFFD71921),
                              ),
                            );
                          }
                        },
                        child: const Text(
                          "RESTORE",
                          style: TextStyle(color: Color(0xFFD71921)),
                        ),
                      ),
                    );
                  },
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text("CLOSE", style: TextStyle(color: Colors.grey)),
          ),
        ],
      ),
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
    Color statusColor = _isDark ? Colors.white : Colors.black;
    String statusText = 'Sync & restore automatically across devices';

    if (connected) {
      switch (status) {
        case DriveSyncStatus.syncing:
          statusIcon = Icons.cloud_sync_outlined;
          statusColor = const Color(0xFFD71921);
          statusText = 'Syncing with Google Drive...';
        case DriveSyncStatus.synced:
          statusIcon = Icons.cloud_done_outlined;
          statusColor = Colors.green;
          statusText = 'Synced • ${_formatDateTime(syncService.lastSyncedAt)}';
        case DriveSyncStatus.pendingOffline:
          statusIcon = Icons.cloud_upload_outlined;
          statusColor = Colors.orange;
          statusText = syncService.lastSyncedAt != null
              ? 'Offline / pending • Last: ${_formatDateTime(syncService.lastSyncedAt)}'
              : 'Offline / waiting to sync';
        case DriveSyncStatus.error:
          statusIcon = Icons.cloud_off;
          statusColor = const Color(0xFFD71921);
          statusText = syncService.lastErrorMessage ?? 'Sync error';
        case DriveSyncStatus.disconnected:
          break;
      }
    }

    return [
      const ListTile(
        title: Text(
          "CLOUD SYNC",
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.grey,
            fontSize: 12,
            letterSpacing: 2,
          ),
        ),
      ),
      if (!connected)
        ListTile(
          leading: Icon(
            Icons.cloud_outlined,
            color: _isDark ? Colors.white : Colors.black,
          ),
          title: const Text("Google Drive Sync"),
          subtitle: Text(
            statusText,
            style: TextStyle(color: _isDark ? Colors.grey : Colors.black54),
          ),
          trailing: ElevatedButton(
            key: const Key('settings_drive_connect_button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD71921),
            ),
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
                : const Text("CONNECT", style: TextStyle(color: Colors.white)),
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
                  ? const Color(0xFFD71921)
                  : (_isDark ? Colors.grey : Colors.black54),
            ),
          ),
          trailing: TextButton(
            key: const Key('settings_drive_signout_button'),
            onPressed: () async {
              await syncService.signOut();
            },
            child: const Text(
              "SIGN OUT",
              style: TextStyle(color: Color(0xFFD71921)),
            ),
          ),
        ),
        SwitchListTile(
          title: const Text("Auto-Sync"),
          subtitle: const Text("Sync changes automatically in the background"),
          secondary: Icon(
            Icons.autorenew,
            color: _isDark ? Colors.white : Colors.black,
          ),
          activeThumbColor: const Color(0xFFD71921),
          value: syncService.autoSyncEnabled,
          onChanged: (bool value) {
            syncService.setAutoSyncEnabled(value);
          },
        ),
        ListTile(
          leading: Icon(
            Icons.sync,
            color: status == DriveSyncStatus.syncing
                ? Colors.grey
                : (_isDark ? Colors.white : Colors.black),
          ),
          title: const Text("Sync Now"),
          subtitle: Text(
            "Pull & merge latest changes from Google Drive",
            style: TextStyle(color: _isDark ? Colors.grey : Colors.black54),
          ),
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
                    ? const Color(0xFFD71921)
                    : null,
              ),
            );
          },
        ),
        ListTile(
          key: const Key('settings_drive_snapshots_tile'),
          leading: Icon(
            Icons.history,
            color: _isDark ? Colors.white : Colors.black,
          ),
          title: const Text("Restore Cloud Snapshot"),
          subtitle: Text(
            "Roll back to a recent automatic recovery point",
            style: TextStyle(color: _isDark ? Colors.grey : Colors.black54),
          ),
          onTap: _handleOpenSnapshots,
        ),
      ],
      const Divider(),
    ];
  }

  void _showWipeDataDialog(BuildContext context) {
    final syncService = widget.syncService;
    if (syncService != null && syncService.isConnected) {
      showDialog(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          backgroundColor: _isDark ? const Color(0xFF111111) : Colors.white,
          title: Text(
            "WIPE DATA",
            style: TextStyle(
              color: _isDark ? Colors.white : Colors.black,
              fontWeight: FontWeight.bold,
            ),
          ),
          content: Text(
            "Google Drive sync is active (${syncService.connectedEmail}).\n\n"
            "• This Device Only: clears local data and signs out so your cloud backup stays safe.\n"
            "• Device + Google Drive: saves a recovery snapshot first, then wipes both local and cloud data.",
            style: TextStyle(color: _isDark ? Colors.white70 : Colors.black87),
          ),
          actions: [
            TextButton(
              child: const Text("CANCEL", style: TextStyle(color: Colors.grey)),
              onPressed: () => Navigator.pop(dialogCtx),
            ),
            TextButton(
              child: Text(
                "THIS DEVICE ONLY",
                style: TextStyle(color: _isDark ? Colors.white : Colors.black),
              ),
              onPressed: () async {
                await syncService.wipeLocalOnlyAndSignOut();
                if (!dialogCtx.mounted || !context.mounted) return;
                Navigator.pop(dialogCtx);
                Navigator.pop(context, true);
              },
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD71921),
              ),
              child: const Text(
                "DEVICE + GOOGLE DRIVE",
                style: TextStyle(color: Colors.white),
              ),
              onPressed: () async {
                await syncService.wipeEverywhere();
                if (!dialogCtx.mounted || !context.mounted) return;
                Navigator.pop(dialogCtx);
                Navigator.pop(context, true);
              },
            ),
          ],
        ),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: _isDark ? const Color(0xFF111111) : Colors.white,
        title: Text(
          "ARE YOU SURE?",
          style: TextStyle(color: _isDark ? Colors.white : Colors.black),
        ),
        content: Text(
          "This will wipe all data.",
          style: TextStyle(color: _isDark ? Colors.grey : Colors.black),
        ),
        actions: [
          TextButton(
            child: const Text("CANCEL", style: TextStyle(color: Colors.grey)),
            onPressed: () => Navigator.pop(dialogCtx),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD71921),
            ),
            child: const Text("WIPE", style: TextStyle(color: Colors.white)),
            onPressed: () async {
              if (syncService != null) {
                await syncService.wipeEverywhere();
              } else {
                await widget.storage.writeToFile([]);
              }
              if (!dialogCtx.mounted || !context.mounted) return;
              Navigator.pop(dialogCtx);
              Navigator.pop(context, true);
            },
          ),
        ],
      ),
    );
  }

  void _checkForUpdates(BuildContext context) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: _isDark ? const Color(0xFF111111) : Colors.white,
        content: Row(
          children: [
            const CircularProgressIndicator(color: Color(0xFFD71921)),
            const SizedBox(width: 20),
            Text(
              "Checking for updates...",
              style: TextStyle(color: _isDark ? Colors.white : Colors.black),
            ),
          ],
        ),
      ),
    );

    try {
      final updateInfo = await UpdateService().checkForUpdate();
      if (!context.mounted) return;
      Navigator.pop(context); // Close loading dialog

      if (!updateInfo.hasUpdate) {
        showDialog(
          context: context,
          builder: (dialogCtx) => AlertDialog(
            backgroundColor: _isDark ? const Color(0xFF111111) : Colors.white,
            title: Row(
              children: [
                const Icon(Icons.check_circle_outline, color: Colors.green),
                const SizedBox(width: 10),
                Text(
                  "UP TO DATE",
                  style: TextStyle(color: _isDark ? Colors.white : Colors.black, fontSize: 16),
                ),
              ],
            ),
            content: Text(
              "You are on the latest version (v${updateInfo.currentVersion}).",
              style: TextStyle(color: _isDark ? Colors.grey : Colors.black87),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text("OK", style: TextStyle(color: Color(0xFFD71921))),
              ),
            ],
          ),
        );
      } else {
        showDialog(
          context: context,
          builder: (dialogCtx) => AlertDialog(
            backgroundColor: _isDark ? const Color(0xFF111111) : Colors.white,
            title: Row(
              children: [
                const Icon(Icons.system_update_alt, color: Color(0xFFD71921)),
                const SizedBox(width: 10),
                Text(
                  "UPDATE AVAILABLE",
                  style: TextStyle(color: _isDark ? Colors.white : Colors.black, fontSize: 16),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Version ${updateInfo.latestVersion} is available (Current: ${updateInfo.currentVersion}).",
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: _isDark ? Colors.white : Colors.black,
                  ),
                ),
                if (updateInfo.hasDeltaPatch || updateInfo.fullApkSizeBytes != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: updateInfo.hasDeltaPatch
                          ? Colors.green.withValues(alpha: 0.14)
                          : (_isDark ? Colors.white10 : Colors.black12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          updateInfo.hasDeltaPatch ? Icons.bolt : Icons.download_outlined,
                          size: 15,
                          color: updateInfo.hasDeltaPatch ? Colors.green : Colors.grey,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            updateInfo.hasDeltaPatch
                                ? "Delta patch: ${UpdateInfo.formatBytes(updateInfo.deltaPatchSizeBytes ?? 0)}"
                                    "${updateInfo.savedBytes != null ? ' (saves ${UpdateInfo.formatBytes(updateInfo.savedBytes!)})' : ''}"
                                : "Split APK${updateInfo.selectedAbi.isNotEmpty ? ' (${updateInfo.selectedAbi})' : ''}: "
                                    "${UpdateInfo.formatBytes(updateInfo.fullApkSizeBytes!)}",
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: updateInfo.hasDeltaPatch
                                  ? Colors.green
                                  : (_isDark ? Colors.white70 : Colors.black87),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  "Release Notes:",
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey),
                ),
                const SizedBox(height: 4),
                Text(
                  updateInfo.releaseNotes,
                  style: TextStyle(color: _isDark ? Colors.white70 : Colors.black87),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text("LATER", style: TextStyle(color: Colors.grey)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD71921)),
                onPressed: () {
                  Navigator.pop(dialogCtx);
                  _startOtaUpdate(context, updateInfo);
                },
                child: const Text("UPDATE NOW", style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Failed to check for updates: $e"),
          backgroundColor: const Color(0xFFD71921),
        ),
      );
    }
  }

  void _startOtaUpdate(BuildContext context, UpdateInfo updateInfo) {
    if (updateInfo.downloadUrl.isEmpty && !updateInfo.hasDeltaPatch) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("No download URL found for this update."),
          backgroundColor: Color(0xFFD71921),
        ),
      );
      return;
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        return _OtaDownloadDialog(
          updateInfo: updateInfo,
          isDark: _isDark,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("SETTINGS")),
      body: ListView(
        children: [
          // --- THEME SECTION ---
          const ListTile(
            title: Text(
              "APPEARANCE",
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey,
                fontSize: 12,
                letterSpacing: 2,
              ),
            ),
          ),
          SwitchListTile(
            title: const Text("Nothing Dark Mode"),
            subtitle: const Text("Monochrome with Red Accents"),
            secondary: Icon(Icons.dark_mode, color: _isDark ? Colors.white : Colors.black),
            activeThumbColor: const Color(0xFFD71921),
            value: _isDark,
            onChanged: (bool value) {
              setState(() {
                _isDark = value;
              });
              widget.onThemeChanged(value);
            },
          ),

          const Divider(),

          // --- ARCHIVE SECTION ---
          const ListTile(
            title: Text(
              "ARCHIVE",
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey,
                fontSize: 12,
                letterSpacing: 2,
              ),
            ),
          ),
          SwitchListTile(
            title: const Text("Auto-Archive 0 Balance"),
            subtitle: const Text("Automatically archive friends with 0.00 MAD balance"),
            secondary: Icon(Icons.archive_outlined, color: _isDark ? Colors.white : Colors.black),
            activeThumbColor: const Color(0xFFD71921),
            value: _autoArchiveZeroBalance,
            onChanged: (bool value) {
              setState(() {
                _autoArchiveZeroBalance = value;
              });
              _settingsStorage.writeAutoArchiveZeroBalance(value);
              widget.onAutoArchiveChanged?.call(value);
              widget.syncService?.recordLocalChange(autoArchiveChanged: true);
            },
          ),

          const Divider(),

          ..._buildCloudSyncSection(),

          const ListTile(
            title: Text(
              "CREDITS",
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey,
                fontSize: 12,
                letterSpacing: 2,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline, color: Color(0xFFD71921)),
            title: const Text("Made by"),
            subtitle: Text("koumori@bat", style: TextStyle(color: _isDark ? Colors.grey : Colors.black87)),
          ),

          const Divider(),

          const ListTile(
            title: Text(
              "DATA",
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey,
                fontSize: 12,
                letterSpacing: 2,
              ),
            ),
          ),
          ListTile(
            leading: Icon(Icons.ios_share, color: _isDark ? Colors.white : Colors.black),
            title: const Text("Export Data"),
            subtitle: Text("Open copyable text", style: TextStyle(color: _isDark ? Colors.grey : Colors.black54)),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => ExportDataPage(storage: widget.storage, isDark: _isDark)),
              );
            },
          ),
          ListTile(
            leading: Icon(Icons.download_for_offline, color: _isDark ? Colors.white : Colors.black),
            title: const Text("Import Data"),
            subtitle: Text("Paste backup text to restore data", style: TextStyle(color: _isDark ? Colors.grey : Colors.black54)),
            onTap: () async {
              final bool? imported = await Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => ImportDataPage(storage: widget.storage, isDark: _isDark)),
              );
              if (imported == true && context.mounted) {
                widget.syncService?.recordLocalChange();
                Navigator.pop(context, true);
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.delete_forever, color: Color(0xFFD71921)),
            title: const Text("Wipe Data", style: TextStyle(color: Color(0xFFD71921), fontWeight: FontWeight.bold)),
            onTap: () => _showWipeDataDialog(context),
          ),

          const Divider(),

          const ListTile(
            title: Text(
              "APP",
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey,
                fontSize: 12,
                letterSpacing: 2,
              ),
            ),
          ),
          FutureBuilder<(PackageInfo, DeviceUpdateInfo)>(
            future: Future.wait([
              PackageInfo.fromPlatform(),
              UpdateService().getDeviceUpdateInfo(),
            ]).then((results) => (
                  results[0] as PackageInfo,
                  results[1] as DeviceUpdateInfo,
                )),
            builder: (context, snapshot) {
              final version = snapshot.data?.$1.version ?? '-';
              final build = snapshot.data?.$1.buildNumber ?? '-';
              final abi = snapshot.data?.$2.primaryAbi ?? '';
              final abiSuffix = abi.isNotEmpty ? ' • $abi' : '';
              return ListTile(
                leading: Icon(Icons.verified, color: _isDark ? Colors.white : Colors.black),
                title: const Text("Version"),
                subtitle: Text(
                  '$version ($build)$abiSuffix',
                  style: TextStyle(color: _isDark ? Colors.grey : Colors.black87),
                ),
              );
            },
          ),
          ListTile(
            leading: Icon(Icons.system_update_alt, color: _isDark ? Colors.white : Colors.black),
            title: const Text("Check for Updates"),
            subtitle: Text("Fetch latest release from GitHub", style: TextStyle(color: _isDark ? Colors.grey : Colors.black54)),
            onTap: () => _checkForUpdates(context),
          ),
        ],
      ),
    );
  }
}

class ExportDataPage extends StatelessWidget {
  final FriendStorage storage;
  final bool isDark;

  const ExportDataPage({
    super.key,
    required this.storage,
    required this.isDark,
  });

  Future<String> _buildExportJson() async {
    final friends = await storage.readFile();
    final data = friends.map((f) => f.toJson()).toList();
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("EXPORT DATA")),
      body: FutureBuilder<String>(
        future: _buildExportJson(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: Color(0xFFD71921)));
          }

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Failed to prepare export data.',
                  style: TextStyle(color: isDark ? Colors.white : Colors.black),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          final text = snapshot.data ?? '[]';

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        "Copy this JSON text and save it anywhere you want.",
                        style: TextStyle(color: isDark ? Colors.grey : Colors.black54),
                      ),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD71921)),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: text));
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Copied to clipboard.')),
                        );
                      },
                      icon: const Icon(Icons.copy, color: Colors.white),
                      label: const Text("COPY", style: TextStyle(color: Colors.white)),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF111111) : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      text,
                      style: TextStyle(
                        fontFamily: 'Courier',
                        fontSize: 12,
                        color: isDark ? Colors.white : Colors.black,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class ImportDataPage extends StatefulWidget {
  final FriendStorage storage;
  final bool isDark;

  const ImportDataPage({
    super.key,
    required this.storage,
    required this.isDark,
  });

  @override
  State<ImportDataPage> createState() => _ImportDataPageState();
}

class _ImportDataPageState extends State<ImportDataPage> {
  final TextEditingController _jsonController = TextEditingController();
  bool _mergeMode = false;
  List<Friend>? _parsedFriends;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _jsonController.addListener(_validateInput);
  }

  @override
  void dispose() {
    _jsonController.removeListener(_validateInput);
    _jsonController.dispose();
    super.dispose();
  }

  void _validateInput() {
    final text = _jsonController.text.trim();
    if (text.isEmpty) {
      setState(() {
        _parsedFriends = null;
        _errorMessage = null;
      });
      return;
    }

    try {
      final friends = FriendStorage.parseBackupJson(text);
      setState(() {
        _parsedFriends = friends;
        _errorMessage = null;
      });
    } catch (e) {
      setState(() {
        _parsedFriends = null;
        _errorMessage = e is FormatException ? e.message : 'Invalid backup JSON format.';
      });
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    if (data != null && data.text != null && data.text!.isNotEmpty) {
      _jsonController.text = data.text!;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pasted text from clipboard.')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Clipboard is empty.')),
      );
    }
  }

  void _performImport() {
    if (_parsedFriends == null || _parsedFriends!.isEmpty) return;

    final friendCount = _parsedFriends!.length;
    final totalTx = _parsedFriends!.fold<int>(0, (sum, f) => sum + f.transactions.length);
    final modeText = _mergeMode ? 'Merge with existing data' : 'Replace all existing data';

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: widget.isDark ? const Color(0xFF111111) : Colors.white,
        title: Text(
          "CONFIRM IMPORT",
          style: TextStyle(color: widget.isDark ? Colors.white : Colors.black, fontWeight: FontWeight.bold),
        ),
        content: Text(
          "Import $friendCount friend(s) ($totalTx transactions)?\n\nMode: $modeText",
          style: TextStyle(color: widget.isDark ? Colors.grey : Colors.black87),
        ),
        actions: [
          TextButton(
            child: const Text("CANCEL", style: TextStyle(color: Colors.grey)),
            onPressed: () => Navigator.pop(dialogCtx),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD71921)),
            child: const Text("IMPORT", style: TextStyle(color: Colors.white)),
            onPressed: () async {
              Navigator.pop(dialogCtx);
              try {
                await widget.storage.importBackupJson(_jsonController.text, merge: _mergeMode);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Successfully imported $friendCount friend(s)!')),
                );
                Navigator.pop(context, true);
              } catch (e) {
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Import failed: $e'), backgroundColor: Colors.red),
                );
              }
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final int totalTxCount = _parsedFriends?.fold<int>(0, (sum, f) => sum + f.transactions.length) ?? 0;

    return Scaffold(
      appBar: AppBar(title: const Text("IMPORT DATA")),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "Paste your JSON backup text below to restore friends and transactions from an old device.",
              style: TextStyle(color: widget.isDark ? Colors.grey : Colors.black54),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFD71921)),
                  onPressed: _pasteFromClipboard,
                  icon: const Icon(Icons.paste, color: Colors.white),
                  label: const Text("PASTE FROM CLIPBOARD", style: TextStyle(color: Colors.white)),
                ),
                const SizedBox(width: 12),
                if (_jsonController.text.isNotEmpty)
                  OutlinedButton(
                    onPressed: () {
                      _jsonController.clear();
                    },
                    child: const Text("CLEAR", style: TextStyle(color: Colors.grey)),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _jsonController,
              maxLines: 8,
              style: TextStyle(
                fontFamily: 'Courier',
                fontSize: 12,
                color: widget.isDark ? Colors.white : Colors.black,
              ),
              decoration: InputDecoration(
                hintText: '[\n  {\n    "name": "John",\n    "amountOwed": 100.0,\n    ...\n  }\n]',
                hintStyle: TextStyle(color: widget.isDark ? Colors.white30 : Colors.black26),
              ),
            ),
            const SizedBox(height: 16),

            // Preview or Error card
            if (_errorMessage != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.15),
                  border: Border.all(color: Colors.red),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: Colors.red),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              )
            else if (_parsedFriends != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.15),
                  border: Border.all(color: Colors.green),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.check_circle_outline, color: Colors.green),
                        SizedBox(width: 8),
                        Text(
                          "Valid Backup Format",
                          style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "• Friends found: ${_parsedFriends!.length}\n"
                      "• Total transactions: $totalTxCount",
                      style: TextStyle(color: widget.isDark ? Colors.white70 : Colors.black87),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 20),
            // Mode switch
            SwitchListTile(
              title: const Text("Merge with Existing Data"),
              subtitle: Text(
                _mergeMode
                    ? "Combines imported entries with current data"
                    : "Replaces all current data with imported backup",
                style: TextStyle(color: widget.isDark ? Colors.grey : Colors.black54),
              ),
              activeThumbColor: const Color(0xFFD71921),
              value: _mergeMode,
              onChanged: (val) {
                setState(() {
                  _mergeMode = val;
                });
              },
            ),

            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _parsedFriends != null && _parsedFriends!.isNotEmpty
                      ? const Color(0xFFD71921)
                      : Colors.grey,
                ),
                onPressed: _parsedFriends != null && _parsedFriends!.isNotEmpty ? _performImport : null,
                icon: const Icon(Icons.download, color: Colors.white),
                label: const Text(
                  "RESTORE / IMPORT DATA",
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OtaDownloadDialog extends StatefulWidget {
  final UpdateInfo updateInfo;
  final bool isDark;

  const _OtaDownloadDialog({
    required this.updateInfo,
    required this.isDark,
  });

  @override
  State<_OtaDownloadDialog> createState() => _OtaDownloadDialogState();
}

class _OtaDownloadDialogState extends State<_OtaDownloadDialog> {
  StreamSubscription<UpdateProgress>? _subscription;
  String _statusText = "Starting update...";
  double _progress = -1.0;
  bool _hasError = false;
  bool _canClose = false;
  String _errorMessage = "";

  @override
  void initState() {
    super.initState();
    _startDownload();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _startDownload() {
    try {
      _subscription = UpdateService()
          .startSmartUpdate(widget.updateInfo)
          .listen(
        (event) {
          if (!mounted) return;
          setState(() {
            _progress = event.progress;
            _statusText = event.message;
            if (event.stage == UpdateStage.error) {
              _hasError = true;
              _canClose = true;
              _errorMessage = event.message;
            } else if (event.stage == UpdateStage.permissionRequired) {
              _hasError = true;
              _canClose = true;
              _errorMessage = event.message;
            } else if (event.stage == UpdateStage.installing) {
              _canClose = true;
            }
          });
        },
        onError: (err) {
          if (!mounted) return;
          setState(() {
            _hasError = true;
            _canClose = true;
            _errorMessage = err.toString();
          });
        },
      );
    } catch (e) {
      setState(() {
        _hasError = true;
        _canClose = true;
        _errorMessage = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _hasError
        ? "UPDATE ERROR"
        : (widget.updateInfo.hasDeltaPatch ? "APPLYING DELTA UPDATE" : "DOWNLOADING UPDATE");

    return AlertDialog(
      backgroundColor: widget.isDark ? const Color(0xFF111111) : Colors.white,
      title: Text(
        title,
        style: TextStyle(
          color: _hasError ? const Color(0xFFD71921) : (widget.isDark ? Colors.white : Colors.black),
          fontWeight: FontWeight.bold,
          fontSize: 16,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!_hasError) ...[
            LinearProgressIndicator(
              value: _progress >= 0 ? _progress : null,
              color: const Color(0xFFD71921),
              backgroundColor: widget.isDark ? Colors.white12 : Colors.black12,
            ),
            const SizedBox(height: 16),
            Text(
              _statusText,
              style: TextStyle(color: widget.isDark ? Colors.white70 : Colors.black87),
              textAlign: TextAlign.center,
            ),
          ] else ...[
            const Icon(Icons.error_outline, color: Color(0xFFD71921), size: 40),
            const SizedBox(height: 12),
            Text(
              _errorMessage,
              style: TextStyle(color: widget.isDark ? Colors.white70 : Colors.black87),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
      actions: [
        if (_hasError && widget.updateInfo.downloadUrl.isNotEmpty)
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: widget.updateInfo.downloadUrl));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text("Direct APK download link copied to clipboard!"),
                  backgroundColor: Colors.green,
                ),
              );
            },
            child: const Text("COPY LINK", style: TextStyle(color: Colors.blue)),
          ),
        if (_canClose)
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("CLOSE", style: TextStyle(color: Color(0xFFD71921))),
          ),
      ],
    );
  }
}

