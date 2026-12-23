import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../logic/lab_time.dart';
import '../models/booking.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';

/// Tells the person, once on this phone, that an administrator cancelled
/// their booking, and why. The board also sends it by email and WhatsApp;
/// this is for whoever opens the app first.
class CancelledNotice extends StatefulWidget {
  const CancelledNotice({super.key});

  /// Each cancellation by its booking and the half hour it starts at.
  static String keyOf(BookingRecord record, BookingChange change) =>
      '${record.booking.id}/${change.start}';

  @override
  State<CancelledNotice> createState() => _CancelledNoticeState();
}

class _CancelledNoticeState extends State<CancelledNotice> {
  static const _seenKey = 'cancelled_bookings_seen';

  /// Shown already in this run, so storage trouble never repeats it.
  final _shown = <String>{};
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final me = lab.me;
    if (me != null && !_busy) {
      final fresh = [
        for (final item in lab.cancelledForMe(me.id))
          if (!_shown.contains(CancelledNotice.keyOf(item.$1, item.$2)) &&
              !me.seenNotices.contains(CancelledNotice.keyOf(item.$1, item.$2)))
            item,
      ];
      if (fresh.isNotEmpty) {
        _busy = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _show(fresh));
      }
    }
    return const SizedBox.shrink();
  }

  Future<void> _show(List<(BookingRecord, BookingChange)> items) async {
    final keys = [for (final (r, c) in items) CancelledNotice.keyOf(r, c)];
    _shown.addAll(keys);
    // Remembered on the account, so no other phone (or a reinstall) shows
    // it again. Not awaited: the pop-up does not wait for the network.
    LabScope.of(context).markNoticesSeen(keys);
    var unseen = items;
    try {
      final prefs = await SharedPreferences.getInstance();
      final seen = prefs.getStringList(_seenKey) ?? const [];
      unseen = [
        for (final item in items)
          if (!seen.contains(CancelledNotice.keyOf(item.$1, item.$2))) item,
      ];
      // The last 50 are plenty to remember.
      final next = {...seen, ...keys}.toList();
      await prefs.setStringList(
        _seenKey,
        next.length > 50 ? next.sublist(next.length - 50) : next,
      );
    } catch (_) {
      // Without storage it may show again next time; that is all.
    }
    if (unseen.isNotEmpty && mounted) {
      await showCancelledDialog(context, unseen);
    }
    _busy = false;
  }
}

/// One dialog for every booking that was cancelled.
Future<void> showCancelledDialog(
  BuildContext context,
  List<(BookingRecord, BookingChange)> items,
) {
  final theme = Theme.of(context);
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      icon: Icon(Icons.event_busy, color: theme.colorScheme.error, size: 36),
      title: Text(
        items.length == 1
            ? 'Your booking was cancelled'
            : '${items.length} bookings were cancelled',
      ),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (record, change) in items) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.errorContainer.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    record.booking.purpose,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${LabTime.date(record.booking.day)}, '
                    '${LabTime.clock(change.start)} to '
                    '${LabTime.clock(change.end)}',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    change.reason.isEmpty
                        ? 'No reason given'
                        : 'Reason: ${change.reason}',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 4),
                  Text('By ${change.byName}', style: AppTheme.label(context)),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          Text(
            'Those hours do not count against you. You can book another '
            'time on Schedule.',
            style: AppTheme.label(context),
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}
