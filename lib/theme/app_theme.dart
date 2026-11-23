import 'package:flutter/material.dart';

/// Product theme for Smart Lab: the lab read like the phone's weather app.
///
/// Home opens on a "sky" panel in university blue that tells the room's
/// state and temperature at a glance, and turns red only on real danger.
/// Everything below it is white rounded cards on a cool grey ground with
/// deep navy ink. A tinted card means a device is on. Red, amber and green
/// are reserved for status. Sizes follow a readable scale (body 16+, touch
/// targets 48+).
///
/// The dark theme is the same structure at night: a deep navy sky and slate
/// cards.
class AppTheme {
  const AppTheme._();

  // --- Accent -------------------------------------------------------------
  // University light blue. [accentLight] fills controls; text on white uses
  // [accentInk], which is deep enough for 4.5:1.
  static const Color accentLight = Color(0xFF1E9BE0);
  static const Color accentInk = Color(0xFF1679B3);
  static const Color accentDark = Color(0xFF5BB4EE);

  // --- Sky ----------------------------------------------------------------
  // The Home panel. Calm is blue; danger is red. Night is the dark theme.
  static const List<Color> skyCalm = [Color(0xFF1A6FB8), Color(0xFF2585D0)];
  static const List<Color> skyNight = [Color(0xFF0F3A63), Color(0xFF1B5C92)];
  static const List<Color> skyDanger = [Color(0xFFB3261E), Color(0xFFC93A2F)];

  // --- Arrival board (Schedule) ---------------------------------------------
  static const Color boardNavy = Color(0xFF0D2340);
  static const Color boardLine = Color(0xFF1E3A5F);
  static const Color boardAmber = Color(0xFFFFC83D);
  static const Color boardMuted = Color(0xFFB8CCE0);

  // --- Neutral layers -----------------------------------------------------
  static const Color groundLight = Color(0xFFF4F6F9);
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color raisedLight = Color(0xFFEEF1F5);
  static const Color lineLight = Color(0xFFE2E7EE);
  static const Color textLight = Color(0xFF14304D);
  static const Color mutedLight = Color(0xFF5B6B7C);

  // Night: deep navy ground, slate-blue cards a clear step lighter.
  static const Color groundDark = Color(0xFF0B1622);
  static const Color surfaceDark = Color(0xFF15212F);
  static const Color raisedDark = Color(0xFF1F2D3E);
  static const Color lineDark = Color(0xFF2A3A4D);
  static const Color textDark = Color(0xFFEFF4F9);
  static const Color mutedDark = Color(0xFFA5B3C3);

  // --- Status ---------------------------------------------------------------
  static const Color safeGreen = Color(0xFF1F9D55);
  static const Color dangerRed = Color(0xFFC62828);

  /// The colour of a dashed "something happens here" line on a chart.
  static const Color thresholdRed = Color(0xFFD9342B);

  // --- Category hues -----------------------------------------------------
  // Colour that tells kinds of things apart (temperature is orange, humidity
  // blue, ...) so a page is not all one blue. Never used for status: red,
  // amber and green stay reserved for normal / warning / critical.
  // Light shades are deep enough for icons on white; dark shades are lifted
  // so they glow on slate.

