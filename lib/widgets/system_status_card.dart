import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../theme/app_theme.dart';

/// Evidence that the controller is actually running.
///
/// A single "Online" word is easy to hardcode and impossible to trust. What
/// makes the claim checkable is freshness and counts: when the last packet
/// arrived, how many sensors reported, and how many cameras are up. If the
/// board dies, these stop moving and the card turns amber.
class SystemStatusCard extends StatelessWidget {
  const SystemStatusCard({
    super.key,
    required this.controller,
    required this.lastSync,
    required this.uptime,
    required this.sensorsOnline,
    required this.sensorsTotal,
    required this.camerasOnline,
    required this.camerasTotal,
    this.onTap,
  });

  final String controller;

  /// How fresh the last packet is, e.g. "2s ago".
  final String lastSync;

  final String uptime;
  final int sensorsOnline;
  final int sensorsTotal;
  final int camerasOnline;
  final int camerasTotal;
  final VoidCallback? onTap;

  /// Degraded when anything expected is not reporting.
  bool get _degraded =>
      sensorsOnline < sensorsTotal || camerasOnline < camerasTotal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final level = _degraded ? StatusLevel.warning : StatusLevel.normal;
    final color = level.color(context);

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(AppTheme.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  // The board itself, so the card reads as hardware rather
                  // than as another status line.
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(Icons.developer_board, size: 21, color: color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                _degraded ? 'System degraded' : 'System online',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: color,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _Heartbeat(color: color),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          controller,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onTap != null)
                    Icon(Icons.chevron_right, size: 20, color: muted),
                ],
              ),
              const SizedBox(height: 13),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(
                  color: AppTheme.raised(context),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                ),
                child: Row(
                  children: [
                    _Stat(label: 'Last packet', value: lastSync),
                    _Divider(),
                    _Stat(
                      label: 'Sensors',
                      value: '$sensorsOnline/$sensorsTotal',
                      warn: sensorsOnline < sensorsTotal,
                    ),
                    _Divider(),
                    _Stat(
                      label: 'Cameras',
                      value: '$camerasOnline/$camerasTotal',
                      warn: camerasOnline < camerasTotal,
                    ),
                    _Divider(),
                    _Stat(label: 'Uptime', value: uptime),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 26, color: AppTheme.line(context));
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.warn = false});

  final String label;
  final String value;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);

    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 13.5,
              color: warn ? StatusLevel.warning.color(context) : null,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: muted,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// A dot that beats once a second, so the card shows liveness rather than
/// asserting it.
class _Heartbeat extends StatefulWidget {
  const _Heartbeat({required this.color});

  final Color color;

  @override
  State<_Heartbeat> createState() => _HeartbeatState();
}

class _HeartbeatState extends State<_Heartbeat>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 22,
      height: 22,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final t = Curves.easeOut.transform(_controller.value);
          return Stack(
            alignment: Alignment.center,
            children: [
              // An expanding ring, restarting each beat.
              Opacity(
                opacity: (1 - t) * 0.55,
                child: Container(
                  width: 8 + 14 * t,
                  height: 8 + 14 * t,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: widget.color, width: 1.4),
                  ),
                ),
              ),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
