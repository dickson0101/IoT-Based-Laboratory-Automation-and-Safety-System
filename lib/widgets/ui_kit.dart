import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../theme/app_theme.dart';

/// Small uppercase label introducing a group, with an optional action on the
/// right. Sits directly on the page ground rather than inside the card.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 0, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(title.toUpperCase(), style: AppTheme.label(context)),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// A titled panel grouping related rows or controls.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    this.title,
    this.action,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
  });

  final String? title;
  final Widget? action;
  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) SectionHeader(title: title!, action: action),
        Card(
          child: Padding(
            padding: padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
        ),
      ],
    );
  }
}

/// Interleaves hairline dividers between children, with no trailing rule.
List<Widget> ruledList(BuildContext context, List<Widget> children) {
  final result = <Widget>[];
  for (var i = 0; i < children.length; i++) {
    result.add(children[i]);
    if (i != children.length - 1) {
      result.add(Divider(height: 1, color: AppTheme.line(context)));
    }
  }
  return result;
}

/// A labelled row with its value right-aligned.
class DataRow2 extends StatelessWidget {
  const DataRow2({
    super.key,
    required this.label,
    required this.value,
    this.trailing,
    this.emphasis = false,
  });

  final String label;
  final String value;
  final Widget? trailing;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppTheme.muted(context),
              ),
            ),
          ),
          const SizedBox(width: 12),
          // Flexible so a long value wraps instead of overflowing.
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: emphasis
                  ? theme.textTheme.titleSmall
                  : theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 10), trailing!],
        ],
      ),
    );
  }
}

/// Empty state that names what belongs here and how to add it.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppTheme.raised(context),
                borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
              ),
              child: Icon(icon, size: 23, color: muted),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

/// The page header: room name, a supporting line, and trailing actions.
///
/// Used in place of an [AppBar] so the title can be large and sit on the same
/// ground as the content below it.
class PageHeading extends StatelessWidget {
  const PageHeading({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.showBack = false,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  /// Shows a back button ahead of the title, for a heading used on a page
  /// that was pushed rather than reached from the tab bar.
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(showBack ? 4 : 16, 8, 8, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showBack)
            IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.arrow_back),
              tooltip: 'Back',
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleLarge,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppTheme.muted(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// Rounded filter chips in a row, as used to switch what a section shows.
class FilterChips extends StatelessWidget {
  const FilterChips({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i != 0) const SizedBox(width: 8),
            ChoiceChip(
              label: Text(labels[i]),
              selected: i == selectedIndex,
              onSelected: (_) => onSelected(i),
            ),
          ],
        ],
      ),
    );
  }
}

/// A short bar chart drawn from a list of 0..1 values.
///
/// Used both as a tile-sized sparkline and as the taller trend chart, so the
/// two always read as the same object at different sizes.
class BarSpark extends StatelessWidget {
  const BarSpark({
    super.key,
    required this.values,
    this.height = 18,
    this.barColor,
    this.highlightColor,
    this.highlightIndexes = const {},
    this.currentIndex,
    this.gap = 3,
    this.radius = 2,
  });

  /// Normalised 0..1 heights.
  final List<double> values;
  final double height;
  final Color? barColor;
  final Color? highlightColor;

  /// Bars drawn in [highlightColor] — the peak, typically.
  final Set<int> highlightIndexes;

  /// The most recent bar, drawn in the accent.
  final int? currentIndex;

  final double gap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = barColor ?? AppTheme.raised(context);
    final high = highlightColor ?? StatusLevel.warning.color(context);

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++) ...[
            if (i != 0) SizedBox(width: gap),
            Expanded(
              child: FractionallySizedBox(
                // A floor keeps a zero reading visible as a stub.
                heightFactor: values[i].clamp(0.06, 1.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: i == currentIndex
                        ? scheme.primary
                        : highlightIndexes.contains(i)
                        ? high
                        : base,
                    borderRadius: BorderRadius.circular(radius),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A single legend entry: a colour swatch and a label.
class LegendDot extends StatelessWidget {
  const LegendDot({super.key, required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: AppTheme.muted(context)),
        ),
      ],
    );
  }
}

/// The footer line stating that the controller is reporting.
class SystemFootnote extends StatelessWidget {
  const SystemFootnote({super.key, required this.text, this.online = true});

  final String text;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final level = online ? StatusLevel.normal : StatusLevel.offline;

    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: level.color(context),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppTheme.muted(context)),
            ),
          ),
        ],
      ),
    );
  }
}

void showAppSnackBar(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
}

/// Shown in place of a control somebody's role does not reach.
///
/// It names the role they have and who to ask, because "permission denied"
/// without either is a dead end.
class PermissionNotice extends StatelessWidget {
  const PermissionNotice({
    super.key,
    required this.message,
    required this.role,
    this.action,
  });

  final String message;
  final UserRole role;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppTheme.raised(context),
                borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
              ),
              child: Icon(Icons.lock_outline, size: 23, color: muted),
            ),
            const SizedBox(height: 14),
            Text(
              'Administrators only',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: muted,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.raised(context),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                'Signed in as ${role.label}',
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

/// A person's avatar.
///
/// Initials rather than a photo: the app has no image store, so a face would
/// have to come from somewhere it cannot reach. The colour is derived from the
/// name, so each person is recognisable at a glance.
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, required this.user, this.radius = 22});

  final LabUser user;
  final double radius;

  static const _palette = [
    Color(0xFF3B82F6),
    Color(0xFF14B8A6),
    Color(0xFFA855F7),
    Color(0xFFF59E0B),
    Color(0xFFEC4899),
    Color(0xFF22C55E),
  ];

  Color get _color {
    final hash = user.id.codeUnits.fold<int>(0, (a, b) => a + b);
    return _palette[hash % _palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final signedIn = user.isSignedIn;
    final colour = _color;

    return CircleAvatar(
      radius: radius,
      backgroundColor: signedIn ? colour : colour.withValues(alpha: 0.18),
      child: Text(
        user.initials,
        style: theme.textTheme.titleSmall?.copyWith(
          fontSize: radius * 0.62,
          color: signedIn ? Colors.white : colour,
        ),
      ),
    );
  }
}
