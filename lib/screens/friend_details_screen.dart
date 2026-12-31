import 'package:flutter/material.dart';
import '../models/friend.dart';
import '../models/transaction.dart';
import '../services/pdf_service.dart';
import '../theme/ledger_theme.dart';
import '../widgets/ledger_ui.dart';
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

  // Tracks which settled cycles (by 1-based cycleNumber) are currently unfolded.
  final Set<int> _expandedSettledCycles = {};
  // Tracks whether the multi-cycle "Settled history" group is unfolded.
  bool _isSettledHistoryExpanded = false;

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
              Transaction(amount: amount, date: DateTime.now(), reason: reason),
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
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: colors.negative.withValues(alpha: 0.10),
                      border: Border.all(
                        color: colors.negative.withValues(alpha: 0.4),
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      "Warning: ${widget.friend.name} still has an active balance of $signedBal.",
                      style: TextStyle(
                        color: colors.negative,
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
            child: const Text("CANCEL"),
            onPressed: () => Navigator.pop(context),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: colors.accent),
            child: const Text("DELETE"),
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
            child: const Text("CANCEL"),
            onPressed: () => Navigator.pop(context),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: colors.positive,
              foregroundColor: colors.onPositive,
            ),
            child: const Text("SETTLE"),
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
      builder: (ctx) =>
          CorrectionHistoryDialog(transaction: tx, isDark: widget.isDark),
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
    final bool isLent = tx.amount >= 0;
    final Color color = isLent ? colors.positive : colors.negative;

    return ListTile(
      contentPadding: EdgeInsets.fromLTRB(isInsideCycle ? 12 : 16, 0, 16, 0),
      dense: true,
      visualDensity: const VisualDensity(vertical: -2),
      horizontalTitleGap: 12,
      onTap: () => _editTransactionDialog(tx),
      onLongPress: () => _editTransactionDialog(tx),
      leading: Container(
        width: isInsideCycle ? 28 : 34,
        height: isInsideCycle ? 28 : 34,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          shape: BoxShape.circle,
        ),
        // Money going out to them, or coming in to me.
        child: Icon(
          isLent ? Icons.north_east : Icons.south_west,
          color: color,
          size: isInsideCycle ? 14 : 16,
        ),
      ),
      title: Text(
        tx.reason,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: isInsideCycle ? 13 : 14,
          fontWeight: FontWeight.w600,
          color: colors.textPrimary,
        ),
      ),
      subtitle: Text(
        "${tx.date.toString().substring(0, 16)}${tx.isEdited ? ' (edited)' : ''}",
        style: TextStyle(fontSize: 12, color: colors.textSecondary),
      ),
      trailing: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.4,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: MoneyText(
            tx.amount,
            signed: true,
            color: color,
            fontSize: isInsideCycle ? 13 : 15,
          ),
        ),
      ),
    );
  }

  Widget _buildSettledCycleRow(
    TransactionCycle cycle,
    LedgerColors colors, {
    bool isNested = false,
  }) {
    final bool isExpanded = _expandedSettledCycles.contains(cycle.cycleNumber);
    final count = cycle.transactions.length;
    final txLabel = count == 1 ? "1 transaction" : "$count transactions";
    final cycleTxsNewestFirst = cycle.transactions.reversed.toList();

    return Column(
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
            padding: EdgeInsets.fromLTRB(isNested ? 12 : 16, 10, 16, 10),
            child: Row(
              children: [
                Icon(
                  Icons.check_circle_outline,
                  color: colors.positive,
                  size: isNested ? 18 : 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _formatCycleDateRange(cycle),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.4,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        txLabel,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                MoneyText(
                  cycle.totalVolume,
                  color: colors.textSecondary,
                  fontSize: 14,
                ),
                const SizedBox(width: 4),
                Icon(
                  isExpanded
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  color: colors.textSecondary,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
        if (isExpanded)
          Container(
            margin: EdgeInsets.only(left: isNested ? 20 : 25, bottom: 4),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: colors.border, width: 1.5)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: cycleTxsNewestFirst
                  .map(
                    (tx) =>
                        _buildTransactionTile(tx, colors, isInsideCycle: true),
                  )
                  .toList(),
            ),
          ),
      ],
    );
  }

  Widget _buildSettledHistoryGroup(
    List<TransactionCycle> settledCycles,
    LedgerColors colors,
  ) {
    final totalTransactions = settledCycles.fold<int>(
      0,
      (sum, cycle) => sum + cycle.transactions.length,
    );
    final cyclesNewestFirst = settledCycles.reversed.toList();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          key: const Key('settled_history_toggle'),
          onTap: () {
            setState(() {
              _isSettledHistoryExpanded = !_isSettledHistoryExpanded;
              if (!_isSettledHistoryExpanded) {
                _expandedSettledCycles.clear();
              }
            });
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.history, color: colors.textSecondary, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Settled history',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${settledCycles.length} cycles · $totalTransactions transactions',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  _isSettledHistoryExpanded
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  color: colors.textSecondary,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
        if (_isSettledHistoryExpanded)
          Container(
            margin: const EdgeInsets.only(left: 25, bottom: 4),
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: colors.border, width: 1.5)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < cyclesNewestFirst.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      indent: 12,
                      endIndent: 16,
                      color: colors.border,
                    ),
                  _buildSettledCycleRow(
                    cyclesNewestFirst[i],
                    colors,
                    isNested: true,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildBalanceSection(LedgerColors colors) {
    final friend = widget.friend;
    final (String label, Color color) = friend.hasZeroBalance
        ? ('All settled', colors.textPrimary)
        : friend.amountOwed > 0
        ? ('${friend.name} owes you', colors.positive)
        : ('You owe ${friend.name}', colors.negative);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          // Wraps the button under the balance when they don't fit side by side.
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: colors.textSecondary),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: MoneyText(
                      friend.amountOwed.abs(),
                      color: color,
                      fontSize: 24,
                    ),
                  ),
                ],
              ),
              if (!friend.hasZeroBalance)
                Tooltip(
                  message: "Settle Up",
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.surfaceSubtle,
                      foregroundColor: colors.textPrimary,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    icon: const Icon(Icons.handshake, size: 16),
                    label: const Text("SETTLE UP"),
                    onPressed: _settleUp,
                  ),
                ),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: colors.border),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);

    final allCycles = widget.friend.transactionCycles;
    final settledCycles = allCycles.where((c) => c.isSettled).toList();
    final TransactionCycle? activeCycle =
        allCycles.isNotEmpty && !allCycles.last.isSettled
        ? allCycles.last
        : null;
    final List<Transaction> activeTransactions = activeCycle == null
        ? const []
        : activeCycle.transactions.reversed.toList();
    final bool hasAnyLedgerEntries =
        activeTransactions.isNotEmpty || settledCycles.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(
          children: [
            FriendAvatar(
              friend: widget.friend,
              isDark: widget.isDark,
              radius: 14,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.friend.name,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(letterSpacing: 0),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_outlined),
            tooltip: "Share PDF",
            onPressed: _sharePdfStatement,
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
                      color: colors.negative,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Delete Friend',
                      style: TextStyle(color: colors.negative),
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
          indicatorSize: TabBarIndicatorSize.tab,
          dividerColor: colors.border,
          labelColor: colors.textPrimary,
          unselectedLabelColor: colors.textSecondary,
          labelStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.0,
          ),
          tabs: [
            Tab(text: "MONEY (${widget.friend.transactions.length})"),
            const Tab(text: "CALCULATOR"),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _buildBalanceSection(colors)),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                sliver: SliverToBoxAdapter(
                  child: SectionLabel("HISTORY", isDark: widget.isDark),
                ),
              ),
              if (!hasAnyLedgerEntries)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: "No transactions recorded yet.",
                    message: "Add the first one with the button below.",
                    isDark: widget.isDark,
                  ),
                )
              else ...[
                if (activeTransactions.isNotEmpty)
                  SliverList.builder(
                    itemCount: activeTransactions.length,
                    itemBuilder: (context, index) => _buildTransactionTile(
                      activeTransactions[index],
                      colors,
                    ),
                  ),
                if (activeTransactions.isNotEmpty && settledCycles.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Divider(
                        height: 1,
                        thickness: 1,
                        color: colors.border,
                      ),
                    ),
                  ),
                if (settledCycles.length == 1)
                  SliverToBoxAdapter(
                    child: _buildSettledCycleRow(settledCycles.first, colors),
                  )
                else if (settledCycles.length > 1)
                  SliverToBoxAdapter(
                    child: _buildSettledHistoryGroup(settledCycles, colors),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 88)),
              ],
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
          ? FloatingActionButton.extended(
              onPressed: () => _addTransaction(),
              tooltip: "Add Transaction",
              icon: const Icon(Icons.add),
              label: const Text("Add entry"),
            )
          : null,
    );
  }
}
