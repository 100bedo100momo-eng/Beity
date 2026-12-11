import 'package:flutter/material.dart';

import 'app_colors.dart';

ThemeData buildBaytnaTheme({bool dark = false}) {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: dark ? Brightness.dark : Brightness.light,
  ).copyWith(
    primary: AppColors.primary,
    onPrimary: Colors.white,
    secondary: AppColors.partner,
    surface: dark ? const Color(0xFF211B16) : AppColors.surface,
    onSurface: dark ? AppColors.cream : AppColors.ink,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? const Color(0xFF211B16) : AppColors.cream,
    fontFamily: 'Alexandria',
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(fontFamily: 'Alexandria'),
    appBarTheme: const AppBarTheme(centerTitle: false, elevation: 0),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xFF30271F) : AppColors.surface,
      border: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        borderSide: BorderSide(color: AppColors.line),
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
        borderSide: BorderSide(color: AppColors.line),
      ),
    ),
    cardTheme: CardTheme(
      color: dark ? const Color(0xFF30271F) : AppColors.surface,
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: dark ? const Color(0xFF211B16) : AppColors.surface,
      indicatorColor: AppColors.primary.withValues(alpha: .14),
      labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
    ),
  );
}
