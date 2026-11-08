import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'data/app_auth.dart';
import 'data/device_commands.dart';
import 'data/device_registry.dart';
import 'data/live_sensor_feed.dart';
import 'firebase_options.dart';
import 'screens/splash_screen.dart';
import 'state/lab_state.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(SmartLabApp(auth: FirebaseAppAuth()));
}

/// Root of the Smart Lab Administrator app.
class SmartLabApp extends StatefulWidget {
  const SmartLabApp({super.key, required this.auth});

  final AppAuth auth;

  @override
  State<SmartLabApp> createState() => _SmartLabAppState();
}

class _SmartLabAppState extends State<SmartLabApp> {
  /// Created once and kept for the life of the app, so every screen shares it.
  final LabState _labState = LabState();

  late final LiveSensorFeed _sensorFeed = LiveSensorFeed(_labState);
  late final DeviceCommandWriter _commands = DeviceCommandWriter(_labState);
  late final DeviceRegistry _devices = DeviceRegistry(_labState);
  StreamSubscription<bool>? _authSubscription;

  @override
  void initState() {
    super.initState();
    // Firestore only allows signed-in users to read and write, so the live
    // feed and the output commands follow the sign-in state.
    _authSubscription = widget.auth.signedInChanges.listen((signedIn) {
      if (signedIn) {
        _sensorFeed.start();
        _devices.start();
        _commands.start();
      } else {
        _sensorFeed.stop();
        _devices.stop();
        _commands.stop();
      }
    });
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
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
