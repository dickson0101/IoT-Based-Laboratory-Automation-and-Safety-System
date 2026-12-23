import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../logic/lab_time.dart';

/// Label introducing a group, with an optional action on the
/// right. Sits directly on the page ground rather than inside the card.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.action});

  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 0, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontSize: 19),
            ),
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
      // So that a card with one short line is still as wide as the rest.
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
          // Expanded, so a short value still sits on the right edge and a
          // long one wraps.
          Expanded(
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

    // Scrolls rather than overflowing when the space left is short.
    return Center(
      child: SingleChildScrollView(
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
                  style: theme.textTheme.headlineSmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodyMedium?.copyWith(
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

void showMessage(ScaffoldMessengerState messenger, String message) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
    );
}

/// A button that shows the day picked: "First day: 3 Aug 2026".
class DayButton extends StatelessWidget {
  const DayButton(this.label, this.day, {super.key, required this.onPressed});

  final String label;

  /// "2026-08-03", or null when none is picked yet.
  final String? day;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final picked = switch (day) {
      null => '',
      final key =>
        ': ${LabTime.date(LabTime.dayOf(key))} ${key.substring(0, 4)}',
    };
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.event_outlined),
      label: Text('$label$picked'),
    );
  }
}

/// A person's avatar.
///
/// The person's profile photo when they added one (avatars/{uid}), otherwise
/// initials on a colour derived from the name, so each person is
/// recognisable at a glance.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.user,
    this.highlighted = false,
    this.radius = 22,
  });

  /// Filled, for the person using the app.
  final bool highlighted;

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
    final signedIn = highlighted;
    final colour = _color;
    final scope = context.dependOnInheritedWidgetOfExactType<LabScope>();
    final photo = scope?.notifier?.avatars[user.id];
    if (photo != null) {
      return CircleAvatar(radius: radius, backgroundImage: MemoryImage(photo));
    }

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

/// One of a row of choices, the chosen one filled. Expanded, so a whole row
/// fits across.
class PillTab extends StatelessWidget {
  const PillTab({
    super.key,
    required this.label,
    required this.chosen,
    required this.onTap,
    this.color,
    this.ink,
  });

  final String label;
  final bool chosen;
  final VoidCallback onTap;

  /// The fill of the chosen one and its text; the primary colour if null.
  final Color? color, ink;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = color ?? scheme.primary;
    return Semantics(
      button: true,
      selected: chosen,
      child: Material(
        color: chosen ? fill : scheme.surface,
        shape: StadiumBorder(
          side: BorderSide(color: chosen ? fill : AppTheme.line(context)),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: chosen
                          ? ink ?? scheme.onPrimary
                          : scheme.onSurface,
                      fontWeight: chosen ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
