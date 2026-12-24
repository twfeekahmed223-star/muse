import 'package:flutter/material.dart';

/// Clean Modern WhatsApp Light Theme (White + Soft Gray + Emerald)
class AppColors {
  static const bg = Color(0xFFFFFFFF);
  static const surfaceGray = Color(0xFFF0F2F5);
  static const card = Color(0xFFF7F8FA);
  static const chatCanvas = Color(0xFFEFEAE2);
  static const border = Color(0xFFE5E7EB);
  static const emerald = Color(0xFF00A884);
  static const emeraldDark = Color(0xFF008069);
  static const outgoingBubble = Color(0xFFD9FDD3);
  static const incomingBubble = Color(0xFFFFFFFF);
  static const museAccent = Color(0xFF0F766E);
  static const textPrimary = Color(0xFF111B21);
  static const textSecondary = Color(0xFF667781);
  static const checkBlue = Color(0xFF53BDEB);
  static const checkGray = Color(0xFF8696A0);
  static const badgeRed = Color(0xFFEF4444);
  static const badgeAmber = Color(0xFFD97706);
  static const badgeBlue = Color(0xFF0284C7);
}

ThemeData buildMuseTheme() {
  return ThemeData(
    brightness: Brightness.light,
    useMaterial3: true,
    scaffoldBackgroundColor: AppColors.bg,
    colorScheme: const ColorScheme.light(
      primary: AppColors.emerald,
      secondary: AppColors.emeraldDark,
      surface: AppColors.bg,
      onPrimary: Colors.white,
      onSurface: AppColors.textPrimary,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.bg,
      foregroundColor: AppColors.textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: AppColors.textPrimary,
        fontSize: 19,
        fontWeight: FontWeight.w700,
      ),
    ),
    cardTheme: CardThemeData(
      color: AppColors.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border, width: 1),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.border,
      thickness: 0.8,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surfaceGray,
      hintStyle: const TextStyle(color: AppColors.textSecondary, fontSize: 14),
      labelStyle: const TextStyle(color: AppColors.textSecondary),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.emerald, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.emerald,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.emeraldDark,
        side: const BorderSide(color: AppColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: AppColors.emerald,
      foregroundColor: Colors.white,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.surfaceGray,
      selectedColor: const Color(0xFFD9FDD3),
      labelStyle: const TextStyle(color: AppColors.textPrimary, fontSize: 12.5),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
}
