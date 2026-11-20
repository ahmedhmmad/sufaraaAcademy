import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'brand.dart';

/// سمة التطبيق من رموز الهوية فقط، وخط Tajawal (الأحجام من برومبت التصميم: 22/18/16/13).
ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: const ColorScheme.light(
      primary: Brand.navy,
      onPrimary: Brand.white,
      secondary: Brand.gold,
      onSecondary: Brand.navy,
      surface: Brand.white,
      onSurface: Brand.ink,
      error: Color(0xFFB91C1C),
      outline: Brand.line,
    ),
    scaffoldBackgroundColor: Brand.paper,
    fontFamily: GoogleFonts.tajawal().fontFamily,
  );
  final TextTheme text = base.textTheme.apply(bodyColor: Brand.ink, displayColor: Brand.navy);
  return base.copyWith(
    textTheme: text.copyWith(
      titleLarge: text.titleLarge?.copyWith(fontSize: 22, height: 30 / 22, fontWeight: FontWeight.w700, color: Brand.navy),
      titleMedium: text.titleMedium?.copyWith(fontSize: 18, height: 26 / 18, fontWeight: FontWeight.w700, color: Brand.navy),
      bodyLarge: text.bodyLarge?.copyWith(fontSize: 16, height: 24 / 16),
      bodyMedium: text.bodyMedium?.copyWith(fontSize: 15, height: 22 / 15),
      bodySmall: text.bodySmall?.copyWith(fontSize: 13, height: 18 / 13, color: Brand.inkMuted),
    ),
    dividerColor: Brand.line,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Brand.white,
      labelStyle: const TextStyle(color: Brand.goldText),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Brand.line)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Brand.line)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Brand.gold, width: 1.5)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: Brand.navy),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Brand.gold, linearTrackColor: Brand.navyLight),
  );
}
