import 'package:flutter/material.dart';

abstract final class ReboundColors {
  static const ink = Color(0xFF203C35);
  static const surface = Color(0xFFF7F8F4);
  static const outline = Color(0xFFE1E7E0);
  static const mutedText = Color(0xFF59645D);
  static const summary = Color(0xFFE8EEE5);
  static const conflict = Color(0xFFFFE9D9);
  static const conflictText = Color(0xFF934312);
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

// Retained Rebound's light surfaces and rounded cards; replaced obsolete APIs.
ThemeData reboundTheme() {
  final colors = ColorScheme.fromSeed(
    seedColor: ReboundColors.ink,
    surface: ReboundColors.surface,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: colors.surface,
    appBarTheme: const AppBarTheme(
      centerTitle: false,
      backgroundColor: ReboundColors.surface,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: ReboundColors.outline),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      filled: true,
      fillColor: Colors.white,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontSize: 34,
        fontWeight: FontWeight.w700,
        letterSpacing: -1,
        color: ReboundColors.ink,
      ),
      headlineSmall: TextStyle(
        fontWeight: FontWeight.w600,
        color: ReboundColors.ink,
      ),
      bodyLarge: TextStyle(height: 1.5),
      bodyMedium: TextStyle(height: 1.45),
    ),
  );
}
