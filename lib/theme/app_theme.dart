import 'package:flutter/material.dart';

/// Product theme for Smart Lab Administrator.
///
/// Console surface: a near-black ground with cards that lift by being lighter
/// rather than by carrying a border, one blue accent reserved for selection and
/// progress, and semantic status colour kept separate from that accent so a
/// red row always means something is wrong.
///
/// The light theme is the same structure inverted, so the app stays readable
/// for anyone whose phone is not in dark mode.
class AppTheme {
  const AppTheme._();

  // --- Accent -------------------------------------------------------------
  // One accent, used for primary actions, selection, and progress only.
  static const Color accentLight = Color(0xFF2563EB);
  static const Color accentDark = Color(0xFF3B82F6);

  // --- Neutral layers -----------------------------------------------------
  // Cards sit *above* the ground: lighter in dark, white in light.
  static const Color groundLight = Color(0xFFF2F4F7);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color raisedLight = Color(0xFFE9EDF3);
  static const Color lineLight = Color(0xFFE1E6ED);
  static const Color textLight = Color(0xFF111827);
  static const Color mutedLight = Color(0xFF6B7482);

  static const Color groundDark = Color(0xFF0D0F12);
  static const Color surfaceDark = Color(0xFF151A21);
  static const Color raisedDark = Color(0xFF1B2129);
  static const Color lineDark = Color(0xFF212932);
  static const Color textDark = Color(0xFFEEF1F5);
  static const Color mutedDark = Color(0xFF7B8493);

  /// Cards are soft and borderless, so the radius carries the shape.
  static const double radius = 16;

  /// Smaller tiles inside a card.
  static const double radiusSmall = 14;

  static const double pagePadding = 16;

  static bool _isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color line(BuildContext context) =>
      _isDark(context) ? lineDark : lineLight;

  static Color muted(BuildContext context) =>
      _isDark(context) ? mutedDark : mutedLight;

  /// The page background sitting *behind* the cards.
  static Color ground(BuildContext context) =>
      _isDark(context) ? groundDark : groundLight;

  /// A tile nested inside a card, one step further from the ground.
  static Color raised(BuildContext context) =>
      _isDark(context) ? raisedDark : raisedLight;

  /// Kept for callers that still ask for the old chrome layer.
  static Color chrome(BuildContext context) => raised(context);

  /// Small uppercase label for section headings and control labels.
  static TextStyle label(BuildContext context) => TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.8,
    color: muted(context),
  );

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final accent = isLight ? accentLight : accentDark;
    final onSurface = isLight ? textLight : textDark;
    final surface = isLight ? surfaceLight : surfaceDark;
    final ground = isLight ? groundLight : groundDark;
    final muted = isLight ? mutedLight : mutedDark;
    final line = isLight ? lineLight : lineDark;
    final raised = isLight ? raisedLight : raisedDark;

    final scheme =
        ColorScheme.fromSeed(
          seedColor: accentLight,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: Colors.white,
          surface: surface,
          onSurface: onSurface,
          onSurfaceVariant: muted,
          outlineVariant: line,
          outline: line,
          surfaceContainerLowest: ground,
          surfaceContainer: surface,
          surfaceContainerHighest: raised,
        );

    final base = ThemeData(colorScheme: scheme, useMaterial3: true);

    // Fixed scale. The header is the one large moment; everything else stays
    // close together so a dense page does not turn into noise.
    final text = base.textTheme
        .copyWith(
          headlineSmall: base.textTheme.headlineSmall?.copyWith(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
          ),
          titleLarge: base.textTheme.titleLarge?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
          titleMedium: base.textTheme.titleMedium?.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
          titleSmall: base.textTheme.titleSmall?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
          bodyLarge: base.textTheme.bodyLarge?.copyWith(
            fontSize: 15,
            height: 1.45,
          ),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(
            fontSize: 14,
            height: 1.45,
          ),
          bodySmall: base.textTheme.bodySmall?.copyWith(
            fontSize: 12.5,
            height: 1.4,
          ),
          labelLarge: base.textTheme.labelLarge?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0,
          ),
        )
        .apply(bodyColor: onSurface, displayColor: onSurface);

    return base.copyWith(
      textTheme: text,
      scaffoldBackgroundColor: ground,
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        // The bar shares the ground so the header reads as part of the page.
        backgroundColor: ground,
        surfaceTintColor: Colors.transparent,
        foregroundColor: onSurface,
        titleTextStyle: text.titleMedium?.copyWith(color: onSurface),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: EdgeInsets.zero,
        minVerticalPadding: 12,
        iconColor: muted,
        titleTextStyle: text.bodyLarge?.copyWith(
          fontWeight: FontWeight.w600,
          color: onSurface,
        ),
        subtitleTextStyle: text.bodySmall?.copyWith(color: muted),
      ),
      // Fully rounded chips, matching the reference's room switcher.
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: isLight ? raisedLight : const Color(0xFF171C23),
        selectedColor: accent,
        checkmarkColor: Colors.white,
        showCheckmark: false,
        shape: const StadiumBorder(),
        side: BorderSide.none,
        labelStyle: text.bodySmall?.copyWith(
          fontWeight: FontWeight.w500,
          color: muted,
        ),
        secondaryLabelStyle: text.bodySmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 15,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: accent, width: 2),
        ),
        labelStyle: TextStyle(fontSize: 14, color: muted),
        floatingLabelStyle: TextStyle(fontSize: 13, color: accent),
        hintStyle: TextStyle(fontSize: 14, color: muted.withValues(alpha: 0.8)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          disabledBackgroundColor: raised,
          minimumSize: const Size.fromHeight(48),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: onSurface,
          backgroundColor: surface,
          minimumSize: const Size.fromHeight(48),
          side: BorderSide.none,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      // Icon-led bar sharing the page ground, as in the reference.
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        elevation: 0,
        backgroundColor: ground,
        surfaceTintColor: Colors.transparent,
        indicatorColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 23,
            color: states.contains(WidgetState.selected) ? onSurface : muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 10.5,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? onSurface : muted,
          ),
        ),
      ),
      dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? (isLight ? const Color(0xFFF4F5F7) : const Color(0xFF3A4049))
              : Colors.white,
        ),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return isLight ? const Color(0xFFE9ECF1) : const Color(0xFF20262E);
          }
          return states.contains(WidgetState.selected)
              ? accent
              : (isLight ? const Color(0xFFCBD2DC) : const Color(0xFF2A323D));
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: accent,
        inactiveTrackColor: isLight
            ? const Color(0xFFDDE3EB)
            : const Color(0xFF222933),
        thumbColor: Colors.white,
        trackHeight: 6,
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 9,
          elevation: 2,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isLight ? const Color(0xFF1F252E) : raised,
        contentTextStyle: TextStyle(
          fontSize: 14,
          color: isLight ? Colors.white : onSurface,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        titleTextStyle: text.titleMedium,
        contentTextStyle: text.bodyMedium?.copyWith(color: muted),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        showDragHandle: true,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        linearTrackColor: isLight
            ? const Color(0xFFDDE3EB)
            : const Color(0xFF222933),
        color: accent,
        linearMinHeight: 6,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: accent,
        selectionColor: accent.withValues(alpha: 0.22),
        selectionHandleColor: accent,
      ),
      splashFactory: InkSparkle.splashFactory,
    );
  }
}
