import 'package:flutter/material.dart';

import '../logic/lab_time.dart';
import '../models/lab_models.dart';
import '../models/lab_status.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/action_feedback.dart';

/// The parts of Home that show the room live: the verdict, every sensor on
/// its own, and every device as a tile that switches with one tap.
///
/// Built for a room full of people watching a phone: each sensor that sees
/// someone lights up and pulses, so it is clear which one is working.

/// The verdict in words, with whether the room is in use.
class StatusBand extends StatelessWidget {
  const StatusBand({super.key, required this.look});

  final HomeLook look;

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final online = lab.online;
    final dark = Theme.of(context).brightness == Brightness.dark;

    final (word, sentence) = switch (look) {
      HomeLook.loading => ('Loading', 'Waiting for the lab.'),
      HomeLook.normal => ('Safe', 'Clean air. Nothing needs you.'),
      _ when !online => (
        'Offline',
        lab.status == null
            ? 'No readings from the board yet.'
            : 'The board has stopped reporting. These are its last readings.',
      ),
      _ => (
        'Check needed',
        switch (lab.urgent) {
          [final one] => '${one.title}.',
          [final first, ...final rest] =>
            '${first.title}, and ${rest.length} more.',
          [] => 'The board is not reporting normally.',
        },
      ),
    };
    final (Color fill, Color ink, IconData icon) = switch (look) {
      HomeLook.normal =>
        dark
            ? (
                const Color(0xFF173A28),
                const Color(0xFF8FE0AE),
                Icons.verified_user,
              )
            : (
                const Color(0xFFE4F5EA),
                const Color(0xFF0F5C31),
                Icons.verified_user,
              ),
      HomeLook.attention when online =>
        dark
            ? (const Color(0xFF3A2E10), const Color(0xFFFFD27A), Icons.info)
            : (const Color(0xFFFFF4D6), const Color(0xFF6B4A00), Icons.info),
      _ => (
        AppTheme.raised(context),
        Theme.of(context).colorScheme.onSurface,
        online ? Icons.hourglass_empty : Icons.cloud_off,
      ),
    };
    final occupied = online ? lab.status?.occupied : null;

    return Semantics(
      container: true,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
          // The verdict and the in-use chip share the top line; the sentence
          // gets the full width beneath, so large text still reads well.
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: ink, size: 32),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      word,
                      style: TextStyle(
                        color: ink,
                        fontSize: 28,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                  if (occupied != null) ...[
                    const SizedBox(width: 10),
                    _InUseChip(occupied: occupied, ink: ink),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Text(
                sentence,
                style: TextStyle(color: ink, fontSize: 16, height: 1.35),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InUseChip extends StatelessWidget {
  const _InUseChip({required this.occupied, required this.ink});

  final bool occupied;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            occupied ? Icons.person : Icons.person_outline,
            size: 20,
            color: ink,
          ),
          const SizedBox(width: 4),
          Text(
            occupied ? 'In use' : 'Empty',
            style: TextStyle(
              color: ink,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// A section title with something on its right.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing, this.onTap});

  final String title;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
      // The title may take two thirds and wraps rather than being cut; what
      // is on the right shrinks into the rest.
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            flex: 2,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (onTap != null)
                  Icon(Icons.chevron_right, color: AppTheme.muted(context)),
              ],
            ),
          ),
          if (trailing case final trailing?) ...[
            const SizedBox(width: 12),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: trailing,
              ),
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: row,
    );
  }
}

/// "Live, 10:42 am" with a green dot, or "Offline since …" in grey.
class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final at = lab.status?.updatedAt;
    final online = lab.online;
    final muted = AppTheme.muted(context);
    final green = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF4ADE80)
        : AppTheme.safeGreen;
    final text = at == null
        ? 'No data'
        : online
        ? 'Live · ${LabTime.stamp(at, lab.now)}'
        : 'Offline · ${LabTime.stamp(at, lab.now)}';

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (online)
          Pulse(color: green, size: 9)
        else
          Icon(Icons.circle, size: 9, color: muted),
        const SizedBox(width: 6),
        Text(text, style: TextStyle(color: muted, fontSize: 14)),
      ],
    );
  }
}

/// Every sensor on its own, so each can be seen working.
class SensorGrid extends StatelessWidget {
  const SensorGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final status = lab.status;
    final online = lab.online;
    final safety = lab.safety;

