import 'package:flutter/material.dart';

import '../widgets/ui_kit.dart';

/// Says plainly that outside notifications are not built yet (spec batch 5b),
/// instead of offering switches that send nothing.
class NotificationSettingsScreen extends StatelessWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: const SafeArea(
        top: false,
        child: EmptyState(
          icon: Icons.notifications_off_outlined,
          title: 'Not set up yet',
          message:
              'Nothing is sent by WhatsApp or email. Alarms show only while '
              'the app is open, and on the screen in the lab.',
        ),
      ),
    );
  }
}
