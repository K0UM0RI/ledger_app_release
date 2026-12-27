import 'package:flutter/material.dart';
import '../models/transaction.dart';
import '../theme/ledger_theme.dart';

class AddTransactionDialog extends StatefulWidget {
  final bool isDark;
  final String? prefilledAmount;
  final bool initialIsGiving;
  final void Function(double amount, String reason) onSave;

  const AddTransactionDialog({
    super.key,
    required this.isDark,
    this.prefilledAmount,
    this.initialIsGiving = false,
    required this.onSave,
  });

  @override
  State<AddTransactionDialog> createState() => _AddTransactionDialogState();
}

class _AddTransactionDialogState extends State<AddTransactionDialog> {
  late final TextEditingController _amountController;
  final TextEditingController _reasonController = TextEditingController();
  late bool _isGiving;
  String? _amountError;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(text: widget.prefilledAmount ?? '');
    _isGiving = widget.initialIsGiving;
  }

  @override
  void dispose() {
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
        "ADD TRANSACTION",
        style: TextStyle(
          color: colors.textPrimary,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _amountController,
              decoration: InputDecoration(
                labelText: "AMOUNT (MAD)",
                errorText: _amountError,
                errorStyle: TextStyle(
                  color: colors.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              autofocus: widget.prefilledAmount == null,
              onChanged: (_) {
                if (_amountError != null) {
                  setState(() => _amountError = null);
                }
              },
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _reasonController,
              decoration: const InputDecoration(labelText: "REASON"),
              autofocus: widget.prefilledAmount != null,
            ),
            const SizedBox(height: 16),
            Text(
              _isGiving
                  ? "I owe them (Borrowed money)"
                  : "They owe me (Lent money)",
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: statusColor,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                const Text(
                  "Lent (+)",
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
                Switch(
                  activeThumbColor: colors.accent,
                  inactiveThumbColor: colors.positive,
                  activeTrackColor: colors.accent.withValues(alpha: 0.4),
                  inactiveTrackColor: colors.positive.withValues(alpha: 0.4),
                  value: _isGiving,
                  onChanged: (val) => setState(() => _isGiving = val),
                ),
                const Text(
                  "Borrowed (-)",
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          child: const Text("CANCEL", style: TextStyle(color: Colors.grey)),
          onPressed: () => Navigator.pop(context),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: statusColor),
          child: const Text("SAVE", style: TextStyle(color: Colors.white)),
          onPressed: () {
            final parsedAmount = double.tryParse(_amountController.text.trim());
            if (parsedAmount == null || parsedAmount <= 0) {
              setState(
                () => _amountError =
                    "Please enter a valid amount greater than 0.",
              );
              return;
            }
            final reason = _reasonController.text.trim();
            final amount =
                _isGiving ? -parsedAmount.abs() : parsedAmount.abs();
            widget.onSave(amount, reason.isEmpty ? "Payment" : reason);
            Navigator.pop(context);
          },
        ),
      ],
    );
  }
}

class EditTransactionDialog extends StatefulWidget {
  final Transaction transaction;
  final bool isDark;
  final VoidCallback onShowHistory;
  final void Function(double newAmount, String newReason) onSave;

  const EditTransactionDialog({
    super.key,
    required this.transaction,
    required this.isDark,
    required this.onShowHistory,
    required this.onSave,
  });

  @override
  State<EditTransactionDialog> createState() => _EditTransactionDialogState();
}

class _EditTransactionDialogState extends State<EditTransactionDialog> {
  late final TextEditingController _amtController;
  late final TextEditingController _reasonController;
  late bool _isGiving;
  String? _amountError;

  @override
  void initState() {
    super.initState();
    _amtController = TextEditingController(
      text: widget.transaction.amount.abs().toStringAsFixed(2),
    );
    _reasonController = TextEditingController(text: widget.transaction.reason);
    _isGiving = widget.transaction.amount < 0;
  }

  @override
  void dispose() {
    _amtController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
    final activeColor = _isGiving ? colors.accent : colors.positive;
    final tx = widget.transaction;

    return AlertDialog(
      backgroundColor: colors.surfaceElevated,
      title: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            "EDIT ENTRY",
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (tx.isEdited)
            TextButton.icon(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(40, 24),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.history, size: 14, color: Colors.grey),
              label: Text(
                "HISTORY (${tx.editHistory.length})",
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
              onPressed: widget.onShowHistory,
            ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _amtController,
            decoration: InputDecoration(
              labelText: "AMOUNT",
              errorText: _amountError,
              errorStyle: TextStyle(
                color: colors.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            autofocus: true,
            onChanged: (_) {
              if (_amountError != null) {
                setState(() => _amountError = null);
              }
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _reasonController,
            decoration: const InputDecoration(labelText: "REASON"),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                "Lent",
                style: TextStyle(color: Colors.grey, fontSize: 13),
              ),
              const SizedBox(width: 8),
              Switch(
                activeThumbColor: colors.accent,
                inactiveThumbColor: colors.positive,
                activeTrackColor: colors.accent.withValues(alpha: 0.4),
                inactiveTrackColor: colors.positive.withValues(alpha: 0.4),
                value: _isGiving,
                onChanged: (val) => setState(() => _isGiving = val),
              ),
              const SizedBox(width: 8),
              const Text(
                "Borrowed",
                style: TextStyle(color: Colors.grey, fontSize: 13),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          child: const Text("CANCEL", style: TextStyle(color: Colors.grey)),
          onPressed: () => Navigator.pop(context),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: activeColor),
          child: const Text("SAVE", style: TextStyle(color: Colors.white)),
          onPressed: () {
            final parsed = double.tryParse(_amtController.text.trim());
            if (parsed == null || parsed <= 0) {
              setState(
                () => _amountError =
                    "Please enter a valid amount greater than 0.",
              );
              return;
            }
            final newReason = _reasonController.text.trim();
            final resolvedReason = newReason.isEmpty ? "Payment" : newReason;
            final newAmt = _isGiving ? -parsed.abs() : parsed.abs();
            widget.onSave(newAmt, resolvedReason);
            Navigator.pop(context);
          },
        ),
      ],
    );
  }
}

class CorrectionHistoryDialog extends StatelessWidget {
  final Transaction transaction;
  final bool isDark;

  const CorrectionHistoryDialog({
    super.key,
    required this.transaction,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: isDark);
    return AlertDialog(
      backgroundColor: colors.surfaceElevated,
      title: Text(
        "HISTORY",
        style: TextStyle(
          color: colors.textPrimary,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ...List.generate(transaction.editHistory.length, (i) {
                final edit = transaction.editHistory[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8.0),
                  child: Text(
                    "#${i + 1}: ${edit.previousAmount >= 0 ? '+' : ''}${edit.previousAmount.toStringAsFixed(2)} MAD (\"${edit.previousReason}\")\n${edit.editedAt.toString().substring(0, 16)}",
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: colors.monoFontFamily,
                    ),
                  ),
                );
              }),
              const Divider(),
              Text(
                "Current: ${transaction.amount >= 0 ? '+' : ''}${transaction.amount.toStringAsFixed(2)} MAD (\"${transaction.reason}\")",
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  fontFamily: colors.monoFontFamily,
                  color:
                      transaction.amount >= 0 ? colors.positive : colors.accent,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          child: const Text("CLOSE", style: TextStyle(color: Colors.grey)),
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}
