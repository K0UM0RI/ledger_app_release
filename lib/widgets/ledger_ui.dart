import 'package:flutter/material.dart';
import '../models/friend.dart';
import '../theme/ledger_theme.dart';

/// Formats [value] as `1,234.50 MAD`. Display only: never parse this back.
String formatMad(double value, {bool signed = false}) {
  final isZero = value.abs() < 0.005;
  final digits = value
      .abs()
      .toStringAsFixed(2)
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+\.)'), (_) => ',');
  final sign = isZero ? '' : (value < 0 ? '-' : (signed ? '+' : ''));
  return '$sign$digits MAD';
}

/// Short label for how long ago [date] was, e.g. `Today` or `3 days ago`.
String formatRelativeDay(DateTime date, {DateTime? now}) {
  final today = (now ?? DateTime.now()).toLocal();
  final local = date.toLocal();
  // UTC dates avoid 23/25 hour days around daylight-saving changes.
  final days = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(local.year, local.month, local.day)).inDays;
  if (days == 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days > 1 && days < 7) return '$days days ago';
  return local.toString().substring(0, 10);
}

/// Amount text with aligned digits and a quieter currency suffix.
class MoneyText extends StatelessWidget {
  final double amount;
  final Color color;
  final double fontSize;
  final bool signed;

  const MoneyText(
    this.amount, {
    super.key,
    required this.color,
    this.fontSize = 16,
    this.signed = false,
  });

  @override
  Widget build(BuildContext context) {
    final text = formatMad(amount, signed: signed);
    final split = text.length - 4;
    return Text.rich(
      TextSpan(
        text: text.substring(0, split),
        children: [
          TextSpan(
            text: text.substring(split),
            style: TextStyle(
              fontSize: fontSize < 20 ? fontSize * 0.75 : fontSize * 0.45,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
      maxLines: 1,
      style: TextStyle(
        color: color,
        fontSize: fontSize,
        fontWeight: FontWeight.bold,
        letterSpacing: fontSize >= 28 ? -0.8 : 0,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// Small uppercase heading used above cards and lists.
class SectionLabel extends StatelessWidget {
  final String text;
  final bool isDark;

  const SectionLabel(this.text, {super.key, required this.isDark});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: LedgerTheme.fallbackFor(isDark: isDark).textSecondary,
        fontSize: 12,
        fontWeight: FontWeight.bold,
        letterSpacing: 1.6,
      ),
    );
  }
}

/// Flat bordered surface shared by every card in the app.
class LedgerCard extends StatelessWidget {
  final bool isDark;
  final Widget child;
  final Color? color;
  final double radius;

  const LedgerCard({
    super.key,
    required this.isDark,
    required this.child,
    this.color,
    this.radius = 14,
  });

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: isDark);
    return Material(
      color: color ?? colors.surfaceElevated,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: colors.border),
      ),
      child: child,
    );
  }
}

/// Centered icon and message for lists with nothing to show.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final bool isDark;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: isDark);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: colors.textSecondary),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.textSecondary, fontSize: 14),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class FriendAvatar extends StatelessWidget {
  final Friend friend;
  final bool isDark;
  final bool isSelected;
  final double radius;

  const FriendAvatar({
    super.key,
    required this.friend,
    required this.isDark,
    this.isSelected = false,
    this.radius = 18,
  });

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: isDark);
    return CircleAvatar(
      radius: radius,
      backgroundColor: isSelected ? colors.positive : colors.surfaceSubtle,
      foregroundColor: isSelected ? colors.onPositive : colors.textPrimary,
      child: isSelected
          ? Icon(Icons.check, size: radius)
          : Text(
              friend.emoji,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: radius * 0.82,
                fontWeight: FontWeight.bold,
              ),
            ),
    );
  }
}

/// Friend row shared by the home and archived lists.
class FriendTile extends StatelessWidget {
  final Friend friend;
  final bool isDark;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const FriendTile({
    super.key,
    required this.friend,
    required this.isDark,
    required this.isSelected,
    required this.onTap,
    required this.onLongPress,
  });

  String get _activityLabel {
    if (friend.transactions.isEmpty) return 'No entries yet';
    final latest = friend.transactions
        .map((t) => t.date)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    return formatRelativeDay(latest);
  }

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: isDark);
    final (Color amountColor, String direction) = friend.hasZeroBalance
        ? (colors.textSecondary, 'settled')
        : friend.amountOwed > 0
        ? (colors.positive, 'owes you')
        : (colors.negative, 'you owe');

    return Material(
      color: isSelected ? colors.selectedTile : Colors.transparent,
      child: ListTile(
        dense: true,
        visualDensity: const VisualDensity(vertical: -2),
        horizontalTitleGap: 12,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        selected: isSelected,
        leading: FriendAvatar(
          friend: friend,
          isDark: isDark,
          isSelected: isSelected,
        ),
        title: Text(
          friend.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 15,
            color: colors.textPrimary,
          ),
        ),
        subtitle: Row(
          children: [
            if (friend.isArchived) ...[
              Icon(
                Icons.archive_outlined,
                size: 14,
                color: colors.textSecondary,
              ),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                _activityLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colors.textSecondary),
              ),
            ),
          ],
        ),
        // Scale down rather than overflow on huge amounts or font sizes.
        trailing: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.42,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                MoneyText(
                  friend.amountOwed.abs(),
                  color: amountColor,
                  fontSize: 15,
                ),
                const SizedBox(height: 1),
                Text(
                  direction,
                  style: TextStyle(fontSize: 11, color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ),
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }
}

/// Two-way choice between lent (they owe me) and borrowed (I owe them).
class DirectionToggle extends StatelessWidget {
  final bool isGiving;
  final bool isDark;
  final ValueChanged<bool> onChanged;

  const DirectionToggle({
    super.key,
    required this.isGiving,
    required this.isDark,
    required this.onChanged,
  });

  Widget _option(
    LedgerColors colors, {
    required bool value,
    required String label,
    required String caption,
    required Color color,
  }) {
    final selected = isGiving == value;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: Material(
          color: selected ? color.withValues(alpha: 0.12) : colors.inputFill,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: selected ? color : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: InkWell(
            onTap: () => onChanged(value),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Column(
                children: [
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: selected ? color : colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    caption,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: isDark);
    return Row(
      children: [
        _option(
          colors,
          value: false,
          label: 'They owe me',
          caption: 'I lent (+)',
          color: colors.positive,
        ),
        const SizedBox(width: 8),
        _option(
          colors,
          value: true,
          label: 'I owe them',
          caption: 'I borrowed (-)',
          color: colors.negative,
        ),
      ],
    );
  }
}
