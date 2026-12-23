import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'data/app_auth.dart';
import 'data/lab_cloud.dart';
import 'data/phone_alerts.dart';
import 'firebase_options.dart';
import 'screens/splash_screen.dart';
import 'state/lab_state.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  if (kIsWeb) {
    // In a browser each tab keeps its own sign-in, so one tab can be the
    // technician and another the administrator during a demonstration.
    // Closing the tab signs it out.
    await FirebaseAuth.instance.setPersistence(Persistence.SESSION);
  }
  // Not awaited: the app opens at once.
  unawaited(PhoneAlerts.setUp());
  final state = LabState();
  final cloud = LabCloud(state);
  state.backend = cloud;
  runApp(LaboratoryApp(auth: FirebaseAppAuth(), state: state, cloud: cloud));
}

/// Root of the Laboratory System app.
///
/// Without a [cloud] it shows only what the caller put in [state], which is
/// how the tests and the layout preview run without Firebase.
class LaboratoryApp extends StatefulWidget {
  const LaboratoryApp({
    super.key,
    required this.auth,
    required this.state,
    this.cloud,
  });

  final AppAuth auth;
  final LabState state;
  final LabCloud? cloud;

  @override
  State<LaboratoryApp> createState() => _LaboratoryAppState();
}

class _LaboratoryAppState extends State<LaboratoryApp> {
  StreamSubscription<bool>? _authSubscription;

  @override
  void initState() {
    super.initState();
    // Firestore only answers signed-in people, so the cloud follows sign-in.
    _authSubscription = widget.auth.signedInChanges.listen((signedIn) {
      final account = widget.auth.account;
      if (signedIn && account != null) {
        widget.cloud?.start(account.id);
      } else {
        widget.cloud?.stop();
      }
    });
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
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
        state: widget.state,
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: widget.state.themeMode,
          builder: (context, themeMode, _) => MaterialApp(
            title: 'Laboratory System',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: themeMode,
            home: const SplashScreen(),
            builder: (context, child) {
              // Honour the phone's large-text setting. Never shrink below the
              // designed size, and allow up to 1.6x before layouts would break.
              final scale = MediaQuery.textScalerOf(context)
                  .clamp(minScaleFactor: 1.0, maxScaleFactor: 1.6);
              final size = MediaQuery.sizeOf(context);
              // A phone held sideways uses its whole width (the week, the
              // camera); only a big screen keeps the phone's column.
              final phoneSideways =
                  size.width > size.height && size.shortestSide < 600;
              return MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: scale),
                // Keeps a phone's column in Chrome on a laptop, so the
                // alarm's photo cannot push its button off the screen.
                child: ColoredBox(
                  color: AppTheme.ground(context),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: phoneSideways ? double.infinity : 520,
                      ),
                      child: child!,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
