import 'package:flutter/material.dart';

import '../data/app_auth.dart';
import '../theme/app_theme.dart';
import '../widgets/app_logo.dart';
import 'main_shell.dart';

/// Sign-in screen with inline field validation and a submitting state.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _rememberMe = true;
  bool _submitting = false;

  /// Shown above the button when Firebase refuses the sign-in.
  String? _authError;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    // The keyboard's Done key can call this while a sign-in is running.
    if (_submitting) return;
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _submitting = true;
      _authError = null;
    });
    try {
      await AuthScope.of(context).signIn(
        _emailController.text.trim(),
        _passwordController.text,
        remember: _rememberMe,
      );
    } on SignInFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _authError = e.message;
      });
      return;
    }
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, _, _) => const MainShell(),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  String? _validateEmail(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Enter your work email address.';
    if (!text.contains('@') || !text.contains('.')) {
      return 'That does not look like an email address.';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    final text = value ?? '';
    if (text.isEmpty) return 'Enter your password.';
    if (text.length < 6) return 'Passwords are at least 6 characters.';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = AppTheme.muted(context);

    // The whole page scrolls as one column so the header can never push the
    // form out of reach on a short screen or when the keyboard opens.
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                children: [
                  _BrandHeader(compact: constraints.maxHeight < 700),
                  // The form card overlaps the header's lower edge, so the
                  // page reads as one piece instead of a logo above a box.
                  Transform.translate(
                    offset: const Offset(0, -56),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Card(
                            elevation: 8,
                            shadowColor: Colors.black.withValues(alpha: 0.18),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                22,
                                24,
                                22,
                                22,
                              ),
                              child: Form(
                                key: _formKey,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      'Sign in',
                                      style: theme.textTheme.titleLarge,
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      'Welcome back.',
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(color: muted),
                                    ),
                                    const SizedBox(height: 22),
                                    Text(
                                      'Email',
                                      style: AppTheme.label(context),
                                    ),
                                    const SizedBox(height: 6),
                                    TextFormField(
                                      controller: _emailController,
                                      keyboardType: TextInputType.emailAddress,
                                      textInputAction: TextInputAction.next,
                                      autofillHints: const [
                                        AutofillHints.email,
                                      ],
                                      validator: _validateEmail,
                                      decoration: const InputDecoration(
                                        hintText: 'you@university.edu',
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    Text(
                                      'Password',
                                      style: AppTheme.label(context),
                                    ),
                                    const SizedBox(height: 6),
                                    TextFormField(
                                      controller: _passwordController,
                                      obscureText: _obscurePassword,
                                      textInputAction: TextInputAction.done,
                                      autofillHints: const [
                                        AutofillHints.password,
                                      ],
                                      validator: _validatePassword,
                                      onFieldSubmitted: (_) => _signIn(),
                                      decoration: InputDecoration(
                                        hintText: 'Enter your password',
                                        suffixIcon: IconButton(
                                          tooltip: _obscurePassword
                                              ? 'Show'
                                              : 'Hide',
                                          iconSize: 19,
                                          color: muted,
                                          icon: Icon(
                                            _obscurePassword
                                                ? Icons.visibility_outlined
                                                : Icons.visibility_off_outlined,
                                          ),
                                          onPressed: () => setState(
                                            () => _obscurePassword =
                                                !_obscurePassword,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Row(
                                      children: [
                                        SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: Checkbox(
                                            value: _rememberMe,
                                            visualDensity:
                                                VisualDensity.compact,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            onChanged: (value) => setState(
                                              () =>
                                                  _rememberMe = value ?? false,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: GestureDetector(
                                            onTap: () => setState(
                                              () => _rememberMe = !_rememberMe,
                                            ),
                                            child: Text(
                                              'Keep me signed in',
                                              style: theme.textTheme.bodyMedium,
                                            ),
                                          ),
                                        ),
                                        TextButton(
                                          onPressed: () =>
                                              _showResetHelp(context),
                                          child: const Text('Forgot?'),
                                        ),
                                      ],
                                    ),
                                    if (_authError != null) ...[
                                      const SizedBox(height: 12),
                                      Text(
                                        _authError!,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(color: scheme.error),
                                      ),
                                    ],
                                    const SizedBox(height: 18),
                                    FilledButton(
                                      onPressed: _submitting ? null : _signIn,
                                      child: _submitting
                                          ? SizedBox(
                                              width: 19,
                                              height: 19,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2.2,
                                                color: scheme.onPrimary,
                                              ),
                                            )
                                          : const Text('Sign in'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Emails a link to set a new password; the person opens it, chooses a
  /// password, and signs in with it.
  Future<void> _showResetHelp(BuildContext context) async {
    final auth = AuthScope.of(context);
    final email = TextEditingController(text: _emailController.text.trim());
    final send = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reset password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'We email you a link. Open it, choose a new password, then '
              'sign in with it.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Your email'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Send link'),
          ),
        ],
      ),
    );
    final address = email.text.trim();
    email.dispose();
    if (send != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await auth.sendPasswordReset(address);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'If $address has an account, a link is on its way. Check the '
            'inbox and spam.',
          ),
        ),
      );
    } on SignInFailure catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }
}

/// The top of the sign-in screen: a block of the brand colour carrying the
/// logo and the app name, which the form card then overlaps.
///
/// Kept to a name and a four-word line: a sign-in screen is a door, not a
/// billboard, so nothing here pushes the form off the first screen.
class _BrandHeader extends StatelessWidget {
  const _BrandHeader({required this.compact});

  /// Tightens the spacing when vertical room is short.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final deep = Color.lerp(primary, Colors.black, 0.35)!;
    final top = MediaQuery.paddingOf(context).top;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [primary, deep],
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(32)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Two soft rings for depth, so the block is not a flat slab.
          Positioned(
            right: -60,
            top: -40,
            child: _Ring(size: 200, alpha: 0.10),
          ),
          Positioned(
            left: -50,
            bottom: 10,
            child: _Ring(size: 140, alpha: 0.07),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              top + (compact ? 28 : 48),
              24,
              compact ? 76 : 92,
            ),
            child: Center(
              child: Column(
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: const AppLogo(size: 62),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Laboratory System',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Safe labs, at a glance',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Ring extends StatelessWidget {
  const _Ring({required this.size, required this.alpha});

  final double size;
  final double alpha;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withValues(alpha: alpha),
          width: 28,
        ),
      ),
    );
  }
}
