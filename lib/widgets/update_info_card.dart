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

/// Flat update metadata card showing a version header and key/value rows,
/// styled for Ledger's dark Nothing OS and light themes.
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

  @override
  Widget build(BuildContext context) {
    final colors = LedgerTheme.fallbackFor(isDark: isDark);
    final surfaceColor =
        isDark ? const Color(0xFF111111) : Colors.grey.shade100;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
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
                Text(
                  badgeText!.toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0,
                    fontFamily: colors.monoFontFamily,
                    color: badgeColor ?? colors.accent,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              versionValue,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                letterSpacing: -0.5,
                fontFamily: colors.monoFontFamily,
                color: colors.textPrimary,
              ),
            ),
          ),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 16),
            Divider(height: 1, thickness: 1, color: colors.border),
            for (int i = 0; i < details.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: colors.border),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      details[i].label,
                      style: TextStyle(
                        fontSize: 14,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            details[i].value,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              fontFamily: colors.monoFontFamily,
                              color: colors.textPrimary,
                            ),
                          ),
                          if (details[i].sublabel != null &&
                              details[i].sublabel!.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              details[i].sublabel!,
                              textAlign: TextAlign.end,
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