    final temperature = status?.temperatureC;
    final humidity = status?.humidityPercent;
    final lux = status?.lightLux;
    final smoke = status?.smokeMilliVolts;
    final radar = online ? status?.radarPresent : null;
    final pir = online ? status?.pirMotion : null;

    final air = switch (safety) {
      null => '--',
      final s when s.fault => 'Fault',
      final s when s.warmingUp => 'Warming',
      final s when s.level == SafetyLevel.suspected => 'Rising',
      final s when s.isAlarm => 'Smoke',
      _ => 'Clean',
    };

    final student = lab.me?.role == UserRole.student;
    final cells = [
      _Sensor(
        icon: Icons.thermostat,
        hue: AppHue.orange,
        value: temperature == null
            ? '--'
            : '${temperature.toStringAsFixed(1)}°C',
        label: 'Temperature',
      ),
      _Sensor(
        icon: Icons.water_drop_outlined,
        hue: AppHue.blue,
        value: humidity == null ? '--' : '${humidity.toStringAsFixed(0)}%',
        label: 'Humidity',
      ),
      _Sensor(
        icon: Icons.wb_sunny_outlined,
        hue: AppHue.yellow,
        value: lux == null ? '--' : '${lux.round()} lx',
        label: 'Light',
      ),
      _Sensor(
        icon: Icons.air,
        hue: AppHue.rose,
        value: air,
        // The raw reading only while it is current.
        label: smoke == null || !online ? 'Air (smoke)' : 'Air · $smoke mV',
        alert: safety != null && safety.level != SafetyLevel.normal,
      ),
      // The two presence sensors are for staff; a student sees the room.
      if (!student) ...[
        _Sensor(
          icon: Icons.sensors,
          hue: AppHue.purple,
          value: switch (radar) {
            true => 'Someone',
            false => 'Nobody',
            null => '--',
          },
          label: 'Radar · people',
          active: radar ?? false,
        ),
        _Sensor(
          icon: Icons.directions_walk,
          hue: AppHue.indigo,
          value: switch (pir) {
            true => 'Moving',
            false => 'Quiet',
            null => '--',
          },
          label: 'PIR · movement',
          active: pir ?? false,
        ),
      ],
    ];

    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final columns = constraints.maxWidth >= 640
              ? 6
              : (constraints.maxWidth / scale) < 330
              ? 2
              : 3;
          final line = AppTheme.line(context);
          final rows = <Widget>[];
          for (var i = 0; i < cells.length; i += columns) {
            if (i > 0) rows.add(Divider(height: 1, color: line));
            final row = <Widget>[];
            for (var j = i; j < i + columns; j++) {
              if (j > i) row.add(VerticalDivider(width: 1, color: line));
              row.add(
                Expanded(
                  child: j < cells.length
                      ? _SensorCell(sensor: cells[j], online: online)
                      : const SizedBox.shrink(),
                ),
              );
            }
            rows.add(
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: row,
                ),
              ),
            );
          }
          return Column(children: rows);
        },
      ),
    );
  }
}

class _Sensor {
  const _Sensor({
    required this.icon,
    required this.hue,
    required this.value,
    required this.label,
    this.active = false,
    this.alert = false,
  });

  final IconData icon;
  final AppHue hue;
  final String value;
  final String label;

  /// Sees someone right now: the cell lights up and pulses.
  final bool active;

  /// Air that is not clean.
  final bool alert;
}

class _SensorCell extends StatelessWidget {
  const _SensorCell({required this.sensor, required this.online});

  final _Sensor sensor;
  final bool online;

  @override
  Widget build(BuildContext context) {
    final hue = AppTheme.hue(context, sensor.hue);
    final muted = AppTheme.muted(context);
    final lit = online && (sensor.active || sensor.alert);
    final ink = sensor.alert ? AppTheme.dangerRed : null;

    return Semantics(
      container: true,
      label: '${sensor.label.replaceAll(' · ', ', ')}: ${sensor.value}',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        color: lit
            ? (sensor.alert ? AppTheme.dangerRed : hue).withValues(alpha: 0.12)
            : Colors.transparent,
        padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(sensor.icon, color: online ? hue : muted, size: 24),
                const Spacer(),
                if (lit && sensor.active) Pulse(color: hue, size: 10),
              ],
            ),
            const SizedBox(height: 10),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                sensor.value,
                style: TextStyle(
                  color: online ? ink : muted,
                  fontSize: 22,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              sensor.label,
              maxLines: 2,
              style: TextStyle(color: muted, fontSize: 14, height: 1.3),
            ),
          ],
        ),
      ),
    );
  }
}

