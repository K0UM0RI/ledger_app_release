import 'package:flutter/material.dart';
import '../models/friend.dart';
import '../theme/ledger_theme.dart';

class ArchivedFriendsPage extends StatefulWidget {
  final List<Friend> friends;
  final bool isDark;
  final bool autoArchiveZeroBalance;
  final Future<void> Function(Friend) onOpenFriend;
  final VoidCallback onChanged;

  const ArchivedFriendsPage({
    super.key,
    required this.friends,
    required this.isDark,
    required this.autoArchiveZeroBalance,
    required this.onOpenFriend,
    required this.onChanged,
  });

  @override
  State<ArchivedFriendsPage> createState() => _ArchivedFriendsPageState();
}

class _ArchivedFriendsPageState extends State<ArchivedFriendsPage> {
  final Set<String> _selectedIds = {};

  List<Friend> get _archivedFriends {
    final list = widget.friends.where((f) => f.isArchived).toList();
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  void _toggleSelection(Friend friend) {
    setState(() {
      if (_selectedIds.contains(friend.id)) {
        _selectedIds.remove(friend.id);
      } else {
        _selectedIds.add(friend.id);
      }
    });
  }

  void _clearSelection() {
    if (_selectedIds.isEmpty) return;
    setState(() {
      _selectedIds.clear();
    });
  }

  void _unarchiveSelected() {
    if (_selectedIds.isEmpty) return;
    final selected = widget.friends
        .where((f) => _selectedIds.contains(f.id))
        .toList();
    if (selected.isEmpty) return;

    setState(() {
      for (final f in selected) {
        f.setArchiveState(
          archived: false,
          manuallyUnarchived: f.hasZeroBalance ? true : f.isManuallyUnarchived,
        );
      }
      _selectedIds.clear();
    });
    widget.onChanged();

    final count = selected.length;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count == 1 ? 'Friend unarchived' : '$count friends unarchived',
        ),
        action: SnackBarAction(
          label: 'UNDO',
          textColor: LedgerColors.nothingRed,
          onPressed: () {
            setState(() {
              for (final f in selected) {
                f.setArchiveState(archived: true, manuallyUnarchived: false);
              }
            });
            widget.onChanged();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
    final archived = _archivedFriends;

    return PopScope(
      canPop: _selectedIds.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectedIds.isNotEmpty) {
          _clearSelection();
        }
      },
      child: Scaffold(
        appBar: _selectedIds.isNotEmpty
            ? AppBar(
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: 'Clear selection',
                  onPressed: _clearSelection,
                ),
                title: Text('${_selectedIds.length}'),
                centerTitle: false,
                actions: [
                  IconButton(
                    icon: const Icon(Icons.unarchive_outlined),
                    tooltip: 'Unarchive',
                    onPressed: _unarchiveSelected,
                  ),
                ],
              )
            : AppBar(title: const Text("ARCHIVED")),
        body: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: widget.isDark ? const Color(0xFF141414) : Colors.grey[200],
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.archive_outlined,
                    size: 16,
                    color: widget.isDark ? Colors.grey[400] : Colors.grey[700],
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      widget.autoArchiveZeroBalance
                          ? "Friends with 0.00 MAD balance are archived automatically"
                          : "Hold on a friend to unarchive",
                      style: TextStyle(
                        fontSize: 12,
                        color: widget.isDark
                            ? Colors.grey[400]
                            : Colors.grey[700],
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: archived.isEmpty
                  ? const Center(
                      child: Text(
                        "No archived friends",
                        style: TextStyle(color: Colors.grey, fontSize: 16),
                      ),
                    )
                  : ListView.builder(
                      itemCount: archived.length,
                      itemBuilder: (context, index) {
                        final friend = archived[index];
                        final isSelected = _selectedIds.contains(friend.id);
                        final selectedTileColor =
                            isSelected ? colors.selectedTile : null;

                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 8,
                          ),
                          selected: isSelected,
                          selectedTileColor: selectedTileColor,
                          tileColor: selectedTileColor,
                          leading: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              CircleAvatar(
                                backgroundColor:
                                    widget.isDark ? Colors.white : Colors.blue,
                                foregroundColor: widget.isDark
                                    ? Colors.black
                                    : Colors.white,
                                child: Text(
                                  friend.emoji,
                                  style: const TextStyle(fontSize: 24),
                                ),
                              ),
                              if (isSelected)
                                Positioned(
                                  right: -2,
                                  bottom: -2,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: colors.positive,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: colors.surface,
                                        width: 2,
                                      ),
                                    ),
                                    padding: const EdgeInsets.all(2),
                                    child: const Icon(
                                      Icons.check,
                                      size: 12,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          title: Text(
                            friend.name,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                              color: colors.textPrimary,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                "${friend.amountOwed.toStringAsFixed(2)} MAD",
                                style: TextStyle(
                                  color: friend.amountOwed >= 0
                                      ? colors.positive
                                      : colors.negative,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                  fontFamily: colors.monoFontFamily,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.archive_outlined,
                                size: 20,
                                color: widget.isDark
                                    ? Colors.grey[400]
                                    : Colors.grey[600],
                              ),
                            ],
                          ),
                          onTap: () async {
                            if (_selectedIds.isNotEmpty) {
                              _toggleSelection(friend);
                              return;
                            }
                            await widget.onOpenFriend(friend);
                            if (mounted) {
                              setState(() {});
                            }
                          },
                          onLongPress: () => _toggleSelection(friend),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
