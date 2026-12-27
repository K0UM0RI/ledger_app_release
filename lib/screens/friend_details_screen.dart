import 'package:flutter/material.dart';
import '../models/friend.dart';
import '../models/transaction.dart';
import '../services/pdf_service.dart';
import '../theme/ledger_theme.dart';
import '../widgets/quick_calculator_tab.dart';
import '../widgets/transaction_dialogs.dart';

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
  late TabController _tabController;
  final QuickCalculatorController _calculatorController =
      QuickCalculatorController();

  // Tracks which settled cycles (by 1-based cycleNumber) are currently unfolded
  final Set<int> _expandedSettledCycles = {};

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
    _tabController.dispose();
    super.dispose();
  }

  void _addTransaction({
    String? prefilledAmount,
    bool initialIsGiving = false,
    bool clearCalculatorOnSave = false,
  }) {
    showDialog(
      context: context,
      builder: (context) => AddTransactionDialog(
        isDark: widget.isDark,
        prefilledAmount: prefilledAmount,
        initialIsGiving: initialIsGiving,
        onSave: (double amount, String reason) {
          setState(() {
            widget.friend.addTransaction(
              Transaction(
                amount: amount,
                date: DateTime.now(),
                reason: reason,
              ),
            );
            if (clearCalculatorOnSave) {
              _calculatorController.reset();
            }
          });
          widget.onSave();
        },
      ),
    );
  }

  void _deleteFriend() {
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
    final bool hasBalance = !widget.friend.hasZeroBalance;
    final signedBal =
        '${widget.friend.amountOwed >= 0 ? '+' : ''}${widget.friend.amountOwed.toStringAsFixed(2)} MAD';

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.surfaceElevated,
        title: Text(
          "DELETE FRIEND?",
          style: TextStyle(
            color: colors.textPrimary,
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
                      color: colors.accent.withValues(alpha: 0.14),
                      border: Border.all(
                        color: colors.accent.withValues(alpha: 0.6),
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      "Warning: ${widget.friend.name} still has an active balance of $signedBal.",
                      style: TextStyle(
                        color: colors.accent,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Text(
                    "Are you sure you want to delete ${widget.friend.name} and all transactions?",
                    style: TextStyle(color: colors.textSecondary),
                  ),
                ],
              )
            : Text(
                "Are you sure you want to delete ${widget.friend.name} and all transactions?",
                style: TextStyle(color: colors.textSecondary),
              ),
        actions: [
          TextButton(
            child: const Text("CANCEL", style: TextStyle(color: Colors.grey)),
            onPressed: () => Navigator.pop(context),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: colors.accent),
            child: const Text("DELETE", style: TextStyle(color: Colors.white)),
            onPressed: () {
              Navigator.pop(context);
              widget.onDelete?.call();
              Navigator.pop(context);
            },
          ),
        ],
      ),
    );
  }

  void _settleUp() {
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: colors.surfaceElevated,
        title: Text(
          "SETTLE UP?",
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          "Settle difference with ${widget.friend.amountOwed.abs().toStringAsFixed(2)} MAD",
          style: TextStyle(color: colors.textSecondary),
        ),
        actions: [
          TextButton(
            child: const Text("CANCEL", style: TextStyle(color: Colors.grey)),
            onPressed: () => Navigator.pop(context),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: colors.positive),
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
          backgroundColor: LedgerColors.nothingRed,
        ),
      );
    }
  }

  void _editTransactionDialog(Transaction tx) {
    showDialog(
      context: context,
      builder: (ctx) => EditTransactionDialog(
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
      builder: (ctx) => CorrectionHistoryDialog(
        transaction: tx,
        isDark: widget.isDark,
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
    LedgerColors colors, {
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
        color: tx.amount >= 0 ? colors.positive : colors.negative,
        size: isInsideCycle ? 20 : 24,
      ),
      title: Text(
        tx.reason,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: colors.textPrimary,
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
          fontFamily: colors.monoFontFamily,
          color: colors.textPrimary,
        ),
      ),
    );
  }

  Widget _buildSettledCycleCard(TransactionCycle cycle, LedgerColors colors) {
    final bool isExpanded = _expandedSettledCycles.contains(cycle.cycleNumber);
    final Color cardBg = widget.isDark
        ? const Color(0xFF141414)
        : Colors.grey.shade100;
    final count = cycle.transactions.length;
    final txLabel = count == 1 ? "1 transaction" : "$count transactions";
    final cycleTxsNewestFirst = cycle.transactions.reversed.toList();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Material(
        color: cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.border, width: 1),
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
                    Icon(
                      Icons.check_circle_outline,
                      color: colors.positive,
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
                              color: colors.textPrimary,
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
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        fontFamily: colors.monoFontFamily,
                        color: colors.positive,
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
              Divider(height: 1, thickness: 1, color: colors.border),
              ...cycleTxsNewestFirst.map(
                (tx) => _buildTransactionTile(
                  tx,
                  colors,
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
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
    final headerTextColor = widget.isDark ? Colors.white54 : Colors.grey[600];

    final allCycles = widget.friend.transactionCycles;
    final settledCycles = allCycles.where((c) => c.isSettled).toList();
    final TransactionCycle? activeCycle =
        allCycles.isNotEmpty && !allCycles.last.isSettled
            ? allCycles.last
            : null;
    final bool allSettledExpanded = settledCycles.isNotEmpty &&
        settledCycles.every(
          (c) => _expandedSettledCycles.contains(c.cycleNumber),
        );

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
              color: colors.positive,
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
                  fontFamily: colors.monoFontFamily,
                  color: widget.friend.amountOwed >= 0
                      ? colors.positive
                      : colors.negative,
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
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(
                      Icons.delete_outline,
                      color: colors.accent,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Delete Friend',
                      style: TextStyle(color: colors.accent),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: colors.accent,
          labelColor: colors.accent,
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
          Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                color: colors.surfaceSubtle,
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
                          style: TextStyle(
                            color: colors.accent,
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
                            return _buildSettledCycleCard(item, colors);
                          }
                          return _buildTransactionTile(
                            item as Transaction,
                            colors,
                          );
                        },
                      ),
              ),
            ],
          ),
          QuickCalculatorTab(
            isDark: widget.isDark,
            controller: _calculatorController,
            onValidate: (formattedAmount, initialIsGiving) {
              _tabController.animateTo(0);
              _addTransaction(
                prefilledAmount: formattedAmount,
                initialIsGiving: initialIsGiving,
                clearCalculatorOnSave: true,
              );
            },
          ),
        ],
      ),
      floatingActionButton: _tabController.index == 0
          ? FloatingActionButton(
              onPressed: () => _addTransaction(),
              backgroundColor: colors.accent,
              tooltip: "Add Transaction",
              child: const Icon(Icons.add_card),
            )
          : null,
    );
  }
}
