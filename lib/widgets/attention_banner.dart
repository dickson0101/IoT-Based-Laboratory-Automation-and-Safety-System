import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../theme/app_theme.dart';

/// The top slot of the dashboard, sized to whatever is actually wrong.
///
/// When something needs a person it is a full banner carrying the severity, the
/// reading that tripped it, and the action that clears it. When nothing does,
/// it is a single quiet line — so the calm state stays calm instead of showing
/// an empty card.
class AttentionBanner extends StatelessWidget {
  const AttentionBanner({
    super.key,
    required this.alert,
    required this.onAcknowledge,
    required this.onDetails,
    this.detailsLabel = 'Details',
  });

  final AlertItem alert;

  /// Null when the signed-in account may not take ownership of an alert, in
  /// which case the button is left out rather than shown broken.
  final VoidCallback? onAcknowledge;

  final VoidCallback onDetails;
  final String detailsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = alert.level.color(context);
    final isDark = theme.brightness == Brightness.dark;

    // A wash of the severity hue, deep enough in dark mode to read as its own
    // surface rather than a tint on the card.
    final wash = Color.alphaBlend(
      color.withValues(alpha: isDark ? 0.13 : 0.09),
      theme.colorScheme.surface,
    );

    return Container(
      decoration: BoxDecoration(
        color: wash,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        border: Border(left: BorderSide(color: color, width: 3)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  alert.level.label.toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                    color: color,
                  ),
                ),
                const Spacer(),
                Text(
                  alert.timestamp,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppTheme.muted(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(alert.title, style: theme.textTheme.titleSmall),
            const SizedBox(height: 3),
            Text(
              alert.reading,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppTheme.muted(context),
              ),
            ),
            const SizedBox(height: 12),
            // Wrap so both actions stay reachable at large text sizes.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onAcknowledge != null)
                  _BannerButton(
                    label: 'Acknowledge',
                    onPressed: onAcknowledge!,
                    background: color,
                    foreground: isDark
                        ? Color.alphaBlend(
                            color.withValues(alpha: 0.18),
                            const Color(0xFF0D0F12),
                          )
                        : Colors.white,
                  ),
                _BannerButton(
                  label: detailsLabel,
                  onPressed: onDetails,
                  background: Color.alphaBlend(
                    color.withValues(alpha: isDark ? 0.16 : 0.12),
                    theme.colorScheme.surface,
                  ),
                  foreground: theme.colorScheme.onSurface,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BannerButton extends StatelessWidget {
  const _BannerButton({
    required this.label,
    required this.onPressed,
    required this.background,
    required this.foreground,
  });

  final String label;
  final VoidCallback onPressed;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: foreground,
            ),
          ),
        ),
      ),
    );
  }
}

/// The collapsed form of [AttentionBanner]: one line saying the room is fine.
class AllClearRow extends StatelessWidget {
  const AllClearRow({super.key, required this.checkedAt, this.onTap});

  final String checkedAt;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = StatusLevel.normal.color(context);

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: color, width: 3)),
          ),
          padding: const EdgeInsets.fromLTRB(13, 13, 14, 13),
          child: Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('All clear', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      'No active alerts · checked $checkedAt',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppTheme.muted(context),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.check_rounded, size: 18, color: color),
            ],
          ),
        ),
      ),
    );
  }
}