/// A dot with a ring that grows and fades, over and over. Still when the
/// phone asks for less motion.
class Pulse extends StatefulWidget {
  const Pulse({super.key, required this.color, this.size = 10});

  final Color color;
  final double size;

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    return SizedBox.square(
      dimension: size * 2.6,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = Curves.easeOutCubic.transform(_controller.value);
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: size * (1 + 1.6 * t),
                height: size * (1 + 1.6 * t),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: 0.45 * (1 - t)),
                ),
              ),
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Every device as a tile: lit when on, says why, and switches with a tap
/// for staff.
class DeviceTiles extends StatelessWidget {
  const DeviceTiles({super.key});

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final devices = [...lab.devices]..sort((a, b) => a.slot.compareTo(b.slot));
    final known = lab.online && lab.status?.safety != null;
    final slots = lab.status?.slots ?? const <int, SlotStatus>{};

    if (devices.isEmpty) {
      return Text(
        'No devices registered yet.',
        style: TextStyle(color: AppTheme.muted(context), fontSize: 16),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 640 ? 4 : 2;
        const gap = 10.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final device in devices)
              SizedBox(
                width: width,
                child: _DeviceTile(
                  device: device,
                  slot: known ? slots[device.slot] : null,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({required this.device, required this.slot});

  final EquipmentItem device;

  /// Null while the board's state is unknown.
  final SlotStatus? slot;

  @override
  Widget build(BuildContext context) {
    final lab = LabScope.of(context);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final muted = AppTheme.muted(context);
    final request = lab.commandState('slot${device.slot}');
    final state = slot;
    final on = state?.on ?? false;
    final hue = AppTheme.hue(
      context,
      device.isLight ? AppHue.yellow : AppHue.blue,
    );
    final heldOff = !device.isLight && (lab.safety?.isAlarm ?? false);
    final canSwitch =
        lab.isStaff &&
        state != null &&
        !heldOff &&
        request != CommandState.waiting;

    final (String status, Color statusColor) = switch (request) {
      CommandState.waiting => ('Sending…', muted),
      CommandState.noAnswer => (
        'No answer from the board',
        theme.colorScheme.error,
      ),
      _ when state == null => ('Unknown', muted),
      _ => (_why(state), muted),
    };

    final fill = on
        ? (dark
              ? hue.withValues(alpha: 0.18)
              : Color.alphaBlend(hue.withValues(alpha: 0.14), Colors.white))
        : theme.colorScheme.surface;

    return Semantics(
      button: canSwitch,
      toggled: state == null ? null : on,
      label:
          '${device.name}, ${state == null
              ? 'unknown'
              : on
              ? 'on'
              : 'off'}',
      hint: canSwitch ? 'Double tap to switch ${on ? 'off' : 'on'}' : null,
      excludeSemantics: true,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall + 2),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: canSwitch
              ? () => runAction(context, lab.switchSlot(device.slot, on: !on))
              : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      device.isLight
                          ? (on ? Icons.lightbulb : Icons.lightbulb_outline)
                          : Icons.ac_unit,
                      size: 28,
                      color: on ? hue : muted,
                    ),
                    const Spacer(),
                    if (request == CommandState.waiting)
                      const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      )
                    else
                      _OnOff(on: on, known: state != null, hue: hue),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  device.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  status,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 14,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _why(SlotStatus s) => switch (s.reason) {
    SlotReason.manual => 'By hand',
    SlotReason.timetable => 'Class or booking',
    SlotReason.occupancy => 'Someone is in',
    SlotReason.vacancy => 'Room is empty',
    SlotReason.waiting => 'Room just emptied',
    SlotReason.noShow => 'No one came',
    SlotReason.noClass => 'No class or booking',
    SlotReason.safety => 'Held by the alarm',
    SlotReason.unused => 'Not in use',
  };
}

class _OnOff extends StatelessWidget {
  const _OnOff({required this.on, required this.known, required this.hue});

  final bool on;
  final bool known;
  final Color hue;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final text = !known
        ? '--'
        : on
        ? 'ON'
        : 'OFF';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: on
            ? (dark ? hue : Color.alphaBlend(Colors.black26, hue))
            : AppTheme.raised(context),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
          color: on
              ? (dark ? AppTheme.groundDark : Colors.white)
              : AppTheme.muted(context),
        ),
      ),
    );
  }
}
