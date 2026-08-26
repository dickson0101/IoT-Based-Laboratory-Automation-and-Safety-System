import 'package:flutter/material.dart';

import 'screens/splash_screen.dart';
import 'state/lab_state.dart';
import 'theme/app_theme.dart';

void main() {
  runApp(const SmartLabApp());
}

/// Root of the Smart Lab Administrator app.
class SmartLabApp extends StatefulWidget {
  const SmartLabApp({super.key});

  @override
  State<SmartLabApp> createState() => _SmartLabAppState();
}

class _SmartLabAppState extends State<SmartLabApp> {
  /// Created once and kept for the life of the app, so every screen shares it.
  final LabState _labState = LabState();

  @override
  void dispose() {
    _labState.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // LabScope sits above MaterialApp so that screens pushed onto the
    // navigator can reach the shared state as well as the tabs inside the
    // shell.
    return LabScope(
      state: _labState,
      child: MaterialApp(
        title: 'Smart Lab Administrator',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        // The console look is the design; a monitoring wall is dark. Light
        // stays built and correct for anyone who needs it, but the app does
        // not open white just because the phone is set that way.
        themeMode: ThemeMode.dark,
        home: const SplashScreen(),
        builder: (context, child) {
          // Cap text scaling so layouts stay free of overflow at large font
          // settings.
          final scale = MediaQuery.textScalerOf(context)
              .clamp(minScaleFactor: 0.9, maxScaleFactor: 1.3);
          return MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: scale),
            child: child!,
          );
        },
      ),
    );
  }
}
