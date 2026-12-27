import 'dart:async';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../models/friend.dart';
import '../services/drive_sync_service.dart';
import '../services/storage_service.dart';
import '../services/update_service.dart';
import '../theme/ledger_theme.dart';
import '../widgets/add_friend_dialog.dart';
import '../widgets/ledger_ui.dart';
import 'archived_friends_screen.dart';
import 'friend_details_screen.dart';
import 'settings_screen.dart';

export 'archived_friends_screen.dart';

class LedgerHome extends StatefulWidget {
  final bool isDark;
  final Function(bool) onThemeChanged;
  final List<Friend>? initialFriends;
  final bool initialAutoArchive;
  final DriveSyncService? syncService;
  final SettingsStorage? settingsStorage;
  final UpdateService? updateService;

  const LedgerHome({
    super.key,
    required this.isDark,
    required this.onThemeChanged,
    this.initialFriends,
    this.initialAutoArchive = true,
    this.syncService,
    this.settingsStorage,
    this.updateService,
  });

  @override
  State<LedgerHome> createState() => _LedgerHomeState();
}

class _LedgerHomeState extends State<LedgerHome> with WidgetsBindingObserver {
  List<Friend> _friends = [];
  List<Friend> _filteredFriends = [];
  final FriendStorage _storage = FriendStorage();
  late final SettingsStorage _settingsStorage =
      widget.settingsStorage ?? SettingsStorage();
  late final UpdateService _updateService =
      widget.updateService ?? UpdateService();
  late final DriveSyncService _syncService;
  late final bool _ownsSyncService;
  bool _isLoading = true;
  bool _autoArchiveZeroBalance = true;
  bool _autoCheckUpdates = false;
  String? _availableUpdateVersion;
  bool _isCheckingUpdateBadge = false;
  String _searchQuery = '';
  String _filterMode = 'All'; // 'All', 'They Owe Me', 'I Owe'
  String _sortMode = 'Name'; // 'Name', 'Amount', 'Date'
  final Set<String> _selectedFriendIds = {};
  Timer? _pendingDeleteTimer;
  Friend? _pendingDeleteFriend;

  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.syncService != null) {
      _syncService = widget.syncService!;
      _ownsSyncService = false;
    } else {
      _syncService = DriveSyncService.production(
        friendStorage: _storage,
        settingsStorage: _settingsStorage,
      );
      _ownsSyncService = true;
    }
    _syncService.addListener(_onSyncStateChanged);
    _syncService.onLocalDataUpdated = _handleRemoteDataUpdated;
    _loadFromDisk();
    if (_ownsSyncService && widget.initialFriends == null) {
      _syncService.initialize();
    }
  }

  @override
  void dispose() {
    _commitPendingDelete();
    WidgetsBinding.instance.removeObserver(this);
    _syncService.removeListener(_onSyncStateChanged);
    if (_syncService.onLocalDataUpdated == _handleRemoteDataUpdated) {
      _syncService.onLocalDataUpdated = null;
    }
    if (_ownsSyncService) {
      _syncService.dispose();
    }
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_commitPendingDelete());
      return;
    }
    if (state == AppLifecycleState.resumed) {
      if (widget.initialFriends == null &&
          _syncService.isConnected &&
          _syncService.autoSyncEnabled) {
        _syncService.syncNow(isAutomatic: true);
      }
      if (_autoCheckUpdates) {
        unawaited(_refreshUpdateNotification(allowNetworkCheck: true));
      }
    }
  }

  void _onSyncStateChanged() {
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _handleRemoteDataUpdated() async {
    if (!mounted || widget.initialFriends != null) return;
    if (_pendingDeleteFriend != null) {
      await _commitPendingDelete();
      if (!mounted) return;
    }
    _loadFromDisk();
  }

  void _loadFromDisk() async {
    if (widget.initialFriends != null) {
      final loadedFriends = List<Friend>.from(widget.initialFriends!);
      _autoArchiveZeroBalance = widget.initialAutoArchive;
      _applyAutoArchiveToAll(loadedFriends);
      final filtered = _applyFiltersAndSort(loadedFriends);
      setState(() {
        _friends = loadedFriends;
        _filteredFriends = filtered;
        _isLoading = false;
      });
      if (widget.settingsStorage != null) {
        unawaited(_refreshUpdateNotification(allowNetworkCheck: true));
      }
      return;
    }

    final loadedFriends = await _storage.readFile();
    final autoArchive = await _settingsStorage.readAutoArchiveZeroBalance();
    if (!mounted) return;

    _autoArchiveZeroBalance = autoArchive;
    final bool changed = _applyAutoArchiveToAll(loadedFriends);
    if (changed) {
      await _storage.writeToFile(loadedFriends);
    }

    final filtered = _applyFiltersAndSort(loadedFriends);

    setState(() {
      _friends = loadedFriends;
      _filteredFriends = filtered;
      _isLoading = false;
    });
    unawaited(_refreshUpdateNotification(allowNetworkCheck: true));
  }

  Future<void> _refreshUpdateNotification({
    required bool allowNetworkCheck,
  }) async {
    final enabled = await _settingsStorage.readAutoCheckUpdates();
    if (!mounted) return;
    if (!enabled) {
      if (_autoCheckUpdates || _availableUpdateVersion != null) {
        setState(() {
          _autoCheckUpdates = false;
          _availableUpdateVersion = null;
        });
      }
      return;
    }

    String? cached = await _settingsStorage.readAvailableUpdateVersion();
    if (cached != null) {
      try {
        final pkg = await PackageInfo.fromPlatform();
        final currentBuild = int.tryParse(pkg.buildNumber) ?? 0;
        if (!UpdateService.isNewerVersion(
          remoteVersion: cached,
          remoteBuild: 0,
          localVersion: pkg.version,
          localBuild: currentBuild,
        )) {
          cached = null;
          await _settingsStorage.writeAvailableUpdateVersion(null);
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _autoCheckUpdates = true;
      _availableUpdateVersion = cached;
    });

    if (!allowNetworkCheck || _isCheckingUpdateBadge) return;
    final lastCheck = await _settingsStorage.readLastUpdateCheckAt();
    if (lastCheck != null &&
        DateTime.now().difference(lastCheck) < const Duration(hours: 6)) {
      return;
    }

    _isCheckingUpdateBadge = true;
    try {
      final latest = await _updateService.checkForAvailableVersion();
      if (mounted && _autoCheckUpdates) {
        setState(() {
          _availableUpdateVersion = latest;
        });
      }
      await _settingsStorage.writeLastUpdateCheckAt(DateTime.now());
      await _settingsStorage.writeAvailableUpdateVersion(latest);
    } finally {
      _isCheckingUpdateBadge = false;
    }
  }

  bool _applyAutoArchiveToAll(List<Friend> friendsList) {
    if (!_autoArchiveZeroBalance) return false;
    bool changed = false;
    for (final friend in friendsList) {
      if (friend.hasZeroBalance &&
          !friend.isArchived &&
          !friend.isManuallyUnarchived) {
        friend.isArchived = true;
        changed = true;
      }
    }
    return changed;
  }

  bool _syncAutoArchiveForFriend(Friend friend) {
    bool changed = false;
    if (friend.hasZeroBalance) {
      if (_autoArchiveZeroBalance &&
          !friend.isManuallyUnarchived &&
          !friend.isArchived) {
        friend.isArchived = true;
        changed = true;
      }
    } else {
      if (friend.isManuallyUnarchived) {
        friend.isManuallyUnarchived = false;
        changed = true;
      }
      if (friend.isArchived) {
        friend.isArchived = false;
        changed = true;
      }
    }
    return changed;
  }

  Future<void> _saveToDisk({
    String? deletedFriendId,
    bool autoArchiveChanged = false,
  }) async {
    final snapshot = List<Friend>.from(_friends);
    setState(() {
      _filteredFriends = _applyFiltersAndSort(_friends);
    });
    if (_pendingDeleteFriend != null) {
      await _commitPendingDelete(skipWrite: true);
    }
    await _storage.writeToFile(snapshot);
    if (widget.initialFriends == null) {
      await _syncService.recordLocalChange(
        deletedFriendId: deletedFriendId,
        autoArchiveChanged: autoArchiveChanged,
      );
    }
  }

  List<Friend> _applyFiltersAndSort(List<Friend> source) {
    final bool isSearching = _searchQuery.trim().isNotEmpty;
    List<Friend> filtered = source.where((friend) {
      if (!isSearching && friend.isArchived) {
        return false;
      }
      if (isSearching &&
          !friend.name.toLowerCase().contains(
            _searchQuery.trim().toLowerCase(),
          )) {
        return false;
      }
      if (_filterMode == 'They Owe Me' &&
          (friend.hasZeroBalance || friend.amountOwed < 0)) {
        return false;
      }
      if (_filterMode == 'I Owe' &&
          (friend.hasZeroBalance || friend.amountOwed > 0)) {
        return false;
      }
      return true;
    }).toList();

    if (_sortMode == 'Name') {
      filtered.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    } else if (_sortMode == 'Amount') {
      filtered.sort((a, b) => b.amountOwed.compareTo(a.amountOwed));
    } else if (_sortMode == 'Date') {
      DateTime lastDate(Friend friend) {
        if (friend.transactions.isEmpty) {
          return DateTime.fromMillisecondsSinceEpoch(0);
        }
        return friend.transactions
            .map((t) => t.date)
            .reduce((a, b) => a.isAfter(b) ? a : b);
      }

      filtered.sort((a, b) => lastDate(b).compareTo(lastDate(a)));
    }

    return filtered;
  }

  void _handleAddNewFriend(
    String name,
    String amountStr,
    String reason,
    bool isNegative,
  ) {
    if (name.isEmpty) return;

    if (_friends.any((f) => f.name.toLowerCase() == name.toLowerCase())) {
      return;
    }

    final bool hasInitialTx = amountStr.isNotEmpty || reason.isNotEmpty;
    double amount = 0.0;
    if (hasInitialTx) {
      amount = double.tryParse(amountStr) ?? 0.0;
      if (isNegative) {
        amount = -amount;
      }
    }

    final newFriend = Friend(
      id: Friend.generateId(),
      name: name,
      emoji: name.isNotEmpty ? name[0].toUpperCase() : '👤',
      initialTransaction: amount,
      initialReason: hasInitialTx ? (reason.isEmpty ? "Initial" : reason) : '',
      isArchived: _autoArchiveZeroBalance && (amount.abs() < 0.005),
    );

    setState(() {
      _friends.add(newFriend);
    });
    _saveToDisk();
    Navigator.of(context).pop();
    _handleFriendClick(newFriend);
  }

  void _handleSettingsClick() async {
    _clearSelection();
    final bool? shouldReload = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => SettingsPage(
          storage: _storage,
          isDark: widget.isDark,
          onThemeChanged: widget.onThemeChanged,
          syncService: _syncService,
          settingsStorage: _settingsStorage,
          updateService: _updateService,
        ),
      ),
    );

    if (shouldReload == true) {
      setState(() {
        _isLoading = true;
      });
      _loadFromDisk();
    } else if (mounted) {
      unawaited(_refreshUpdateNotification(allowNetworkCheck: false));
    }
  }

  void _handleArchiveClick() async {
    _clearSelection();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ArchivedFriendsPage(
          friends: _friends,
          isDark: widget.isDark,
          autoArchiveZeroBalance: _autoArchiveZeroBalance,
          onOpenFriend: (friend) => _openFriendDetails(friend),
          onChanged: () {
            _saveToDisk();
          },
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      _filteredFriends = _applyFiltersAndSort(_friends);
    });
  }

  Future<void> _commitPendingDelete({bool skipWrite = false}) async {
    _pendingDeleteTimer?.cancel();
    _pendingDeleteTimer = null;
    final friend = _pendingDeleteFriend;
    _pendingDeleteFriend = null;
    if (friend == null) return;
    if (!skipWrite) {
      await _storage.writeToFile(List<Friend>.from(_friends));
    }
    if (widget.initialFriends == null) {
      await _syncService.recordLocalChange(deletedFriendId: friend.id);
    }
  }

  Future<void> _openFriendDetails(Friend friend) async {
    bool deleted = false;
    final int deletedIndex = _friends.indexOf(friend);
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FriendDetailsPage(
          friend: friend,
          isDark: widget.isDark,
          onSave: () {
            _syncAutoArchiveForFriend(friend);
            _saveToDisk();
          },
          onDelete: () {
            deleted = true;
            unawaited(_commitPendingDelete());
            setState(() {
              _friends.remove(friend);
              _selectedFriendIds.remove(friend.id);
              _filteredFriends = _applyFiltersAndSort(_friends);
            });
            _pendingDeleteFriend = friend;
            _pendingDeleteTimer = Timer(
              const Duration(seconds: 5),
              () => unawaited(_commitPendingDelete()),
            );
          },
        ),
      ),
    );
    if (!mounted) return;
    if (deleted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text('Deleted ${friend.name}'),
          action: SnackBarAction(
            label: 'UNDO',
            onPressed: () {
              _pendingDeleteTimer?.cancel();
              _pendingDeleteTimer = null;
              if (_pendingDeleteFriend?.id == friend.id) {
                _pendingDeleteFriend = null;
              }
              if (!mounted) return;
              setState(() {
                if (!_friends.any((f) => f.id == friend.id)) {
                  final insertAt = deletedIndex < 0
                      ? _friends.length
                      : deletedIndex.clamp(0, _friends.length);
                  _friends.insert(insertAt, friend);
                }
                _filteredFriends = _applyFiltersAndSort(_friends);
              });
            },
          ),
        ),
      );
      return;
    }
    if (_syncAutoArchiveForFriend(friend)) {
      _saveToDisk();
    } else {
      setState(() {
        _filteredFriends = _applyFiltersAndSort(_friends);
      });
    }
  }

  void _handleFriendClick(Friend friend) {
    if (_selectedFriendIds.isNotEmpty) {
      _toggleSelection(friend);
      return;
    }
    _openFriendDetails(friend);
  }

  void _toggleSelection(Friend friend) {
    setState(() {
      if (_selectedFriendIds.contains(friend.id)) {
        _selectedFriendIds.remove(friend.id);
      } else {
        _selectedFriendIds.add(friend.id);
      }
    });
  }

  void _clearSelection() {
    if (_selectedFriendIds.isEmpty) return;
    setState(() {
      _selectedFriendIds.clear();
    });
  }

  void _archiveOrUnarchiveSelected() {
    if (_selectedFriendIds.isEmpty) return;

    final selectedFriends = _friends
        .where((f) => _selectedFriendIds.contains(f.id))
        .toList();
    if (selectedFriends.isEmpty) return;

    final bool allAlreadyArchived = selectedFriends.every((f) => f.isArchived);
    final bool targetArchiveState = !allAlreadyArchived;

    final Map<String, bool> previousArchiveState = {
      for (final f in selectedFriends) f.id: f.isArchived,
    };
    final Map<String, bool> previousManualState = {
      for (final f in selectedFriends) f.id: f.isManuallyUnarchived,
    };

    setState(() {
      for (final f in selectedFriends) {
        if (!targetArchiveState && f.hasZeroBalance) {
          f.setArchiveState(archived: false, manuallyUnarchived: true);
        } else if (targetArchiveState) {
          f.setArchiveState(archived: true, manuallyUnarchived: false);
        } else {
          f.setArchiveState(
            archived: targetArchiveState,
            manuallyUnarchived: f.isManuallyUnarchived,
          );
        }
      }
      _selectedFriendIds.clear();
    });
    _saveToDisk();

    final count = selectedFriends.length;
    final label = targetArchiveState
        ? (count == 1 ? 'Friend archived' : '$count friends archived')
        : (count == 1 ? 'Friend unarchived' : '$count friends unarchived');

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(label),
        action: SnackBarAction(
          label: 'UNDO',
          onPressed: () {
            setState(() {
              for (final f in selectedFriends) {
                f.setArchiveState(
                  archived: previousArchiveState[f.id] ?? false,
                  manuallyUnarchived: previousManualState[f.id] ?? false,
                );
              }
            });
            _saveToDisk();
          },
        ),
      ),
    );
  }

  void _showAddFriendDialog() {
    _clearSelection();
    showDialog(
      context: context,
      builder: (context) => AddFriendDialog(
        isDark: widget.isDark,
        existingNames: _friends.map((f) => f.name).toList(),
        onAdd: _handleAddNewFriend,
      ),
    );
  }

  Widget _renderFriendRow(Friend friend) {
    return FriendTile(
      key: ValueKey(friend.id),
      friend: friend,
      isDark: widget.isDark,
      isSelected: _selectedFriendIds.contains(friend.id),
      onTap: () => _handleFriendClick(friend),
      onLongPress: () => _toggleSelection(friend),
    );
  }

  Widget _buildCloudStatusButton() {
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
    final status = _syncService.status;
    final IconData icon;
    final Color color;
    final String tooltip;

    switch (status) {
      case DriveSyncStatus.disconnected:
        icon = Icons.cloud_off_outlined;
        color = colors.textSecondary;
        tooltip = 'Cloud sync off — tap to set up';
      case DriveSyncStatus.syncing:
        icon = Icons.cloud_sync_outlined;
        color = colors.negative;
        tooltip = 'Syncing with Google Drive...';
      case DriveSyncStatus.synced:
        icon = Icons.cloud_done_outlined;
        color = colors.positive;
        tooltip = 'Synced with Google Drive — tap to sync now';
      case DriveSyncStatus.pendingOffline:
        icon = Icons.cloud_upload_outlined;
        color = colors.warning;
        tooltip = 'Changes waiting to sync — tap to retry';
      case DriveSyncStatus.error:
        icon = Icons.cloud_off;
        color = colors.negative;
        tooltip = 'Sync issue — tap to open Settings';
    }

    return IconButton(
      key: const Key('home_cloud_status_button'),
      icon: status == DriveSyncStatus.syncing
          ? SizedBox(
              width: 20,
              height: 20,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: color,
                    ),
                  ),
                  Icon(icon, size: 12, color: color),
                ],
              ),
            )
          : Icon(icon, size: 22, color: color),
      tooltip: tooltip,
      onPressed: () async {
        if (status == DriveSyncStatus.disconnected ||
            status == DriveSyncStatus.error ||
            status == DriveSyncStatus.syncing) {
          _handleSettingsClick();
          return;
        }
        await _syncService.syncNow();
        if (!mounted) return;
        final updatedStatus = _syncService.status;
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        if (updatedStatus == DriveSyncStatus.synced) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Synced with Google Drive'),
              duration: Duration(seconds: 2),
            ),
          );
        } else if (updatedStatus == DriveSyncStatus.pendingOffline) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Offline — changes will sync when back online'),
              duration: Duration(seconds: 2),
            ),
          );
        } else if (updatedStatus == DriveSyncStatus.error) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                _syncService.lastErrorMessage ?? 'Cloud sync failed',
              ),
              backgroundColor: LedgerColors.nothingRed,
            ),
          );
        }
      },
    );
  }

  PreferredSizeWidget _buildAppBar(int archivedCount) {
    if (_selectedFriendIds.isNotEmpty) {
      final selectedFriends = _friends
          .where((f) => _selectedFriendIds.contains(f.id))
          .toList();
      final bool allSelectedArchived =
          selectedFriends.isNotEmpty &&
          selectedFriends.every((f) => f.isArchived);

      return AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Clear selection',
          onPressed: _clearSelection,
        ),
        title: Text('${_selectedFriendIds.length} selected'),
        centerTitle: false,
        actions: [
          IconButton(
            icon: Icon(
              allSelectedArchived
                  ? Icons.unarchive_outlined
                  : Icons.archive_outlined,
            ),
            tooltip: allSelectedArchived ? 'Unarchive' : 'Archive',
            onPressed: _archiveOrUnarchiveSelected,
          ),
        ],
      );
    }

    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
    return AppBar(
      title: const Text("LEDGER"),
      actions: [
        _buildCloudStatusButton(),
        IconButton(
          icon: Badge(
            key: const Key('home_archive_badge'),
            isLabelVisible: archivedCount > 0,
            backgroundColor: colors.surfaceSubtle,
            textColor: colors.textPrimary,
            label: Text(
              '$archivedCount',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Icon(Icons.archive_outlined),
          ),
          tooltip: 'Archived',
          onPressed: _handleArchiveClick,
        ),
        IconButton(
          icon: Badge(
            key: const Key('home_settings_update_badge'),
            isLabelVisible:
                _autoCheckUpdates && _availableUpdateVersion != null,
            backgroundColor: LedgerColors.nothingRed,
            smallSize: 8,
            child: const Icon(Icons.settings_outlined),
          ),
          tooltip: 'Settings',
          onPressed: _handleSettingsClick,
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: LedgerColors.nothingRed),
        ),
      );
    }

    final double totalOwedToMe = _friends
        .where((f) => !f.isArchived && f.amountOwed > 0)
        .fold(0.0, (sum, f) => sum + f.amountOwed);
    final double totalIOwe = _friends
        .where((f) => !f.isArchived && f.amountOwed < 0)
        .fold(0.0, (sum, f) => sum + f.amountOwed.abs());
    final int archivedCount = _friends.where((f) => f.isArchived).length;

    return PopScope(
      canPop: _selectedFriendIds.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selectedFriendIds.isNotEmpty) {
          _clearSelection();
        }
      },
      child: Scaffold(
        appBar: _buildAppBar(archivedCount),
        body: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              sliver: SliverList.list(
                children: [
                  _BalanceSummary(
                    owedToMe: totalOwedToMe,
                    iOwe: totalIOwe,
                    isDark: widget.isDark,
                  ),
                  const SizedBox(height: 12),
                  _buildSearchField(),
                  const SizedBox(height: 4),
                  _buildFilterBar(),
                ],
              ),
            ),
            if (_filteredFriends.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _buildEmptyState(archivedCount),
              )
            else
              SliverPadding(
                // Keeps the last row clear of the floating action button.
                padding: const EdgeInsets.only(bottom: 88),
                sliver: SliverList.builder(
                  itemCount: _filteredFriends.length,
                  itemBuilder: (context, index) =>
                      _renderFriendRow(_filteredFriends[index]),
                ),
              ),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: _showAddFriendDialog,
          tooltip: 'Add friend',
          child: const Icon(Icons.add),
        ),
      ),
    );
  }

  Widget _buildSearchField() {
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
    return TextField(
      controller: _searchController,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search friends...',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: _searchQuery.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.clear),
                tooltip: 'Clear search',
                onPressed: () {
                  _searchController.clear();
                  setState(() {
                    _searchQuery = '';
                    _filteredFriends = _applyFiltersAndSort(_friends);
                  });
                },
              )
            : null,
        filled: true,
        fillColor: colors.surfaceElevated,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 10),
      ),
      onChanged: (value) {
        setState(() {
          _searchQuery = value;
          _filteredFriends = _applyFiltersAndSort(_friends);
        });
      },
    );
  }

  Widget _buildFilterBar() {
    final colors = LedgerTheme.fallbackFor(isDark: widget.isDark);
    const filters = {
      'All': 'All',
      'They Owe Me': 'They owe me',
      'I Owe': 'I owe',
    };

    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final MapEntry(key: mode, value: label) in filters.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: _filterMode == mode,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                      shape: const StadiumBorder(),
                      side: BorderSide(color: colors.border),
                      backgroundColor: colors.surfaceElevated,
                      selectedColor: colors.textPrimary,
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _filterMode == mode
                            ? colors.surface
                            : colors.textPrimary,
                      ),
                      onSelected: (_) {
                        setState(() {
                          _filterMode = mode;
                          _filteredFriends = _applyFiltersAndSort(_friends);
                        });
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
        PopupMenuButton<String>(
          tooltip: 'Sort',
          initialValue: _sortMode,
          onSelected: (value) {
            setState(() {
              _sortMode = value;
              _filteredFriends = _applyFiltersAndSort(_friends);
            });
          },
          itemBuilder: (context) => const [
            PopupMenuItem(value: 'Name', child: Text('Sort by Name')),
            PopupMenuItem(value: 'Amount', child: Text('Sort by Amount')),
            PopupMenuItem(value: 'Date', child: Text('Sort by Date')),
          ],
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.sort, size: 18, color: colors.textSecondary),
                const SizedBox(width: 6),
                Text(
                  _sortMode,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState(int archivedCount) {
    if (_searchQuery.isNotEmpty || _filterMode != 'All') {
      return EmptyState(
        icon: Icons.search_off,
        title: 'No friends match your filters',
        isDark: widget.isDark,
      );
    }
    if (archivedCount > 0) {
      return EmptyState(
        icon: Icons.done_all,
        title: 'All friends are archived',
        message: 'Everyone is settled or tucked away in the archive.',
        isDark: widget.isDark,
      );
    }
    return EmptyState(
      icon: Icons.people_outline,
      title: 'No friends yet',
      message: 'Tap + to add someone and record who owes what.',
      isDark: widget.isDark,
    );
  }
}

/// Compact totals row: what friends owe, what I owe, and the difference.
class _BalanceSummary extends StatelessWidget {
  final double owedToMe;
  final double iOwe;
  final bool isDark;

  const _BalanceSummary({
    required this.owedToMe,
    required this.iOwe,
    required this.isDark,
  });

  Widget _total(LedgerColors colors, String label, double amount, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: MoneyText(amount, color: color, fontSize: 16),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: isDark);
    final net = owedToMe - iOwe;

    return Row(
      children: [
        _total(colors, 'They Owe', owedToMe, colors.positive),
        const SizedBox(width: 8),
        _total(colors, 'I Owe', iOwe, colors.negative),
        const SizedBox(width: 8),
        _total(
          colors,
          'Net',
          net,
          net < -0.005 ? colors.negative : colors.positive,
        ),
      ],
    );
  }
}
