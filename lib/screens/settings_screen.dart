import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../config/app_config.dart';
import '../services/drive_sync_service.dart';
import '../services/storage_service.dart';
import '../services/update_service.dart';

class SettingsPage extends StatefulWidget {
  final FriendStorage storage;
  final bool isDark;
  final Function(bool) onThemeChanged;
  final DriveSyncService? syncService;
  final String? snapshotRestoreEmail;

  const SettingsPage({
    super.key,
    required this.storage,
    required this.isDark,
    required this.onThemeChanged,
    this.syncService,
    this.snapshotRestoreEmail,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late bool _isDark;
  bool _isConnectingDrive = false;

  @override
  void initState() {
    super.initState();
    _isDark = widget.isDark;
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
    String statusText = '';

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
            onPressed: () => _handleSignOut(syncService),
            child: const Text(
              "SIGN OUT",
              style: TextStyle(color: Color(0xFFD71921)),
            ),
          ),
        ),
        SwitchListTile(
          title: const Text("Auto-Sync"),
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
        if (!syncService.autoSyncEnabled)
          ListTile(
            leading: Icon(
              Icons.sync,
              color: status == DriveSyncStatus.syncing
                  ? Colors.grey
                  : (_isDark ? Colors.white : Colors.black),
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
                      ? const Color(0xFFD71921)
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
            leading: Icon(
              Icons.history,
              color: _isDark ? Colors.white : Colors.black,
            ),
            title: const Text("Restore Cloud Snapshot"),
            onTap: _handleOpenSnapshots,
          ),
      ],
      const Divider(),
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
        backgroundColor: _isDark ? const Color(0xFF111111) : Colors.white,
        title: Text(
          "UNSYNCED CHANGES",
          style: TextStyle(
            color: _isDark ? Colors.white : Colors.black,
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
        content: Text(
          "You have changes on this device that haven't been synced to Google Drive yet. "
          "Signing out now leaves them on this phone without backing them up online.",
          style: TextStyle(
            color: _isDark ? Colors.white70 : Colors.black87,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, 'cancel'),
            child: const Text("CANCEL", style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx, 'signout'),
            child: Text(
              "SIGN OUT ANYWAY",
              style: TextStyle(color: _isDark ? Colors.white : Colors.black),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD71921),
            ),
            onPressed: () => Navigator.pop(dialogCtx, 'sync_signout'),
            child: const Text(
              "SYNC & SIGN OUT",
              style: TextStyle(color: Colors.white),
            ),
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
            backgroundColor: Color(0xFFD71921),
          ),
        );
      }
    }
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
            title: const Text("Dark Mode"),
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
            onTap: () => _checkForUpdates(context),
          ),
          ListTile(
            key: const Key('settings_view_data_tile'),
            leading: Icon(Icons.data_object, color: _isDark ? Colors.white : Colors.black),
            title: const Text("View Data"),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => ExportDataPage(storage: widget.storage, isDark: _isDark),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class ExportDataPage extends StatefulWidget {
  final FriendStorage storage;
  final bool isDark;

  const ExportDataPage({
    super.key,
    required this.storage,
    required this.isDark,
  });

  @override
  State<ExportDataPage> createState() => _ExportDataPageState();
}

class _ExportDataPageState extends State<ExportDataPage> {
  late final Future<String> _exportFuture;

  @override
  void initState() {
    super.initState();
    _exportFuture = _buildExportJson();
  }

  Future<String> _buildExportJson() async {
    final friends = await widget.storage.readFile();
    final data = friends.map((f) => f.toJson()).toList();
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    return Scaffold(
      appBar: AppBar(title: const Text("VIEW DATA")),
      body: FutureBuilder<String>(
        future: _exportFuture,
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
  UpdateStage? _stage;
  bool _fellBackToFull = false;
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
            _stage = event.stage;
            if (widget.updateInfo.hasDeltaPatch &&
                event.stage == UpdateStage.downloadingFull) {
              _fellBackToFull = true;
            }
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
        : switch (_stage) {
            UpdateStage.downloadingPatch => "DOWNLOADING PATCH",
            UpdateStage.applyingPatch => "APPLYING PATCH",
            UpdateStage.verifying => "VERIFYING UPDATE",
            UpdateStage.downloadingFull => _fellBackToFull
                ? "DOWNLOADING FULL UPDATE"
                : "DOWNLOADING UPDATE",
            UpdateStage.installing => "INSTALLING UPDATE",
            UpdateStage.permissionRequired || UpdateStage.error => "UPDATE ERROR",
            null => widget.updateInfo.hasDeltaPatch
                ? "PREPARING PATCH"
                : "DOWNLOADING UPDATE",
          };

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
            if (_fellBackToFull && _stage == UpdateStage.downloadingFull) ...[
              const SizedBox(height: 8),
              const Text(
                "Delta patch failed; downloading full APK instead.",
                style: TextStyle(color: Colors.grey, fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ],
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

