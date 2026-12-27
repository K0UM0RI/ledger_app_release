import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../services/storage_service.dart';
import '../services/update_service.dart';
import '../theme/ledger_theme.dart';
import '../widgets/update_info_card.dart';
import '../widgets/wavy_progress_indicator.dart';

enum _UpdatesPhase {
  idle,
  checking,
  upToDate,
  available,
  downloadingPatch,
  applyingPatch,
  verifying,
  downloadingFull,
  readyToInstall,
  installing,
  permissionRequired,
  error,
}

class UpdatesPage extends StatefulWidget {
  final bool isDark;
  final SettingsStorage? settingsStorage;
  final UpdateService? updateService;

  const UpdatesPage({
    super.key,
    required this.isDark,
    this.settingsStorage,
    this.updateService,
  });

  @override
  State<UpdatesPage> createState() => _UpdatesPageState();
}

class _UpdatesPageState extends State<UpdatesPage> with WidgetsBindingObserver {
  late final UpdateService _updateService;
  late final SettingsStorage _settingsStorage;

  StreamSubscription<UpdateProgress>? _progressSub;
  StreamSubscription<UpdateInstallEvent>? _installSub;
  UpdateCancelToken? _cancelToken;

  _UpdatesPhase _phase = _UpdatesPhase.idle;
  UpdateInfo? _updateInfo;
  String _currentVersion = '-';
  String _currentBuild = '-';
  String _primaryAbi = '';
  DateTime? _lastCheckAt;

  double? _progressValue;
  String _telemetryText = '';
  String? _errorMessage;
  String? _readyApkPath;
  bool _fellBackToFull = false;
  bool _waitingForPermissionResume = false;

