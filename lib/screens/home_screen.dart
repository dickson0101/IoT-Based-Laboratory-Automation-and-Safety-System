import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import 'booking_requests_screen.dart';
import 'camera_screen.dart';
import 'danger_view.dart';
import 'devices_screen.dart';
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
          if (lab.status?.demo case final demo? when lab.online && demo.active)
            const _DemoStrip(),
          if (attention.isNotEmpty) ...[
            _YellowCard(items: attention),
            const SizedBox(height: 12),
          ],
          _Hero(look: look),
          const SizedBox(height: 24),
          const _ClassPanel(),
          const SizedBox(height: 12),
          if (lab.isAdmin && lab.waitingRequests.isNotEmpty) ...[
            const _RequestsPanel(),
            const SizedBox(height: 12),
          ],
          const _DevicesPanel(),
          const SizedBox(height: 12),
          const _Readings(),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton.icon(
                onPressed: () => _open(context, const CameraScreen()),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Room camera'),
              ),
              TextButton.icon(
                onPressed: () => _open(context, const ReportProblemScreen()),
                icon: const Icon(Icons.build_outlined),
                label: const Text('Report a problem'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// When the board last reported, and the light/dark switch.
class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final at = lab.status?.updatedAt;
    final source = at == null
        ? ''
        : '${lab.online ? 'Updated' : 'Last reported'} '
              '${LabTime.stamp(at, lab.now)}';

    return Row(
      children: [
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            source,
            style: TextStyle(color: AppTheme.muted(context), fontSize: 14),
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
    );
  }
}

class _DemoStrip extends StatelessWidget {
  const _DemoStrip();

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final demo = lab.status!.demo;
    final parts = [
      'Waits are 20 seconds',
      if (demo.minute >= 0) 'pretending it is ${LabTime.clock(demo.minute)}',
      if (demo.until case final until?) 'ends ${LabTime.stamp(until, lab.now)}',
    ];
    final scheme = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
      ),
      child: Text(
        'DEMO MODE: ${parts.join(', ')}.',
        style: TextStyle(color: scheme.onPrimary, fontWeight: FontWeight.w600),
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

/// The lab's name, the temperature very large, and the verdict in words.
class _Hero extends StatelessWidget {
  const _Hero({required this.look});

  final HomeLook look;

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final online = lab.online;
    final muted = AppTheme.muted(context);
    final temperature = lab.status?.temperatureC;

    final (word, sentence) = switch (look) {
      HomeLook.loading => ('Loading', 'Waiting for the lab.'),
      HomeLook.normal => ('Safe', 'Clean air. Nothing needs you.'),
      _ when !online => (
        'Unknown',
        lab.status == null
            ? 'No readings yet.'
            : 'These are the last readings received.',
      ),
      _ => ('Check needed', null),
    };
    final occupancy = switch (online ? lab.status?.occupied : null) {
      true => '  ·  in use',
      false => '  ·  empty',
      null => '',
    };

    final dark = Theme.of(context).brightness == Brightness.dark;
    final (Color fill, Color ink) = switch (look) {
      HomeLook.normal =>
        dark
            ? (const Color(0xFF173A28), const Color(0xFF8FE0AE))
            : (const Color(0xFFE4F5EA), const Color(0xFF0F5C31)),
      HomeLook.attention when online =>
        dark
            ? (const Color(0xFF3A2E10), const Color(0xFFFFD27A))
            : (const Color(0xFFFFF4D6), const Color(0xFF6B4A00)),
      _ => (AppTheme.raised(context), Theme.of(context).colorScheme.onSurface),
    };

    return Semantics(
      container: true,
      child: Column(
        children: [
          Text(
            lab.settings.title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              temperature == null
                  ? '--°'
                  : '${temperature.toStringAsFixed(1)}°',
              semanticsLabel: temperature == null
                  ? 'Temperature unknown'
                  : '${temperature.toStringAsFixed(1)} degrees Celsius',
              style: TextStyle(
                fontSize: 96,
                height: 1.2,
                fontWeight: FontWeight.w300,
                letterSpacing: -2,
                color: online ? null : muted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 18, 8),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text.rich(
              TextSpan(
                text: word,
                style: TextStyle(
                  color: ink,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
                children: [
                  TextSpan(
                    text: occupancy,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (sentence != null) ...[
            const SizedBox(height: 10),
            Text(
              sentence,
              textAlign: TextAlign.center,
              style: TextStyle(color: muted, fontSize: 17),
            ),
          ],
        ],
      ),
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

/// What is switched on, and the way in to control it.
class _DevicesPanel extends StatelessWidget {
  const _DevicesPanel();

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final devices = lab.devices;
    final slots = lab.status?.slots ?? const {};
    final on = [
      for (final device in devices)
        if (slots[device.slot]?.on ?? false) device.name,
    ];
    final known = lab.online && lab.status?.safety != null;
    final summary = !known
        ? 'State unknown'
        : on.isEmpty
        ? 'All off'
        : '${on.join(', ')} on';
    final manual = devices.any((d) => slots[d.slot]?.manual ?? false);

    return _Panel(
      onTap: () => _open(context, const DevicesScreen()),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Lights and cooling',
                  style: TextStyle(
                    color: AppTheme.muted(context),
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  summary,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (known && manual)
                  Text(
                    'Switched by hand',
                    style: TextStyle(
                      color: AppTheme.muted(context),
                      fontSize: 15,
                    ),
                  ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: AppTheme.muted(context)),
        ],
      ),
    );
  }
}

/// Humidity, light and people in one row of three.
class _Readings extends StatelessWidget {
  const _Readings();

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final status = lab.status;
    final online = lab.online;
    final muted = AppTheme.muted(context);

    Widget reading(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: TextStyle(
                color: muted,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                color: online ? null : muted,
                fontSize: 22,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );

    final humidity = status?.humidityPercent;
    final lux = status?.lightLux;
    return _Panel(
      child: Row(
        children: [
          reading(
            'Humidity',
            humidity == null ? '--' : '${humidity.toStringAsFixed(0)}%',
          ),
          const SizedBox(width: 12),
          reading('Light', lux == null ? '--' : '${lux.round()} lx'),
          const SizedBox(width: 12),
          // A PIR and radar give presence, never a head count. An old
          // presence is not shown at all.
          reading('People', switch (online ? status?.occupied : null) {
            true => 'In use',
            false => 'Empty',
            null => '--',
          }),
        ],
      ),
    );
  }
}
