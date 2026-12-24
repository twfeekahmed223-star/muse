import 'package:flutter/material.dart';

class AppColors {
  static const bg = Color(0xFF0B141A);
  static const surface = Color(0xFF111B21);
  static const appBar = Color(0xFF1F2C34);
  static const card = Color(0xFF182229);
  static const border = Color(0xFF233138);
  static const emerald = Color(0xFF00A884);
  static const emeraldDark = Color(0xFF005C4B);
  static const museViolet = Color(0xFF7C6CF6);
  static const museBubble = Color(0xFF1A2536);
  static const otherBubble = Color(0xFF202C33);
  static const textPrimary = Color(0xFFE9EDEF);
  static const textSecondary = Color(0xFF8696A0);
  static const usBlue = Color(0xFF38BDF8);
  static const warning = Color(0xFFF59E0B);
}

ThemeData buildMuseTheme() {
  return ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    scaffoldBackgroundColor: AppColors.bg,
    colorScheme: const ColorScheme.dark(
      primary: AppColors.emerald,
      secondary: AppColors.museViolet,
      surface: AppColors.surface,
      onPrimary: Color(0xFF0B141A),
      onSurface: AppColors.textPrimary,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.appBar,
      foregroundColor: AppColors.textPrimary,
      elevation: 0,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: AppColors.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border, width: 1),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.card,
      hintStyle: const TextStyle(color: AppColors.textSecondary),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.emerald, width: 1.5),
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: AppColors.emerald,
      foregroundColor: Color(0xFF0B141A),
    ),
  );
}
