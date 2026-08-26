import 'package:flutter/material.dart';

import '../models/lab_models.dart';
import '../state/lab_state.dart';
import '../theme/app_theme.dart';
import '../widgets/alert_card.dart';
import '../widgets/sensor_status_card.dart';
import '../widgets/ui_kit.dart';
import 'cameras_screen.dart';

enum _AlertFilter { all, safety, temperature, connectivity, acknowledged }

extension on _AlertFilter {
  String get label => switch (this) {
    _AlertFilter.all => 'All',
    _AlertFilter.safety => 'Safety',
    _AlertFilter.temperature => 'Temperature',
    _AlertFilter.connectivity => 'Connectivity',
    _AlertFilter.acknowledged => 'Acknowledged',
  };
}

/// Alert centre for safety, temperature, and connectivity events.
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});

  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  // The alert list is shared, so acknowledging one here also updates the
  // dashboard badge. Only the filter is local to this screen.
  LabState get _lab => LabScope.of(context);
  List<AlertItem> get _alerts => _lab.alerts;

  _AlertFilter _filter = _AlertFilter.all;

  List<AlertItem> get _visibleAlerts => switch (_filter) {
    _AlertFilter.all => _alerts,
    _AlertFilter.safety =>
      _alerts.where((a) => a.category == AlertCategory.safety).toList(),
    _AlertFilter.temperature =>
      _alerts.where((a) => a.category == AlertCategory.temperature).toList(),
    _AlertFilter.connectivity =>
      _alerts.where((a) => a.category == AlertCategory.connectivity).toList(),
    _AlertFilter.acknowledged =>
      _alerts.where((a) => a.acknowledged || a.resolved).toList(),
  };

  int get _activeCount => _lab.activeAlertCount;

  void _acknowledge(AlertItem alert) {
    _lab.acknowledgeAlert(alert);
    showAppSnackBar(
      context,
      'Acknowledged. The team can see you are handling this.',
    );
  }

  void _acknowledgeAll() {
    final count = _lab.acknowledgeAllAlerts();
    showAppSnackBar(
      context,
      '$count alert${count == 1 ? '' : 's'} acknowledged.',
    );
  }

  void _openDetails(AlertItem alert) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AlertDetailSheet(
        alert: alert,
        onAcknowledge: () {
          Navigator.of(context).pop();
          _acknowledge(alert);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleAlerts;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeading(
              title: 'Alerts',
              subtitle: _activeCount == 0
                  ? 'No active alerts'
                  : '$_activeCount active alert'
                        '${_activeCount == 1 ? '' : 's'} need attention',
              actions: [
                if (_activeCount > 0)
                  TextButton(
                    onPressed: _acknowledgeAll,
                    child: const Text('Acknowledge all'),
                  ),
              ],
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final filter in _AlertFilter.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: FilterChip(
                              label: Text(filter.label),
                              selected: _filter == filter,
                              onSelected: (_) =>
                                  setState(() => _filter = filter),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AppTheme.line(context)),
            Expanded(
              child: visible.isEmpty
                  ? EmptyState(
                      icon: Icons.check_circle_outline,
                      title: 'Nothing under "${_filter.label}"',
                      message:
                          'Alerts appear here when a sensor crosses a '
                          'threshold or the controller stops reporting.',
                      action: OutlinedButton(
                        onPressed: () =>
                            setState(() => _filter = _AlertFilter.all),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                        ),
                        child: const Text('Show all alerts'),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                      itemCount: visible.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final alert = visible[index];
                        return AlertCard(
                          alert: alert,
                          onViewDetails: () => _openDetails(alert),
                          onAcknowledge: () => _acknowledge(alert),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Detail sheet for one alert.
class _AlertDetailSheet extends StatelessWidget {
  const _AlertDetailSheet({required this.alert, required this.onAcknowledge});

  final AlertItem alert;
  final VoidCallback onAcknowledge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = AppTheme.muted(context);
    final canAcknowledge = !alert.acknowledged && !alert.resolved;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: alert.level.surface(context),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    alert.icon,
                    size: 20,
                    color: alert.level.color(context),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(alert.title, style: theme.textTheme.titleLarge),
                      const SizedBox(height: 6),
                      StatusPill(level: alert.level, text: alert.statusLabel),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              alert.description,
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
            const SizedBox(height: 22),
            SectionCard(
              title: 'Event detail',
              children: ruledList(context, [
                DataRow2(label: 'Category', value: alert.category.label),
                DataRow2(label: 'Laboratory', value: alert.lab),
                DataRow2(label: 'Recorded', value: alert.timestamp),
                DataRow2(label: 'Reading', value: alert.reading),
              ]),
            ),
            const SizedBox(height: 18),
            SectionCard(
              title: 'Notified',
              children: ruledList(context, const [
                DataRow2(label: 'In-app', value: 'Delivered'),
                DataRow2(label: 'WhatsApp', value: 'Delivered'),
                DataRow2(label: 'Email', value: 'Delivered'),
              ]),
            ),
            const SizedBox(height: 18),
            Text(
              canAcknowledge
                  ? 'Acknowledging marks this alert as being handled, so '
                        'other staff know someone is already on it.'
                  : alert.resolved
                  ? 'This alert resolved on its own once the reading returned '
                        'to normal.'
                  : 'Marked as handled by ${alert.acknowledgedBy ?? 'a '
                            'colleague'}.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CamerasScreen(checkingAlert: alert),
                  ),
                );
              },
              icon: const Icon(Icons.videocam_outlined, size: 19),
              label: const Text('View camera'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                ),
                if (canAcknowledge) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: onAcknowledge,
                      child: const Text('Acknowledge'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
