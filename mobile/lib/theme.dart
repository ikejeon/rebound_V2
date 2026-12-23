import 'package:flutter/material.dart';

/// The colors of a message: its background, and text or icons on it.
typedef Tone = ({Color surface, Color text});

/// Colors with a meaning, chosen for each brightness.
class ReboundTones extends ThemeExtension<ReboundTones> {
  final Tone avoid;
  final Tone check;
  final Tone clear;
  final Tone neutral;
  final Color mutedText;
  final Color outline;
  const ReboundTones._({
    required this.avoid,
    required this.check,
    required this.clear,
    required this.neutral,
    required this.mutedText,
    required this.outline,
  });

  static const light = ReboundTones._(
    avoid: (surface: Color(0xFFFFE4DA), text: Color(0xFF8C2F0E)),
    check: (surface: Color(0xFFFFF0D0), text: Color(0xFF714600)),
    clear: (surface: Color(0xFFDFF1E4), text: Color(0xFF17573A)),
    neutral: (surface: Color(0xFFE8EEE5), text: Color(0xFF203C35)),
    mutedText: Color(0xFF59645D),
    outline: Color(0xFFE1E7E0),
  );
  static const dark = ReboundTones._(
    avoid: (surface: Color(0xFF50281A), text: Color(0xFFFFCDBB)),
    check: (surface: Color(0xFF46360F), text: Color(0xFFFFDF9E)),
    clear: (surface: Color(0xFF1C3D2B), text: Color(0xFFB9E8C9)),
    neutral: (surface: Color(0xFF26342E), text: Color(0xFFDCE7DF)),
    mutedText: Color(0xFFAEBAB2),
    outline: Color(0xFF35423C),
  );

  static ReboundTones of(BuildContext context) =>
      Theme.of(context).extension<ReboundTones>() ?? light;

  @override
  ReboundTones copyWith() => this;

  @override
  ReboundTones lerp(ReboundTones? other, double t) =>
      t < 0.5 || other == null ? this : other;
}

// Android's Material 3 stretch decoration distorts cards and text during a
// boundary drag, so every scrollable clamps instead of overscrolling.
class ReboundScrollBehavior extends MaterialScrollBehavior {
  const ReboundScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}

ThemeData reboundTheme([Brightness brightness = Brightness.light]) {
  final light = brightness == Brightness.light;
  final tones = light ? ReboundTones.light : ReboundTones.dark;
  final surface = light ? const Color(0xFFF7F8F4) : const Color(0xFF111916);
  final colors = ColorScheme.fromSeed(
    seedColor: const Color(0xFF203C35),
    brightness: brightness,
    surface: surface,
  );
  final heading = tones.neutral.text;
  final rounded = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(14),
  );
  final base = ThemeData(
    colorScheme: colors,
    extensions: [tones],
    scaffoldBackgroundColor: surface,
    textTheme: TextTheme(
      headlineLarge: TextStyle(
        fontSize: 32,
        height: 1.15,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        color: heading,
      ),
      headlineSmall: TextStyle(
        fontSize: 24,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: heading,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: heading,
      ),
      titleMedium: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      bodyLarge: const TextStyle(fontSize: 16, height: 1.45, letterSpacing: 0),
      bodyMedium: const TextStyle(fontSize: 15, height: 1.45, letterSpacing: 0),
      bodySmall: TextStyle(
        fontSize: 13,
        height: 1.4,
        letterSpacing: 0,
        color: tones.mutedText,
      ),
    ),
  );
  // Component styles start from the text theme, which carries the platform font.
  final buttonText = base.textTheme.titleMedium;
  return base.copyWith(
    appBarTheme: AppBarTheme(
      centerTitle: false,
      backgroundColor: surface,
      scrolledUnderElevation: 0,
      titleTextStyle: base.textTheme.titleLarge,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: light ? Colors.white : const Color(0xFF1A2420),
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: tones.outline),
      ),
    ),
    dividerTheme: DividerThemeData(color: tones.outline, space: 1),
    expansionTileTheme: const ExpansionTileThemeData(
      shape: Border(),
      collapsedShape: Border(),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: colors.outlineVariant),
      ),
      filled: true,
      fillColor: light ? Colors.white : const Color(0xFF1A2420),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 54),
        shape: rounded,
        textStyle: buttonText,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 52),
        shape: rounded,
        side: BorderSide(color: colors.outlineVariant),
        textStyle: buttonText,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: light ? Colors.white : const Color(0xFF161F1B),
      indicatorColor: tones.clear.surface,
    ),
    chipTheme: ChipThemeData(
      side: BorderSide(color: colors.outlineVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
