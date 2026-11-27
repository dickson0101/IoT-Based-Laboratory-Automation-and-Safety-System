import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/daily_insight_card.dart';
import 'booking_requests_screen.dart';
import 'camera_screen.dart';
import 'danger_view.dart';
import 'devices_screen.dart';
import 'home_live.dart';
import 'health_screen.dart';
import 'report_problem_screen.dart';

/// Home: is the lab all right, right now?
///
/// It has three looks. Normal is calm and plain. "Needs a look" adds one
/// yellow card at the top. Danger replaces the page with [DangerView].
/// Nothing is shown as current unless the board reported it in the last
/// minute.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final look = lab.look;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: look == HomeLook.danger ? const DangerView() : _Calm(look: look),
      ),
    );
  }
}

void _open(BuildContext context, Widget page) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
}

class _Calm extends StatelessWidget {
  const _Calm({required this.look});

  final HomeLook look;

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final attention = lab.attention;

    // A plain scroll view: the page is short, and every part is then built
    // and reachable at once.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Header(),
          // Demo mode is not announced here: the person presenting knows,
          // and Settings > Demo mode says it is on and when it ends.
          if (attention.isNotEmpty) ...[
            _YellowCard(items: attention),
            const SizedBox(height: 12),
          ],
          StatusBand(look: look),
          // A3: shown only once there is a note for today.
          const DailyInsightCard(),
          const SectionTitle('Sensors', trailing: LiveBadge()),
          const SensorGrid(),
          SectionTitle(
            'Lights and cooling',
            onTap: () => _open(context, const DevicesScreen()),
          ),
          const DeviceTiles(),
          if (lab.isStaff && lab.online)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                'Tap a tile to switch it. It goes back to automatic once the '
                'room has been empty for ${lab.settings.vacancyMinutes} minutes.',
                style: TextStyle(color: AppTheme.muted(context), fontSize: 14),
              ),
            ),
          const SectionTitle('Today'),
          const _ClassPanel(),
          if (lab.isAdmin && lab.waitingRequests.isNotEmpty) ...[
            const SizedBox(height: 12),
            const _RequestsPanel(),
          ],
          const SizedBox(height: 24),
          // Plain buttons, not small links, so nobody misses them.
          OutlinedButton.icon(
            onPressed: () => _open(context, const ReportProblemScreen()),
            icon: const Icon(Icons.build_outlined),
            label: const Text('Report a problem'),
          ),
          if (lab.isStaff) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => _open(context, const HealthScreen()),
              icon: const Icon(Icons.health_and_safety_outlined),
              label: Text(
                lab.openHealth.isEmpty
                    ? 'Equipment health'
                    : 'Equipment health · ${lab.openHealth.length} open',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The lab's name and the light/dark switch.
class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              lab.settings.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
          ),
          IconButton(
            onPressed: lab.toggleThemeMode,
            tooltip: lab.isDarkMode
                ? 'Switch to light mode'
                : 'Switch to dark mode',
            icon: Icon(
              lab.isDarkMode
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
            ),
          ),
        ],
      ),
    );
  }
}

/// Why the lab needs a look, in one card, most urgent first.
class _YellowCard extends StatelessWidget {
  const _YellowCard({required this.items});

  final List<Attention> items;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark ? const Color(0xFF3A2E10) : const Color(0xFFFFF4D6);
    final ink = dark ? const Color(0xFFFFD27A) : const Color(0xFF6B4A00);

    Widget line(Attention item) {
      final page = switch (item.kind) {
        AttentionKind.health => const HealthScreen(),
        AttentionKind.suspected => const CameraScreen(),
        _ => null,
      };
      return InkWell(
        onTap: page == null ? null : () => _open(context, page),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              Icon(Icons.info_rounded, color: ink, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: TextStyle(
                        color: ink,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (item.detail case final detail?)
                      Text(
                        detail,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: ink, fontSize: 15),
                      ),
                  ],
                ),
              ),
              if (page != null) Icon(Icons.chevron_right, color: ink),
            ],
          ),
        ),
      );
    }

    return Material(
      color: fill,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [for (final item in items) line(item)]),
    );
  }
}

/// A plain white panel.
class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: child,
        ),
      ),
    );
  }
}

/// What is on now and what is next today, classes and bookings alike.
class _ClassPanel extends StatelessWidget {
  const _ClassPanel();

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    if (!lab.scheduleLoaded || !lab.bookingsLoaded) {
      return const _Panel(child: Text('Loading the schedule.'));
    }
    final now = lab.labNow;
    final minute = LabTime.minuteOf(now);
    RoomSession? current;
    RoomSession? next;
    for (final session in lab.sessionsOn(now)) {
      if (session.start <= minute && minute < session.end) current ??= session;
      if (session.start > minute) next ??= session;
    }

    Widget line(String when, String title, String time) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(52),
            child: Text(
              when,
              style: TextStyle(
                color: AppTheme.muted(context),
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  time,
                  style: TextStyle(
                    color: AppTheme.muted(context),
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return _Panel(
      child: current == null && next == null
          ? const Text(
              'Nothing else is scheduled today.',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            )
          : Column(
              children: [
                if (current != null)
                  line(
                    'Now',
                    current.title,
                    'until ${LabTime.clock(current.end)}',
                  ),
                if (next != null)
                  line('Next', next.title, LabTime.clock(next.start)),
              ],
            ),
    );
  }
}

/// Bookings for an administrator to decide. Kept out of the yellow card:
/// that is for the lab's safety and upkeep.
class _RequestsPanel extends StatelessWidget {
  const _RequestsPanel();

  @override
  Widget build(BuildContext context) {
    final count = LabScope.of(context).waitingRequests.length;
    return _Panel(
      onTap: () => _open(context, const BookingRequestsScreen()),
      child: Row(
        children: [
          Expanded(
            child: Text(
              count == 1
                  ? '1 booking to approve'
                  : '$count bookings to approve',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
          Icon(Icons.chevron_right, color: AppTheme.muted(context)),
        ],
      ),
    );
  }
}