  @override
  void initState() {
    super.initState();
    _updateService = widget.updateService ?? UpdateService();
    _settingsStorage = widget.settingsStorage ?? SettingsStorage();
    WidgetsBinding.instance.addObserver(this);
    _installSub = UpdateService.installEvents.listen(_handleInstallEvent);
    _bootstrap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelToken?.cancel();
    _progressSub?.cancel();
    _installSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _waitingForPermissionResume &&
        _readyApkPath != null) {
      _checkPermissionAndResumeInstall();
    }
  }

  Future<void> _checkPermissionAndResumeInstall() async {
    final allowed = await _updateService.canRequestPackageInstalls();
    if (!mounted || !allowed) return;
    _waitingForPermissionResume = false;
    await _installReadyApk();
  }

  Future<void> _bootstrap() async {
    final results = await Future.wait([
      PackageInfo.fromPlatform(),
      _updateService.getPrimaryAbi(),
      _settingsStorage.readLastUpdateCheckAt(),
    ]);
    if (!mounted) return;
    final pkg = results[0] as PackageInfo;
    setState(() {
      _currentVersion = pkg.version;
      _currentBuild = pkg.buildNumber;
      _primaryAbi = results[1] as String;
      _lastCheckAt = results[2] as DateTime?;
    });
    await _checkForUpdates();
  }

  void _handleInstallEvent(UpdateInstallEvent event) {
    if (!mounted) return;
    if (event.status == 'SUCCESS') {
      HapticFeedback.mediumImpact();
      setState(() {
        _phase = _UpdatesPhase.upToDate;
        _progressValue = 1.0;
        _telemetryText = 'Update installed successfully.';
        _errorMessage = null;
      });
      return;
    }

    if (event.status == 'ABORTED') {
      setState(() {
        _phase = _readyApkPath != null
            ? _UpdatesPhase.readyToInstall
            : _UpdatesPhase.available;
        _progressValue = 1.0;
        _telemetryText = 'Installation cancelled.';
        _errorMessage = null;
      });
      return;
    }

    setState(() {
      _phase = _UpdatesPhase.error;
      _progressValue = null;
      _errorMessage = event.message.isNotEmpty
          ? event.message
          : 'Android could not complete the installation.';
      _telemetryText = '';
    });
  }

  bool get _isBusy =>
      _phase == _UpdatesPhase.checking ||
      _phase == _UpdatesPhase.downloadingPatch ||
      _phase == _UpdatesPhase.applyingPatch ||
      _phase == _UpdatesPhase.verifying ||
      _phase == _UpdatesPhase.downloadingFull ||
      _phase == _UpdatesPhase.installing;

  Future<void> _checkForUpdates() async {
    if (_isBusy && _phase != _UpdatesPhase.idle) return;
    setState(() {
      _phase = _UpdatesPhase.checking;
      _errorMessage = null;
      _progressValue = null;
      _telemetryText = 'Contacting GitHub Releases...';
    });

    try {
      final info = await _updateService.checkForUpdate();
      final now = DateTime.now();
      await _settingsStorage.writeLastUpdateCheckAt(now);
      if (!mounted) return;
      setState(() {
        _updateInfo = info;
        _currentVersion = info.currentVersion;
        _currentBuild = info.currentBuildNumber.toString();
        if (_primaryAbi.isEmpty && info.selectedAbi.isNotEmpty) {
          _primaryAbi = info.selectedAbi;
        }
        _lastCheckAt = now;
        _fellBackToFull = false;
        _readyApkPath = null;
        if (info.hasUpdate) {
          HapticFeedback.lightImpact();
          _phase = _UpdatesPhase.available;
          _telemetryText = '';
        } else {
          _phase = _UpdatesPhase.upToDate;
          _telemetryText = '';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatesPhase.error;
        _progressValue = null;
        _errorMessage = 'Could not check for updates: $e';
        _telemetryText = '';
      });
    }
  }

  void _startDownloadAndInstall() {
    final info = _updateInfo;
    if (info == null) return;
    if (info.downloadUrl.isEmpty && !info.hasDeltaPatch) {
      setState(() {
        _phase = _UpdatesPhase.error;
        _errorMessage = 'No download URL available for this release.';
      });
      return;
    }

    HapticFeedback.lightImpact();
    _progressSub?.cancel();
    final cancelToken = UpdateCancelToken();
    _cancelToken = cancelToken;

    setState(() {
      _errorMessage = null;
      _fellBackToFull = false;
      _readyApkPath = null;
      _waitingForPermissionResume = false;
      _progressValue = 0.0;
      _phase = info.hasDeltaPatch
          ? _UpdatesPhase.downloadingPatch
          : _UpdatesPhase.downloadingFull;
      _telemetryText = 'Starting download...';
    });

    _progressSub = _updateService
        .startSmartUpdate(info, cancelToken: cancelToken, autoInstall: true)
        .listen(
      (event) {
        if (!mounted) return;
        setState(() {
          if (event.readyApkPath != null && event.readyApkPath!.isNotEmpty) {
            _readyApkPath = event.readyApkPath;
          }

          switch (event.stage) {
            case UpdateStage.downloadingPatch:
              _phase = _UpdatesPhase.downloadingPatch;
              _progressValue = event.progress >= 0 ? event.progress : null;
              _telemetryText = _formatTransferTelemetry(event);
            case UpdateStage.applyingPatch:
              _phase = _UpdatesPhase.applyingPatch;
              _progressValue = null;
              _telemetryText = 'Applying binary delta to installed APK...';
            case UpdateStage.verifying:
              _phase = _UpdatesPhase.verifying;
              _progressValue = null;
              _telemetryText = 'Verifying SHA-256 checksum...';
            case UpdateStage.downloadingFull:
              if (info.hasDeltaPatch) {
                _fellBackToFull = true;
              }
              _phase = _UpdatesPhase.downloadingFull;
              _progressValue = event.progress >= 0 ? event.progress : null;
              _telemetryText = _formatTransferTelemetry(event);
            case UpdateStage.readyToInstall:
              HapticFeedback.mediumImpact();
              _phase = _UpdatesPhase.readyToInstall;
              _progressValue = 1.0;
              _telemetryText = 'Verified and ready to install.';
            case UpdateStage.installing:
              _phase = _UpdatesPhase.installing;
              _progressValue = null;
              _telemetryText = 'Opening Android installer prompt...';
            case UpdateStage.permissionRequired:
              _waitingForPermissionResume = true;
              _phase = _UpdatesPhase.permissionRequired;
              _progressValue = 1.0;
              _errorMessage = event.message;
              _telemetryText = '';
            case UpdateStage.cancelled:
              _phase = _UpdatesPhase.available;
              _progressValue = null;
              _errorMessage = null;
              _telemetryText = 'Download cancelled.';
            case UpdateStage.error:
              _phase = _UpdatesPhase.error;
              _progressValue = null;
              _errorMessage = event.message;
              _telemetryText = '';
          }
        });
      },
      onError: (Object err) {
        if (!mounted) return;
        setState(() {
          _phase = _UpdatesPhase.error;
          _progressValue = null;
          _errorMessage = err.toString();
          _telemetryText = '';
        });
      },
    );
  }

  Future<void> _installReadyApk() async {
    final path = _readyApkPath;
    if (path == null || path.isEmpty) {
      _startDownloadAndInstall();
      return;
    }

    HapticFeedback.lightImpact();
    setState(() {
      _phase = _UpdatesPhase.installing;
      _progressValue = null;
      _errorMessage = null;
      _telemetryText = 'Opening Android installer prompt...';
    });

    try {
      final result = await _updateService.installLocalApk(path);
      if (!mounted) return;
      if (result == 'PERMISSION_REQUIRED') {
        _waitingForPermissionResume = true;
        setState(() {
          _phase = _UpdatesPhase.permissionRequired;
          _progressValue = 1.0;
          _errorMessage =
              'Enable "Allow from this source" in Android Settings, then return here to install.';
          _telemetryText = '';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatesPhase.error;
        _progressValue = null;
        _errorMessage = 'Could not start installer: $e';
        _telemetryText = '';
      });
    }
  }

  void _cancelDownload() {
    HapticFeedback.lightImpact();
    _cancelToken?.cancel();
  }

  Future<void> _copyDownloadLink() async {
    final url = _updateInfo?.downloadUrl ?? '';
    if (url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Direct APK download link copied.'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  String _formatTransferTelemetry(UpdateProgress event) {
    final parts = <String>[];
    if (event.progress >= 0) {
      final pct = (event.progress * 100).clamp(0, 100).toInt();
      parts.add('$pct%');
    }
    if (event.totalBytes > 0) {
      parts.add(
        '${UpdateInfo.formatBytes(event.receivedBytes)} / ${UpdateInfo.formatBytes(event.totalBytes)}',
      );
    } else if (event.receivedBytes > 0) {
      parts.add(UpdateInfo.formatBytes(event.receivedBytes));
    }
    if (event.bytesPerSecond > 1024) {
      parts.add('${UpdateInfo.formatBytes(event.bytesPerSecond.round())}/s');
    }
    return parts.join(' • ');
  }

  String _formatLastCheck(DateTime? dt) {
    if (dt == null) return 'Never';
    final local = dt.toLocal();
    final now = DateTime.now();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final sameDay =
        local.year == now.year && local.month == now.month && local.day == now.day;
    if (sameDay) return '$hh:$mm';
    final mo = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$mo-$d $hh:$mm';
  }

  String _formatPublishedDate(String raw) {
    if (raw.isEmpty) return '';
    return raw.contains('T') ? raw.split('T').first : raw;
  }

  (String headline, IconData icon, Color iconColor) _heroContent(
    LedgerColors colors,
  ) {
    return switch (_phase) {
      _UpdatesPhase.idle || _UpdatesPhase.checking => (
        'Checking for updates',
        Icons.radar,
        colors.textSecondary,
      ),
      _UpdatesPhase.upToDate => (
        'You\'re up to date',
        Icons.verified_rounded,
        colors.positive,
      ),
      _UpdatesPhase.available => (
        'Update available',
        Icons.new_releases_rounded,
        colors.accent,
      ),
      _UpdatesPhase.downloadingPatch => (
        'Downloading delta',
        Icons.downloading_rounded,
        colors.accent,
      ),
      _UpdatesPhase.applyingPatch => (
        'Applying patch',
        Icons.auto_fix_high_rounded,
        colors.accent,
      ),
      _UpdatesPhase.verifying => (
        'Verifying update',
        Icons.shield_outlined,
        colors.accent,
      ),
      _UpdatesPhase.downloadingFull => (
        'Downloading update',
        Icons.downloading_rounded,
        colors.accent,
      ),
      _UpdatesPhase.readyToInstall => (
        'Ready to install',
        Icons.check_circle_outline_rounded,
        colors.positive,
      ),
      _UpdatesPhase.installing => (
        'Installing update',
        Icons.install_mobile_rounded,
        colors.accent,
      ),
      _UpdatesPhase.permissionRequired => (
        'Permission required',
        Icons.admin_panel_settings_outlined,
        colors.warning,
      ),
      _UpdatesPhase.error => (
        'Update failed',
        Icons.error_outline_rounded,
        colors.accent,
      ),
    };
  }

  UpdateInfoCard _buildInfoCard(LedgerColors colors) {
    final info = _updateInfo;
    final showRemote = info != null &&
        info.hasUpdate &&
        _phase != _UpdatesPhase.upToDate;

    if (!showRemote) {
      return UpdateInfoCard(
        isDark: widget.isDark,
        versionLabel: 'Current version',
        versionValue: _currentVersion == '-' ? '—' : 'v$_currentVersion',
        badgeText: _primaryAbi.isNotEmpty
            ? _primaryAbi
            : (_phase == _UpdatesPhase.upToDate ? 'Latest' : null),
        badgeColor:
            _phase == _UpdatesPhase.upToDate ? colors.positive : colors.accent,
        details: [
          UpdateDetailTileData(label: 'Build', value: _currentBuild),
          UpdateDetailTileData(
            label: 'Last check',
            value: _formatLastCheck(_lastCheckAt),
          ),
        ],
      );
    }

    String? badgeText;
    Color? badgeColor;
    if (info.hasDeltaPatch &&
        info.fullApkSizeBytes != null &&
        info.deltaPatchSizeBytes != null &&
        info.fullApkSizeBytes! > 0) {
      final savedPct = ((1.0 -
                  (info.deltaPatchSizeBytes! / info.fullApkSizeBytes!)) *
              100)
          .round();
      if (savedPct > 0) {
        badgeText = 'Delta −$savedPct%';
        badgeColor = colors.positive;
      }
    } else if (info.selectedAbi.isNotEmpty) {
      badgeText = info.selectedAbi;
      badgeColor = colors.accent;
    }

    final sizeValue = info.hasDeltaPatch && info.deltaPatchSizeBytes != null
        ? UpdateInfo.formatBytes(info.deltaPatchSizeBytes!)
        : (info.fullApkSizeBytes != null
            ? UpdateInfo.formatBytes(info.fullApkSizeBytes!)
            : 'APK');
    final sizeSublabel =
        info.hasDeltaPatch && info.fullApkSizeBytes != null
            ? 'Full: ${UpdateInfo.formatBytes(info.fullApkSizeBytes!)}'
            : null;

    final published = _formatPublishedDate(info.publishedAt);
    final rightTile = published.isNotEmpty
        ? UpdateDetailTileData(label: 'Released', value: published)
        : UpdateDetailTileData(
            label: 'Arch',
            value: info.selectedAbi.isNotEmpty
                ? info.selectedAbi
                : (_primaryAbi.isNotEmpty ? _primaryAbi : 'Universal'),
          );

    return UpdateInfoCard(
      isDark: widget.isDark,
      versionLabel: 'New version',
      versionValue: 'v${info.currentVersion} → v${info.latestVersion}',
      badgeText: badgeText,
      badgeColor: badgeColor,
      details: [
        UpdateDetailTileData(
          label: info.hasDeltaPatch ? 'Patch size' : 'Download size',
          value: sizeValue,
          sublabel: sizeSublabel,
        ),
        rightTile,
      ],
    );
  }

  Widget _buildBottomActionBar(LedgerColors colors) {
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    const minBtnSize = Size.fromHeight(54);

    final primaryButtonStyle = ElevatedButton.styleFrom(
      backgroundColor: colors.accent,
      foregroundColor: Colors.white,
      disabledBackgroundColor:
          widget.isDark ? const Color(0xFF242424) : Colors.grey.shade300,
      disabledForegroundColor: colors.textSecondary,
      elevation: 0,
      minimumSize: minBtnSize,
      shape: buttonShape,
      textStyle: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.bold,
        letterSpacing: 1.4,
      ),
    );

    final secondaryButtonStyle = OutlinedButton.styleFrom(
      foregroundColor: colors.textPrimary,
      side: BorderSide(color: colors.border),
      minimumSize: minBtnSize,
      shape: buttonShape,
      textStyle: const TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.bold,
        letterSpacing: 1.4,
      ),
    );

    Widget content;
    switch (_phase) {
      case _UpdatesPhase.idle:
      case _UpdatesPhase.upToDate:
        content = ElevatedButton(
          key: const Key('updates_primary_button'),
          style: primaryButtonStyle,
          onPressed: _checkForUpdates,
          child: const Text('CHECK FOR UPDATES'),
        );
      case _UpdatesPhase.checking:
        content = ElevatedButton(
          key: const Key('updates_primary_button'),
          style: primaryButtonStyle,
          onPressed: null,
          child: const Text('CHECKING...'),
        );
      case _UpdatesPhase.available:
        final info = _updateInfo;
        String label = 'DOWNLOAD & INSTALL';
        if (info != null) {
          final bytes = info.hasDeltaPatch
              ? info.deltaPatchSizeBytes
              : info.fullApkSizeBytes;
          if (bytes != null && bytes > 0) {
            label = 'DOWNLOAD (${UpdateInfo.formatBytes(bytes)})';
          }
        }
        content = ElevatedButton(
          key: const Key('updates_primary_button'),
          style: primaryButtonStyle,
          onPressed: _startDownloadAndInstall,
          child: Text(label),
        );
      case _UpdatesPhase.downloadingPatch:
      case _UpdatesPhase.downloadingFull:
        content = OutlinedButton(
          key: const Key('updates_cancel_button'),
          style: secondaryButtonStyle,
          onPressed: _cancelDownload,
          child: const Text('CANCEL DOWNLOAD'),
        );
      case _UpdatesPhase.applyingPatch:
      case _UpdatesPhase.verifying:
        content = ElevatedButton(
          key: const Key('updates_primary_button'),
          style: primaryButtonStyle,
          onPressed: null,
          child: const Text('PREPARING UPDATE...'),
        );
      case _UpdatesPhase.readyToInstall:
      case _UpdatesPhase.permissionRequired:
        content = ElevatedButton(
          key: const Key('updates_primary_button'),
          style: ElevatedButton.styleFrom(
            backgroundColor: colors.positive,
            foregroundColor: Colors.white,
            elevation: 0,
            minimumSize: minBtnSize,
            shape: buttonShape,
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.4,
            ),
          ),
          onPressed: _installReadyApk,
          child: Text(
            _phase == _UpdatesPhase.permissionRequired
                ? 'GRANT & INSTALL'
                : 'INSTALL UPDATE',
          ),
        );
      case _UpdatesPhase.installing:
        content = ElevatedButton(
          key: const Key('updates_primary_button'),
          style: primaryButtonStyle,
          onPressed: null,
          child: const Text('INSTALLING...'),
        );
      case _UpdatesPhase.error:
        final hasLink = (_updateInfo?.downloadUrl ?? '').isNotEmpty;
        final retryAction = _readyApkPath != null
            ? _installReadyApk
            : (_updateInfo?.hasUpdate == true
                ? _startDownloadAndInstall
                : _checkForUpdates);
        content = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasLink) ...[
              OutlinedButton(
                style: secondaryButtonStyle,
                onPressed: _copyDownloadLink,
                child: const Text('COPY APK LINK'),
              ),
              const SizedBox(height: 10),
            ],
            ElevatedButton(
              key: const Key('updates_primary_button'),
              style: primaryButtonStyle,
              onPressed: retryAction,
              child: const Text('RETRY'),
            ),
          ],
        );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border, width: 1)),
      ),
      child: SafeArea(top: false, child: content),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
    final (headline, heroIcon, heroColor) = _heroContent(colors);
    final showProgress = _isBusy;
    final info = _updateInfo;
    final showChangelog = info != null &&
        info.hasUpdate &&
        info.releaseNotes.trim().isNotEmpty &&
        _phase != _UpdatesPhase.upToDate;

    return Scaffold(
      appBar: AppBar(title: const Text('UPDATES')),
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              color: colors.accent,
              backgroundColor: colors.surfaceElevated,
              onRefresh: _isBusy ? () async {} : _checkForUpdates,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Animated Hero Header
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder: (child, animation) {
                        return FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.08),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        );
                      },
                      child: Row(
                        key: ValueKey(_phase),
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: heroColor.withValues(
                                alpha: widget.isDark ? 0.16 : 0.12,
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(heroIcon, color: heroColor, size: 26),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              headline,
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.bold,
                                letterSpacing: -0.4,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    if (showProgress) ...[
                      const SizedBox(height: 20),
                      WavyProgressIndicator(
                        value: _progressValue,
                        color: colors.accent,
                        trackColor: widget.isDark
                            ? Colors.white.withValues(alpha: 0.14)
                            : Colors.black.withValues(alpha: 0.10),
                      ),
                      if (_telemetryText.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          _telemetryText,
                          style: TextStyle(
                            fontSize: 12,
                            fontFamily: colors.monoFontFamily,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                      if (_fellBackToFull &&
                          _phase == _UpdatesPhase.downloadingFull) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Delta patch unavailable — downloading full APK instead.',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.warning,
                          ),
                        ),
                      ],
                    ] else if (_telemetryText.isNotEmpty &&
                        _errorMessage == null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _telemetryText,
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],

                    if (_errorMessage != null && _errorMessage!.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: (_phase == _UpdatesPhase.permissionRequired
                                  ? colors.warning
                                  : colors.accent)
                              .withValues(alpha: widget.isDark ? 0.14 : 0.10),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: (_phase == _UpdatesPhase.permissionRequired
                                    ? colors.warning
                                    : colors.accent)
                                .withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          _errorMessage!,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: widget.isDark
                                ? Colors.white.withValues(alpha: 0.90)
                                : Colors.black87,
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 22),
                    _buildInfoCard(colors),

                    if (showChangelog) ...[
                      const SizedBox(height: 24),
                      Text(
                        "WHAT'S NEW",
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 2,
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: widget.isDark
                              ? const Color(0xFF141414)
                              : Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: colors.border),
                        ),
                        child: Text(
                          info.releaseNotes.trim(),
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.55,
                            color: widget.isDark
                                ? Colors.white.withValues(alpha: 0.88)
                                : Colors.black87,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          _buildBottomActionBar(colors),
        ],
      ),
    );
  }
}
