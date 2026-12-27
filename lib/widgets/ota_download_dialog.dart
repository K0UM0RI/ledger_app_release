import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/update_service.dart';
import '../theme/ledger_theme.dart';

class OtaDownloadDialog extends StatefulWidget {
  final UpdateInfo updateInfo;
  final bool isDark;

  const OtaDownloadDialog({
    super.key,
    required this.updateInfo,
    required this.isDark,
  });

  @override
  State<OtaDownloadDialog> createState() => _OtaDownloadDialogState();
}

class _OtaDownloadDialogState extends State<OtaDownloadDialog> {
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
            if (event.stage == UpdateStage.error ||
                event.stage == UpdateStage.permissionRequired) {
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
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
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
      backgroundColor: colors.surfaceElevated,
      title: Text(
        title,
        style: TextStyle(
          color: _hasError ? colors.accent : colors.textPrimary,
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
              color: colors.accent,
              backgroundColor: colors.border,
            ),
            const SizedBox(height: 16),
            Text(
              _statusText,
              style: TextStyle(
                color: widget.isDark ? Colors.white70 : Colors.black87,
              ),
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
            Icon(Icons.error_outline, color: colors.accent, size: 40),
            const SizedBox(height: 12),
            Text(
              _errorMessage,
              style: TextStyle(
                color: widget.isDark ? Colors.white70 : Colors.black87,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
      actions: [
        if (_hasError && widget.updateInfo.downloadUrl.isNotEmpty)
          TextButton(
            onPressed: () {
              Clipboard.setData(
                ClipboardData(text: widget.updateInfo.downloadUrl),
              );
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: const Text(
                    "Direct APK download link copied to clipboard!",
                  ),
                  backgroundColor: colors.positive,
                ),
              );
            },
            child: const Text(
              "COPY LINK",
              style: TextStyle(color: Colors.blue),
            ),
          ),
        if (_canClose)
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text("CLOSE", style: TextStyle(color: colors.accent)),
          ),
      ],
    );
  }
}
