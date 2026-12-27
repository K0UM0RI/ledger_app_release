import 'package:flutter/material.dart';
import '../models/friend.dart';
import '../models/transaction.dart';
import '../services/pdf_service.dart';

class FriendDetailsPage extends StatefulWidget {
  final Friend friend;
  final VoidCallback onSave;
  final VoidCallback? onDelete;
  final bool isDark;

  const FriendDetailsPage({
    super.key,
    required this.friend,
    required this.onSave,
    this.onDelete,
    this.isDark = false,
  });

  @override
  State<FriendDetailsPage> createState() => _FriendDetailsPageState();
}

class _FriendDetailsPageState extends State<FriendDetailsPage>
    with SingleTickerProviderStateMixin {
  final _amountController = TextEditingController();
  final _reasonController = TextEditingController();

  late TabController _tabController;

  // Tracks which settled cycles (by 1-based cycleNumber) are currently unfolded
  final Set<int> _expandedSettledCycles = {};

  // Calculator state (immediate running-total model)
  double _accumulatedTotal = 0.0;
  bool _hasAccumulated = false;
  String _pendingOperator = '+';
  String _currentInput = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _amountController.dispose();
    _reasonController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  // --- CALCULATOR LOGIC ---
  static const int _maxCalcInputLength = 12;

  bool get _isPendingDivideByZero {
    if (!_hasAccumulated || _pendingOperator != '÷') return false;
    final inputVal = double.tryParse(_currentInput);
    return inputVal != null && inputVal == 0;
  }

  void _showDivideByZeroSnackBar() {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Cannot divide by zero."),
        backgroundColor: Color(0xFFD71921),
      ),
    );
  }

  double get _liveTotal {
    final inputVal = double.tryParse(_currentInput);
    if (!_hasAccumulated) {
      final val = inputVal ?? 0.0;
      return val.isFinite ? val : 0.0;
    }
    if (inputVal == null) {
      return _accumulatedTotal.isFinite ? _accumulatedTotal : 0.0;
    }
    final double result;
    switch (_pendingOperator) {
      case '+':
        result = _accumulatedTotal + inputVal;
      case '-':
        result = _accumulatedTotal - inputVal;
      case '×':
        result = _accumulatedTotal * inputVal;
      case '÷':
        result = inputVal == 0 ? _accumulatedTotal : _accumulatedTotal / inputVal;
      default:
        result = _accumulatedTotal;
    }
    return result.isFinite ? result : _accumulatedTotal;
  }

  String _formatCalcNumber(double val) {
    if (!val.isFinite) return '0';
    if (val.abs() < 1e15 && val == val.roundToDouble()) {
      return val.toInt().toString();
    }
    return val.toStringAsFixed(2);
  }

  void _resetCalculator() {
    _accumulatedTotal = 0.0;
    _hasAccumulated = false;
    _pendingOperator = '+';
    _currentInput = '';
  }

  void _onCalcKeyPress(String key) {
    setState(() {
      if (key == 'C') {
        _resetCalculator();
        return;
      }
      if (key == '⌫') {
        if (_currentInput.isNotEmpty) {
          _currentInput =
              _currentInput.substring(0, _currentInput.length - 1);
        }
        return;
      }
      if (key == '+/-') {
        if (_currentInput.isNotEmpty && _currentInput != '0') {
          if (_currentInput.startsWith('-')) {
            _currentInput = _currentInput.substring(1);
          } else {
            _currentInput = '-$_currentInput';
          }
        } else if (_hasAccumulated) {
          _accumulatedTotal = -_accumulatedTotal;
        }
        return;
      }

      const operators = ['+', '-', '×', '÷'];
      if (operators.contains(key)) {
        if (_isPendingDivideByZero) {
          _showDivideByZeroSnackBar();
          return;
        }
        if (!_hasAccumulated && _currentInput.isEmpty) {
          if (key == '-') {
            _currentInput = '-';
          }
          return;
        }
        if (_currentInput.isNotEmpty && _currentInput != '-') {
          _accumulatedTotal = _liveTotal;
          _hasAccumulated = true;
          _currentInput = '';
          _pendingOperator = key;
          return;
        }
        if (_hasAccumulated && _currentInput.isEmpty) {
          _pendingOperator = key;
          return;
        }
        return;
      }

      if (key == '.') {
        if (_currentInput.contains('.')) return;
        if (_currentInput.length >= _maxCalcInputLength) return;
        if (_currentInput.isEmpty || _currentInput == '-') {
          _currentInput += '0.';
        } else {
          _currentInput += '.';
        }
        return;
      }

      // Digit 0-9 (capped to avoid double overflow)
      if (_currentInput.length >= _maxCalcInputLength) return;
      if (_currentInput == '0') {
        _currentInput = key;
      } else {
        _currentInput += key;
      }
    });
  }

  void _validateCalculatorAmount() {
    if (_isPendingDivideByZero) {
      _showDivideByZeroSnackBar();
      return;
    }
    final result = _liveTotal;
    if (!result.isFinite || result == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Calculate a non-zero amount first."),
          backgroundColor: Color(0xFFD71921),
        ),
      );
      return;
    }

    final formattedAmt = _formatCalcNumber(result.abs());
    final initialIsGiving = result < 0;

    _tabController.animateTo(0);
    _addTransaction(
      prefilledAmount: formattedAmt,
      initialIsGiving: initialIsGiving,
      clearCalculatorOnSave: true,
    );
  }

  void _addTransaction({
    String? prefilledAmount,
    bool initialIsGiving = false,
    bool clearCalculatorOnSave = false,
  }) {
    if (prefilledAmount != null) {
      _amountController.text = prefilledAmount;
    } else {
      _amountController.clear();
    }
    _reasonController.clear();

    bool isGiving = initialIsGiving;
    String? amountError;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final statusColor =
              isGiving ? const Color(0xFFD71921) : Colors.green;

          return AlertDialog(
            backgroundColor:
                widget.isDark ? const Color(0xFF111111) : Colors.white,
            title: Text(
              "ADD TRANSACTION",
              style: TextStyle(
                color: widget.isDark ? Colors.white : Colors.black,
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
                      errorText: amountError,
                      errorStyle: const TextStyle(
                        color: Color(0xFFD71921),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    autofocus: prefilledAmount == null,
                    onChanged: (_) {
                      if (amountError != null) {
                        setDialogState(() => amountError = null);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _reasonController,
                    decoration: const InputDecoration(labelText: "REASON"),
                    autofocus: prefilledAmount != null,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isGiving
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
                        activeThumbColor: const Color(0xFFD71921),
                        inactiveThumbColor: Colors.green,
                        activeTrackColor:
                            const Color(0xFFD71921).withValues(alpha: 0.4),
                        inactiveTrackColor:
                            Colors.green.withValues(alpha: 0.4),
                        value: isGiving,
                        onChanged: (val) {
                          setDialogState(() {
                            isGiving = val;
                          });
                        },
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
                child:
                    const Text("CANCEL", style: TextStyle(color: Colors.grey)),
                onPressed: () => Navigator.pop(context),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: statusColor,
                ),
                child:
                    const Text("SAVE", style: TextStyle(color: Colors.white)),
                onPressed: () {
                  final amountStr = _amountController.text.trim();
                  final reason = _reasonController.text.trim();

                  final parsedAmount = double.tryParse(amountStr);
                  if (parsedAmount == null || parsedAmount <= 0) {
                    setDialogState(
                      () => amountError =
                          "Please enter a valid amount greater than 0.",
                    );
                    return;
                  }

                  final double amount =
                      isGiving ? -parsedAmount.abs() : parsedAmount.abs();

                  setState(() {
                    widget.friend.addTransaction(
                      Transaction(
                        amount: amount,
                        date: DateTime.now(),
                        reason: reason.isEmpty ? "Payment" : reason,
                      ),
                    );
                    if (clearCalculatorOnSave) {
                      _resetCalculator();
                    }
                  });

                  widget.onSave();

                  _amountController.clear();
                  _reasonController.clear();
                  Navigator.pop(context);
                },
              ),
            ],
          );
        },
      ),
    );
  }

  void _deleteFriend() {
    final bool hasBalance = !widget.friend.hasZeroBalance;
    final signedBal =
        '${widget.friend.amountOwed >= 0 ? '+' : ''}${widget.friend.amountOwed.toStringAsFixed(2)} MAD';

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: widget.isDark ? const Color(0xFF111111) : Colors.white,
        title: Text(
          "DELETE FRIEND?",
          style: TextStyle(
            color: widget.isDark ? Colors.white : Colors.black,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: hasBalance
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD71921).withValues(alpha: 0.14),
                      border: Border.all(
                        color: const Color(0xFFD71921).withValues(alpha: 0.6),
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      "Warning: ${widget.friend.name} still has an active balance of $signedBal.",
                      style: const TextStyle(
                        color: Color(0xFFD71921),
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Text(
                    "Are you sure you want to delete ${widget.friend.name} and all transactions?",
                    style: TextStyle(
                      color: widget.isDark ? Colors.grey : Colors.black87,
                    ),
                  ),
                ],
              )
            : Text(
                "Are you sure you want to delete ${widget.friend.name} and all transactions?",
                style: TextStyle(
                  color: widget.isDark ? Colors.grey : Colors.black87,
                ),
              ),
        actions: [
          TextButton(
            child: const Text("CANCEL", style: TextStyle(color: Colors.grey)),
            onPressed: () => Navigator.pop(context),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD71921),
            ),
            child: const Text("DELETE", style: TextStyle(color: Colors.white)),
            onPressed: () {
              Navigator.pop(context);
              if (widget.onDelete != null) {
                widget.onDelete!();
              }
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }

  void _settleUp() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: widget.isDark ? const Color(0xFF111111) : Colors.white,
        title: Text(
          "SETTLE UP?",
          style: TextStyle(
            color: widget.isDark ? Colors.white : Colors.black,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          "Settle difference with ${widget.friend.amountOwed.abs().toStringAsFixed(2)} MAD",
          style: TextStyle(
            color: widget.isDark ? Colors.grey : Colors.black87,
          ),
        ),
        actions: [
          TextButton(
            child: const Text("CANCEL", style: TextStyle(color: Colors.grey)),
            onPressed: () => Navigator.pop(context),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
            child: const Text("SETTLE", style: TextStyle(color: Colors.white)),
            onPressed: () {
              setState(() {
                widget.friend.addTransaction(
                  Transaction(
                    amount: -widget.friend.amountOwed,
                    date: DateTime.now(),
                    reason: "Settled up",
                  ),
                );
              });
              widget.onSave();
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _sharePdfStatement() async {
    try {
      await PdfService.shareStatementPdf(widget.friend);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Failed to share PDF: $e"),
          backgroundColor: const Color(0xFFD71921),
        ),
      );
    }
  }

  void _editTransactionDialog(Transaction tx) {
    showDialog(
      context: context,
      builder: (ctx) => _EditTransactionModal(
        transaction: tx,
        isDark: widget.isDark,
        onShowHistory: () => _showCorrectionHistoryDialog(tx),
        onSave: (double newAmt, String newReason) {
          if ((newAmt - tx.amount).abs() < 0.005 && newReason == tx.reason) {
            return;
          }
          setState(() {
            widget.friend.correctTransaction(tx, newAmt, newReason);
          });
          widget.onSave();
        },
      ),
    );
  }

  void _showCorrectionHistoryDialog(Transaction tx) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor:
            widget.isDark ? const Color(0xFF111111) : Colors.white,
        title: Text(
          "HISTORY",
          style: TextStyle(
            color: widget.isDark ? Colors.white : Colors.black,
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
                ...List.generate(tx.editHistory.length, (i) {
                  final edit = tx.editHistory[i];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8.0),
                    child: Text(
                      "#${i + 1}: ${edit.previousAmount >= 0 ? '+' : ''}${edit.previousAmount.toStringAsFixed(2)} MAD (\"${edit.previousReason}\")\n${edit.editedAt.toString().substring(0, 16)}",
                      style:
                          const TextStyle(fontSize: 11, fontFamily: 'Courier'),
                    ),
                  );
                }),
                const Divider(),
                Text(
                  "Current: ${tx.amount >= 0 ? '+' : ''}${tx.amount.toStringAsFixed(2)} MAD (\"${tx.reason}\")",
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    fontFamily: 'Courier',
                    color:
                        tx.amount >= 0 ? Colors.green : const Color(0xFFD71921),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            child: const Text("CLOSE", style: TextStyle(color: Colors.grey)),
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  Widget _buildCalcButton(
    String label, {
    Color? textColor,
    Color? bgColor,
    double fontSize = 28,
    int flex = 1,
  }) {
    final defaultBg =
        widget.isDark ? const Color(0xFF171717) : Colors.grey[200]!;
    final defaultText = widget.isDark ? Colors.white : Colors.black87;

    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.all(6.0),
        child: SizedBox.expand(
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: bgColor ?? defaultBg,
              foregroundColor: textColor ?? defaultText,
              elevation: 0,
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(40),
              ),
            ),
            onPressed: () => _onCalcKeyPress(label),
            child: Text(
              label,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w500,
                color: textColor ?? defaultText,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCalculatorTab() {
    final liveResult = _liveTotal;
    final totalText = "${liveResult.toStringAsFixed(2)} MAD";
    final currentStepText = !_hasAccumulated
        ? (_currentInput.isEmpty ? "0" : _currentInput)
        : "$_pendingOperator ${_currentInput.isEmpty ? '' : _currentInput}";

    const accentRed = Color(0xFFD71921);
    const opGreen = Color(0xFF4CAF50);
    final opBg = widget.isDark ? const Color(0xFF1F1F1F) : Colors.grey[300]!;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        children: [
          // Samsung-style open top display area: Running Total + Current Step
          Expanded(
            flex: 3,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    reverse: true,
                    child: Text(
                      totalText,
                      style: TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w600,
                        color: liveResult < 0
                            ? accentRed
                            : (widget.isDark ? Colors.white : Colors.black),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    currentStepText,
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w500,
                      color: opGreen,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Divider(
            color: widget.isDark ? Colors.white12 : Colors.black12,
            height: 20,
            thickness: 1,
          ),
          // 5-Row Samsung-proportioned Keypad (no '=' button; Validate '✓' at bottom-right)
          Expanded(
            flex: 7,
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      _buildCalcButton(
                        'C',
                        textColor: accentRed,
                        bgColor: opBg,
                        fontSize: 26,
                      ),
                      _buildCalcButton(
                        '+/-',
                        textColor: opGreen,
                        bgColor: opBg,
                        fontSize: 24,
                      ),
                      _buildCalcButton(
                        '⌫',
                        textColor: opGreen,
                        bgColor: opBg,
                        fontSize: 26,
                      ),
                      _buildCalcButton(
                        '÷',
                        textColor: opGreen,
                        bgColor: opBg,
                        fontSize: 34,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      _buildCalcButton('7'),
                      _buildCalcButton('8'),
                      _buildCalcButton('9'),
                      _buildCalcButton(
                        '×',
                        textColor: opGreen,
                        bgColor: opBg,
                        fontSize: 32,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      _buildCalcButton('4'),
                      _buildCalcButton('5'),
                      _buildCalcButton('6'),
                      _buildCalcButton(
                        '-',
                        textColor: opGreen,
                        bgColor: opBg,
                        fontSize: 36,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      _buildCalcButton('1'),
                      _buildCalcButton('2'),
                      _buildCalcButton('3'),
                      _buildCalcButton(
                        '+',
                        textColor: opGreen,
                        bgColor: opBg,
                        fontSize: 32,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      _buildCalcButton('0', flex: 2),
                      _buildCalcButton('.', fontSize: 32),
                      Expanded(
                        flex: 1,
                        child: Padding(
                          padding: const EdgeInsets.all(6.0),
                          child: SizedBox.expand(
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: accentRed,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: EdgeInsets.zero,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(40),
                                ),
                              ),
                              onPressed: _validateCalculatorAmount,
                              child: const Icon(
                                Icons.check,
                                size: 32,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatCycleDateRange(TransactionCycle cycle) {
    final start = cycle.startDate.toString().substring(0, 10);
    final end = cycle.endDate.toString().substring(0, 10);
    return start == end ? start : "$start → $end";
  }

  Widget _buildTransactionTile(
    Transaction tx,
    Color moneyColor, {
    bool isInsideCycle = false,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.symmetric(
        horizontal: isInsideCycle ? 16 : 20,
        vertical: isInsideCycle ? 2 : 4,
      ),
      dense: isInsideCycle,
      onTap: () => _editTransactionDialog(tx),
      onLongPress: () => _editTransactionDialog(tx),
      leading: Icon(
        tx.amount >= 0 ? Icons.arrow_back : Icons.arrow_forward,
        color: tx.amount >= 0 ? Colors.green : moneyColor,
        size: isInsideCycle ? 20 : 24,
      ),
      title: Text(
        tx.reason,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: widget.isDark ? Colors.white : Colors.black,
        ),
      ),
      subtitle: Text(
        "${tx.date.toString().substring(0, 16)}${tx.isEdited ? ' (edited)' : ''}",
        style: const TextStyle(color: Colors.grey),
      ),
      trailing: Text(
        "${tx.amount.toStringAsFixed(2)} MAD",
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: isInsideCycle ? 14 : 15,
          fontFamily: 'Courier',
          color: widget.isDark ? Colors.white : Colors.black87,
        ),
      ),
    );
  }

  Widget _buildSettledCycleCard(TransactionCycle cycle, Color moneyColor) {
    final bool isExpanded = _expandedSettledCycles.contains(cycle.cycleNumber);
    final Color cardBg = widget.isDark
        ? const Color(0xFF141414)
        : Colors.grey.shade100;
    final Color borderColor = widget.isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.10);
    final Color titleColor = widget.isDark ? Colors.white : Colors.black87;
    final count = cycle.transactions.length;
    final txLabel = count == 1 ? "1 transaction" : "$count transactions";
    final cycleTxsNewestFirst = cycle.transactions.reversed.toList();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Material(
        color: cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: borderColor, width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: () {
                setState(() {
                  if (isExpanded) {
                    _expandedSettledCycles.remove(cycle.cycleNumber);
                  } else {
                    _expandedSettledCycles.add(cycle.cycleNumber);
                  }
                });
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_outline,
                      color: Colors.green,
                      size: 20,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _formatCycleDateRange(cycle),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.0,
                              color: titleColor,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            txLabel,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.grey,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      "${cycle.totalVolume.toStringAsFixed(2)} MAD",
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Courier',
                        color: Colors.green,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      isExpanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      color: Colors.grey,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
            if (isExpanded) ...[
              Divider(
                height: 1,
                thickness: 1,
                color: borderColor,
              ),
              ...cycleTxsNewestFirst.map(
                (tx) => _buildTransactionTile(
                  tx,
                  moneyColor,
                  isInsideCycle: true,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final headerColor =
        widget.isDark ? const Color(0xFF1A1A1A) : Colors.grey[200];
    final headerTextColor = widget.isDark ? Colors.white54 : Colors.grey[600];
    final moneyColor = widget.isDark ? const Color(0xFFD71921) : Colors.red;

    final allCycles = widget.friend.transactionCycles;
    final settledCycles = allCycles.where((c) => c.isSettled).toList();
    final TransactionCycle? activeCycle = allCycles.isNotEmpty && !allCycles.last.isSettled
        ? allCycles.last
        : null;
    final bool allSettledExpanded = settledCycles.isNotEmpty &&
        settledCycles.every((c) => _expandedSettledCycles.contains(c.cycleNumber));

    // Build flat list of items in newest-first order:
    // 1. Active cycle transactions (unfolded directly)
    // 2. Settled cycles (folded cards, newest cycle first)
    final List<Object> ledgerItems = [
      if (activeCycle != null) ...activeCycle.transactions.reversed,
      ...settledCycles.reversed,
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.friend.name.toUpperCase(),
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.5),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_outlined),
            tooltip: "Share PDF",
            onPressed: _sharePdfStatement,
          ),
          if (!widget.friend.hasZeroBalance)
            IconButton(
              icon: const Icon(Icons.handshake),
              color: Colors.green,
              tooltip: "Settle Up",
              onPressed: _settleUp,
            ),
          Center(
            child: Padding(
              padding: const EdgeInsets.only(right: 4.0),
              child: Text(
                "${widget.friend.amountOwed.toStringAsFixed(2)} MAD",
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  fontFamily: 'Courier',
                  color: widget.friend.amountOwed >= 0
                      ? Colors.green
                      : moneyColor,
                ),
              ),
            ),
          ),
          PopupMenuButton<String>(
            key: const Key('friend_more_menu_button'),
            icon: const Icon(Icons.more_vert),
            tooltip: 'More options',
            onSelected: (value) {
              if (value == 'delete') {
                _deleteFriend();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem<String>(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(
                      Icons.delete_outline,
                      color: Color(0xFFD71921),
                      size: 20,
                    ),
                    SizedBox(width: 10),
                    Text(
                      'Delete Friend',
                      style: TextStyle(color: Color(0xFFD71921)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: const Color(0xFFD71921),
          labelColor: const Color(0xFFD71921),
          unselectedLabelColor: Colors.grey,
          tabs: [
            Tab(
              icon: const Icon(Icons.receipt_long, size: 20),
              text: "MONEY (${widget.friend.transactions.length})",
            ),
            const Tab(
              icon: Icon(Icons.calculate_outlined, size: 20),
              text: "CALCULATOR",
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // --- TAB 1: TRANSACTIONS / MONEY ---
          Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                color: headerColor,
                width: double.infinity,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      "TRANSACTION HISTORY",
                      style: TextStyle(
                        color: headerTextColor,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 2,
                        fontSize: 12,
                      ),
                    ),
                    if (settledCycles.isNotEmpty)
                      InkWell(
                        onTap: () {
                          setState(() {
                            if (allSettledExpanded) {
                              _expandedSettledCycles.clear();
                            } else {
                              _expandedSettledCycles.addAll(
                                settledCycles.map((c) => c.cycleNumber),
                              );
                            }
                          });
                        },
                        child: Text(
                          allSettledExpanded ? "FOLD ALL" : "EXPAND ALL",
                          style: const TextStyle(
                            color: Color(0xFFD71921),
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.2,
                            fontSize: 11,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: ledgerItems.isEmpty
                    ? const Center(
                        child: Text(
                          "No transactions recorded yet.",
                          style: TextStyle(color: Colors.grey),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.only(bottom: 84),
                        itemCount: ledgerItems.length,
                        itemBuilder: (context, index) {
                          final item = ledgerItems[index];
                          if (item is TransactionCycle) {
                            return _buildSettledCycleCard(item, moneyColor);
                          }
                          return _buildTransactionTile(
                            item as Transaction,
                            moneyColor,
                          );
                        },
                      ),
              ),
            ],
          ),

          // --- TAB 2: CALCULATOR ---
          _buildCalculatorTab(),
        ],
      ),
      floatingActionButton: _tabController.index == 0
          ? FloatingActionButton(
              onPressed: () => _addTransaction(),
              backgroundColor: const Color(0xFFD71921),
              tooltip: "Add Transaction",
              child: const Icon(Icons.add_card),
            )
          : null,
    );
  }
}

class _EditTransactionModal extends StatefulWidget {
  final Transaction transaction;
  final bool isDark;
  final VoidCallback onShowHistory;
  final void Function(double newAmount, String newReason) onSave;

  const _EditTransactionModal({
    required this.transaction,
    required this.isDark,
    required this.onShowHistory,
    required this.onSave,
  });

  @override
  State<_EditTransactionModal> createState() => _EditTransactionModalState();
}

class _EditTransactionModalState extends State<_EditTransactionModal> {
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
    final activeColor = _isGiving ? const Color(0xFFD71921) : Colors.green;
    final tx = widget.transaction;

    return AlertDialog(
      backgroundColor: widget.isDark ? const Color(0xFF111111) : Colors.white,
      title: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            "EDIT ENTRY",
            style: TextStyle(
              color: widget.isDark ? Colors.white : Colors.black,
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
              errorStyle: const TextStyle(
                color: Color(0xFFD71921),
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
                activeThumbColor: const Color(0xFFD71921),
                inactiveThumbColor: Colors.green,
                activeTrackColor: const Color(0xFFD71921).withValues(alpha: 0.4),
                inactiveTrackColor: Colors.green.withValues(alpha: 0.4),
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
