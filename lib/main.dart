import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'data/account_sync.dart';
import 'data/alert_sync.dart';
import 'data/app_auth.dart';
import 'data/device_commands.dart';
import 'data/device_registry.dart';
import 'data/live_sensor_feed.dart';
import 'data/timetable_sync.dart';
import 'firebase_options.dart';
import 'screens/splash_screen.dart';
import 'state/lab_state.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(SmartLabApp(auth: FirebaseAppAuth(), demoData: false));
}

/// Root of the Smart Lab Administrator app.
class SmartLabApp extends StatefulWidget {
  const SmartLabApp({super.key, required this.auth, this.demoData = true});

  final AppAuth auth;

  /// Whether to start with the built-in example data; see [LabState].
  final bool demoData;

  @override
  State<SmartLabApp> createState() => _SmartLabAppState();
}

class _SmartLabAppState extends State<SmartLabApp> {
  /// Created once and kept for the life of the app, so every screen shares it.
  late final LabState _labState = LabState(demoData: widget.demoData);

  late final LiveSensorFeed _sensorFeed = LiveSensorFeed(_labState);
  late final DeviceCommandWriter _commands = DeviceCommandWriter(_labState);
  late final DeviceRegistry _devices = DeviceRegistry(_labState);
  late final AlertSync _alerts = AlertSync(_labState);
  late final TimetableSync _timetable = TimetableSync(_labState);
  StreamSubscription<bool>? _authSubscription;

  /// The signed-in person's profile; replaced at each sign-in.
  AccountSync? _account;

  @override
  void initState() {
    super.initState();
    // Firestore only allows signed-in users to read and write, so the live
    // feed and the output commands follow the sign-in state.
    _authSubscription = widget.auth.signedInChanges.listen((signedIn) {
      if (signedIn) {
        final account = widget.auth.account;
        if (account != null && _account == null) {
          _account = AccountSync(
            _labState,
            uid: account.id,
            email: account.email,
          )..start();
        }
        _alerts.start();
        _timetable.start();
        _sensorFeed.start();
        _devices.start();
        _commands.start();
      } else {
        _account?.stop();
        _account = null;
        _alerts.stop();
        _timetable.stop();
        _sensorFeed.stop();
        _devices.stop();
        _commands.stop();
      }
    });
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _account?.stop();
    _alerts.stop();
    _timetable.stop();
    _sensorFeed.stop();
    _devices.stop();
    _commands.stop();
    _labState.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // LabScope sits above MaterialApp so that screens pushed onto the
    // navigator can reach the shared state as well as the tabs inside the
    // shell.
    return AuthScope(
      auth: widget.auth,
      child: LabScope(
        state: _labState,
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: _labState.themeMode,
          builder: (context, themeMode, _) => MaterialApp(
            title: 'Smart Lab Administrator',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            // Chosen with the sun/moon button on the dashboard; light by default.
            themeMode: themeMode,
            home: const SplashScreen(),
            builder: (context, child) {
              // Honour the phone's large-text setting. Never shrink below the
              // designed size, and allow up to 1.6x before layouts would break.
              final scale = MediaQuery.textScalerOf(context)
                  .clamp(minScaleFactor: 1.0, maxScaleFactor: 1.6);
              return MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: scale),
                child: child!,
              );
            },
          ),
        ),
      ),
    );
  }
}