  static Color hue(BuildContext context, AppHue hue) {
    final dark = _isDark(context);
    return switch (hue) {
      AppHue.orange => dark ? const Color(0xFFFB923C) : const Color(0xFFEA580C),
      AppHue.blue => dark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7),
      AppHue.rose => dark ? const Color(0xFFFB7185) : const Color(0xFFE11D48),
      AppHue.purple => dark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED),
      AppHue.yellow => dark ? const Color(0xFFFACC15) : const Color(0xFFCA8A04),
      AppHue.teal => dark ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488),
      AppHue.indigo => dark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5),
      AppHue.pink => dark ? const Color(0xFFF472B6) : const Color(0xFFDB2777),
    };
  }

  /// The hue for a sensor, by its label.
  static Color sensorHue(BuildContext context, String label) {
    final l = label.toLowerCase();
    final h = l.contains('temp')
        ? AppHue.orange
        : l.contains('humid')
        ? AppHue.blue
        : l.contains('smoke')
        ? AppHue.rose
        : l.contains('occup')
        ? AppHue.purple
        : l.contains('light')
        ? AppHue.yellow
        : AppHue.teal;
    return hue(context, h);
  }

  /// Cards are soft and borderless, so the radius carries the shape.
  static const double radius = 20;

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

  /// Label for section headings and control labels. Sentence case at a
  /// readable size: small spaced capitals are hard to read for older eyes.
  static TextStyle label(BuildContext context) => TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    letterSpacing: 0,
    color: muted(context),
  );

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    // Text-safe blue on white; the lighter sky blue at night.
    final accent = isLight ? accentInk : accentDark;
    final onSurface = isLight ? textLight : textDark;
    final surface = isLight ? surfaceLight : surfaceDark;
    final ground = isLight ? groundLight : groundDark;
    final muted = isLight ? mutedLight : mutedDark;
    final line = isLight ? lineLight : lineDark;
    final raised = isLight ? raisedLight : raisedDark;
    // The dark accent is a light sky blue, so text on it must be dark.
    final onAccent = isLight ? Colors.white : groundDark;

    final scheme =
        ColorScheme.fromSeed(
          seedColor: accentLight,
          brightness: brightness,
        ).copyWith(
          primary: accent,
          onPrimary: onAccent,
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

    // Readable scale (14 / 16 / 17 / 18 / 22 / 26): body text never drops
    // below 16 and the smallest secondary text is 14, so the app stays usable
    // for older staff without changing their phone settings.
    final text = base.textTheme
        .copyWith(
          // The large two-line page title on Home.
          headlineMedium: base.textTheme.headlineMedium?.copyWith(
            fontSize: 32,
            height: 1.15,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.8,
          ),
          headlineSmall: base.textTheme.headlineSmall?.copyWith(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
          titleLarge: base.textTheme.titleLarge?.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
          titleMedium: base.textTheme.titleMedium?.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.1,
          ),
          titleSmall: base.textTheme.titleSmall?.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
          ),
          bodyLarge: base.textTheme.bodyLarge?.copyWith(
            fontSize: 17,
            height: 1.5,
          ),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(
            fontSize: 16,
            height: 1.5,
          ),
          bodySmall: base.textTheme.bodySmall?.copyWith(
            fontSize: 14,
            height: 1.45,
          ),
          labelLarge: base.textTheme.labelLarge?.copyWith(
            fontSize: 16,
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
        // No outline: white on soft grey is enough to separate a card.
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: EdgeInsets.zero,
        minVerticalPadding: 14,
        iconColor: muted,
        titleTextStyle: text.bodyLarge?.copyWith(
          fontWeight: FontWeight.w600,
          color: onSurface,
        ),
        subtitleTextStyle: text.bodySmall?.copyWith(color: muted),
      ),
      // Fully rounded chips, matching the reference's room switcher.
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: surface,
        selectedColor: accent,
        checkmarkColor: onAccent,
        showCheckmark: false,
        shape: const StadiumBorder(),
        side: BorderSide.none,
        labelStyle: text.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: onSurface,
        ),
        secondaryLabelStyle: text.bodyMedium?.copyWith(
          fontWeight: FontWeight.w600,
          color: onAccent,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 15,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: accent, width: 2),
        ),
        labelStyle: TextStyle(fontSize: 16, color: muted),
        floatingLabelStyle: TextStyle(fontSize: 15, color: accent),
        hintStyle: TextStyle(fontSize: 16, color: muted),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: onAccent,
          disabledBackgroundColor: raised,
          minimumSize: const Size.fromHeight(54),
          elevation: 0,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: onSurface,
          backgroundColor: surface,
          minimumSize: const Size.fromHeight(54),
          side: BorderSide(color: line),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      // Icon-led bar sharing the page ground, as in the reference.
      navigationBarTheme: NavigationBarThemeData(
        height: 80,
        elevation: 0,
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        // A filled pill behind the selected icon, so the current tab is
        // obvious without relying on a subtle colour change.
        indicatorColor: isLight
            ? const Color(0xFFD6EEFB)
            : accentDark.withValues(alpha: 0.24),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 26,
            color: states.contains(WidgetState.selected) ? onSurface : muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 14,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? onSurface : muted,
          ),
        ),
      ),
      // Solid, high-contrast tooltips: the default is translucent and small,
      // which is unreadable over busy content.
      tooltipTheme: TooltipThemeData(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        margin: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: isLight ? textLight : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: TextStyle(
          fontSize: 15,
          height: 1.4,
          color: isLight ? Colors.white : groundDark,
        ),
      ),
      dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? (isLight ? const Color(0xFFF4F5F7) : const Color(0xFF64748B))
              : Colors.white,
        ),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return isLight ? const Color(0xFFE9ECF1) : raisedDark;
          }
          return states.contains(WidgetState.selected)
              ? accent
              : (isLight ? const Color(0xFFCBD2DC) : lineDark);
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        // A power symbol on the knob, so the switch reads as on/off for a
        // device rather than a generic setting.
        thumbIcon: WidgetStateProperty.resolveWith(
          (states) => Icon(
            Icons.power_settings_new,
            size: 16,
            color: states.contains(WidgetState.selected) ? accent : muted,
          ),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: accent,
        inactiveTrackColor: isLight ? const Color(0xFFDDE3EB) : raisedDark,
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
          fontSize: 16,
          color: isLight ? Colors.white : onSurface,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titleTextStyle: text.titleMedium,
        contentTextStyle: text.bodyMedium?.copyWith(color: muted),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        showDragHandle: true,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        linearTrackColor: isLight ? const Color(0xFFDDE3EB) : raisedDark,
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

/// Category colours; see [AppTheme.hue].
enum AppHue { orange, blue, rose, purple, yellow, teal, indigo, pink }
