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

/// Bento-style update metadata card inspired by `mulic`'s `UpdateInfo.kt`
/// (large outer corners, tight inner corners, bold monospace values), adapted
/// to Ledger's dark Nothing OS and light themes.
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

  static const double _outerRadius = 24;
  static const double _innerRadius = 4;
  static const double _gap = 3;

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: isDark);
    final topTileColor =
        isDark ? const Color(0xFF1A1213) : const Color(0xFFFBE9EA);
    final topBorderColor =
        colors.accent.withValues(alpha: isDark ? 0.32 : 0.22);
    final detailTileColor =
        isDark ? const Color(0xFF141414) : Colors.grey.shade100;
    final detailBorderColor = colors.border;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _BentoTile(
          backgroundColor: topTileColor,
          borderColor: topBorderColor,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(_outerRadius),
            bottom: Radius.circular(_innerRadius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    versionLabel.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.6,
                      color: colors.textSecondary,
                    ),
                  ),
                  if (badgeText != null && badgeText!.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: (badgeColor ?? colors.accent)
                            .withValues(alpha: isDark ? 0.22 : 0.14),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: (badgeColor ?? colors.accent)
                              .withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        badgeText!.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.0,
                          color: badgeColor ?? colors.accent,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  versionValue,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    fontFamily: colors.monoFontFamily,
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (details.isNotEmpty) ...[
          const SizedBox(height: _gap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = 0; i < details.length; i++) ...[
                  if (i > 0) const SizedBox(width: _gap),
                  Expanded(
                    child: _BentoTile(
                      backgroundColor: detailTileColor,
                      borderColor: detailBorderColor,
                      borderRadius: BorderRadius.only(
                        topLeft: const Radius.circular(_innerRadius),
                        topRight: const Radius.circular(_innerRadius),
                        bottomLeft: Radius.circular(
                          i == 0 ? _outerRadius : _innerRadius,
                        ),
                        bottomRight: Radius.circular(
                          i == details.length - 1 ? _outerRadius : _innerRadius,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            details[i].label.toUpperCase(),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.5,
                              color: colors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              details[i].value,
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.bold,
                                fontFamily: colors.monoFontFamily,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                          if (details[i].sublabel != null &&
                              details[i].sublabel!.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              details[i].sublabel!,
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _BentoTile extends StatelessWidget {
  final Color backgroundColor;
  final Color borderColor;
  final BorderRadius borderRadius;
  final Widget child;

  const _BentoTile({
    required this.backgroundColor,
    required this.borderColor,
    required this.borderRadius,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: borderRadius,
        border: Border.all(color: borderColor, width: 1),
      ),
      child: child,
    );
  }
}
