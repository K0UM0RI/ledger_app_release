import 'package:flutter/material.dart';
import '../theme/ledger_theme.dart';
import 'ledger_ui.dart';

class AddFriendDialog extends StatefulWidget {
  final bool isDark;
  final List<String> existingNames;
  final Function(String name, String amount, String reason, bool isGiving)
  onAdd;

  const AddFriendDialog({
    super.key,
    required this.isDark,
    this.existingNames = const [],
    required this.onAdd,
  });

  @override
  State<AddFriendDialog> createState() => _AddFriendDialogState();
}

class _AddFriendDialogState extends State<AddFriendDialog> {
  final _nameController = TextEditingController();
  final _amountController = TextEditingController();
  final _reasonController = TextEditingController();
  bool _isGiving = false;
  String? _nameError;
  String? _amountError;

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
    final statusColor = _isGiving ? colors.accent : colors.positive;

    return AlertDialog(
      backgroundColor: colors.surfaceElevated,
      title: Text(
        "NEW ENTRY",
        style: TextStyle(
          color: colors.textPrimary,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: SingleChildScrollView(
        // Room for the floating label of the first field.
        padding: const EdgeInsets.only(top: 8),
        child: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: "NAME",
                  errorText: _nameError,
                  errorStyle: TextStyle(
                    color: colors.negative,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                autofocus: true,
                onChanged: (_) {
                  if (_nameError != null) {
                    setState(() => _nameError = null);
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amountController,
                decoration: InputDecoration(
                  labelText: "AMOUNT (MAD)",
                  errorText: _amountError,
                  errorStyle: TextStyle(
                    color: colors.negative,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  if (_amountError != null) {
                    setState(() => _amountError = null);
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _reasonController,
                decoration: const InputDecoration(
                  labelText: "REASON (OPTIONAL)",
                ),
                onChanged: (_) {
                  if (_amountError != null) {
                    setState(() => _amountError = null);
                  }
                },
              ),
              const SizedBox(height: 16),
              DirectionToggle(
                isGiving: _isGiving,
                isDark: widget.isDark,
                onChanged: (val) => setState(() => _isGiving = val),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          child: const Text("CANCEL"),
          onPressed: () => Navigator.of(context).pop(),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: statusColor,
            foregroundColor: _isGiving ? Colors.white : colors.onPositive,
          ),
          child: const Text("SAVE"),
          onPressed: () {
            final name = _nameController.text.trim();
            final amtStr = _amountController.text.trim();
            final reason = _reasonController.text.trim();

            if (name.isEmpty) {
              setState(() => _nameError = "Please enter a name.");
              return;
            }

            if (widget.existingNames.any(
              (existing) => existing.toLowerCase() == name.toLowerCase(),
            )) {
              setState(() => _nameError = "$name already exists.");
              return;
            }

            if (amtStr.isNotEmpty || reason.isNotEmpty) {
              final amt = double.tryParse(amtStr);
              if (amt == null || amt <= 0) {
                setState(
                  () => _amountError =
                      "Please enter a valid amount greater than 0.",
                );
                return;
              }
            }

            widget.onAdd(name, amtStr, reason, _isGiving);
          },
        ),
      ],
    );
  }
}
