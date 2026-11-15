import 'dart:async';

import 'package:flutter/material.dart';

import '../data/app_auth.dart';
import '../widgets/app_logo.dart';
import 'login_screen.dart';
import 'main_shell.dart';

/// Brief launch screen. One authored moment: the mark settles, the wordmark
/// follows, then the app moves on: straight to Home when the last sign-in
/// was kept, otherwise to the sign-in page.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _ready = false; // the logo has had its moment
  bool? _signedIn; // null until the saved session has been checked

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
    )..forward();
    Timer(const Duration(milliseconds: 1700), () {
      _ready = true;
      _moveOn();
    });
    // Checked after the first frame, when the auth scope is reachable.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final auth = AuthScope.of(context);
      try {
        _signedIn = await auth.hasSavedSession();
      } catch (error) {
        // Whatever went wrong, the sign-in page is a safe place to land;
        // never leave the person stuck on the logo.
        debugPrint('Could not check the saved sign-in: $error');
        _signedIn = false;
      }
      _moveOn();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Leaves once both the logo animation and the session check are done.
  void _moveOn() {
    final signedIn = _signedIn;
    if (!mounted || !_ready || signedIn == null) return;
    _ready = false; // only once
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, _, _) =>
            signedIn ? const MainShell() : const LoginScreen(),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final mark = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.7, curve: Curves.easeOutCubic),
    );
    final word = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.25, 1, curve: Curves.easeOutCubic),
    );

    return Scaffold(
      backgroundColor: scheme.surface,
      // Scrollable so a short window or large text never overflows.
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FadeTransition(
                opacity: mark,
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.92, end: 1).animate(mark),
                  child: const AppLogo(size: 88),
                ),
              ),
              const SizedBox(height: 22),
              FadeTransition(
                opacity: word,
                child: Column(
                  children: [
                    Text(
                      'Lab Monitoring System',
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Smart Lab Administrator',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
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
