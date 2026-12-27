import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/storage_service.dart';
import '../theme/ledger_theme.dart';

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
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
    return Scaffold(
      appBar: AppBar(title: const Text("VIEW DATA")),
      body: FutureBuilder<String>(
        future: _exportFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Center(
              child: CircularProgressIndicator(color: colors.accent),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Failed to prepare export data.',
                  style: TextStyle(color: colors.textPrimary),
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
                        style: TextStyle(color: colors.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.accent,
                      ),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: text));
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Copied to clipboard.'),
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy, color: Colors.white),
                      label: const Text(
                        "COPY",
                        style: TextStyle(color: Colors.white),
                      ),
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
                    color: widget.isDark
                        ? colors.surfaceElevated
                        : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      text,
                      style: TextStyle(
                        fontFamily: colors.monoFontFamily,
                        fontSize: 12,
                        color: colors.textPrimary,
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
