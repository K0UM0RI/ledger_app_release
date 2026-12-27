import 'package:flutter/material.dart';
import '../models/friend.dart';
import '../theme/ledger_theme.dart';
import '../widgets/ledger_ui.dart';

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
                title: Text('${_selectedIds.length} selected'),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 16,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.autoArchiveZeroBalance
                          ? "Friends with 0.00 MAD balance are archived automatically"
                          : "Hold on a friend to unarchive",
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: archived.isEmpty
                  ? EmptyState(
                      icon: Icons.archive_outlined,
                      title: "No archived friends",
                      isDark: widget.isDark,
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 16),
                      itemCount: archived.length,
                      itemBuilder: (context, index) {
                        final friend = archived[index];
                        return FriendTile(
                          key: ValueKey(friend.id),
                          friend: friend,
                          isDark: widget.isDark,
                          isSelected: _selectedIds.contains(friend.id),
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
