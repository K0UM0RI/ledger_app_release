import 'package:flutter/material.dart';
import '../theme/ledger_theme.dart';

class UpdateDetailTileData {
  final String label;
  final String value;
  final String? sublabel;

  const UpdateDetailTileData({
    required this.label,
    required this.value,
    this.sublabel,
  });
}

/// Version and release details as plain key/value rows split by dividers.
class UpdateInfoCard extends StatelessWidget {
  final bool isDark;
  final String versionLabel;
  final String versionValue;
  final String? badgeText;
  final Color? badgeColor;
  final List<UpdateDetailTileData> details;

  const UpdateInfoCard({
    super.key,
    required this.isDark,
    required this.versionLabel,
    required this.versionValue,
    this.badgeText,
    this.badgeColor,
    required this.details,
  });

  Widget _row(LedgerColors colors, String label, List<Widget> value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 14, color: colors.textSecondary),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: value,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: isDark);
    final valueStyle = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: colors.textPrimary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final badge = badgeText ?? '';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _row(colors, versionLabel, [
          if (badge.isNotEmpty)
            Text(
              badge.toUpperCase(),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.6,
                color: badgeColor ?? colors.accent,
              ),
            ),
          Text(versionValue, style: valueStyle),
        ]),
        for (final detail in details) ...[
          Divider(height: 1, thickness: 1, color: colors.border),
          _row(colors, detail.label, [
            if ((detail.sublabel ?? '').isNotEmpty)
              Text(
                detail.sublabel!,
                style: TextStyle(fontSize: 12, color: colors.textSecondary),
              ),
            Text(detail.value, textAlign: TextAlign.end, style: valueStyle),
          ]),
        ],
      ],
    );
  }
}
