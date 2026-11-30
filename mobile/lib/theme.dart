import 'package:flutter/material.dart';

class MoonColors {
  static const primary = Color(0xFFE0577F); // MoonTime pink (Figure 3.6)
  static const primaryDark = Color(0xFFC23E66);
  static const blush = Color(0xFFFDE4EB);
  static const blushStrong = Color(0xFFF7C6D4);
  static const fertile = Color(0xFFE3E0FA); // lilac fertile window
  static const fertileBorder = Color(0xFF8C82D9);
  static const ink = Color(0xFF1F1A1C);
  static const muted = Color(0xFF7A6E73);
  static const card = Color(0xFFF6F2F3);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: MoonColors.primary, primary: MoonColors.primary);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.white,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: MoonColors.ink,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: MoonColors.ink),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: MoonColors.primary,
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: MoonColors.blush.withValues(alpha: 0.5),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
    ),
    chipTheme: const ChipThemeData(
      selectedColor: MoonColors.blushStrong,
      side: BorderSide(color: Color(0xFFEDE3E6)),
      showCheckmark: false,
    ),
  );
}
