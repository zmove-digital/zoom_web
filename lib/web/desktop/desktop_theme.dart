import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/app_settings.dart';

/// Paleta do Painel Central desktop (tema escuro grafite).
class DesktopPalette {
  static const Color background = Color(0xFF111217);
  static const Color sidebar = Color(0xFF16181F);
  static const Color card = Color(0xFF1D2028);
  static const Color cardHover = Color(0xFF242832);
  static const Color border = Color(0xFF2C303C);
  static const Color text = Color(0xFFF4F5F9);
  static const Color muted = Color(0xFF9DA3B4);

  static const Color purple = Color(0xFF8B5CF6);
  static const Color blue = Color(0xFF3B82F6);
  static const Color green = Color(0xFF22C55E);
  static const Color red = Color(0xFFEF476F);
  static const Color turquoise = Color(0xFF2DD4BF);
  static const Color yellow = Color(0xFFFBBF24);
  static const Color orange = Color(0xFFF8961E);

  static const List<Color> chart = <Color>[
    purple,
    blue,
    turquoise,
    red,
    green,
    yellow,
    orange,
    Color(0xFFA78BFA),
    Color(0xFF60A5FA),
    Color(0xFFF472B6),
  ];
}

/// Tema escuro aplicado apenas ao shell desktop/web.
ThemeData buildDesktopTheme(AppSettings settings) {
  final ThemeData base = AppTheme.build(settings, Brightness.dark);
  final ColorScheme scheme = base.colorScheme.copyWith(
    surface: DesktopPalette.background,
    surfaceContainerLowest: const Color(0xFF0C0D11),
    surfaceContainerLow: DesktopPalette.sidebar,
    surfaceContainer: DesktopPalette.card,
    surfaceContainerHigh: DesktopPalette.cardHover,
    surfaceContainerHighest: DesktopPalette.card,
    onSurface: DesktopPalette.text,
    onSurfaceVariant: DesktopPalette.muted,
    outline: DesktopPalette.border,
    outlineVariant: DesktopPalette.border,
    primary: DesktopPalette.purple,
    onPrimary: Colors.white,
    secondary: DesktopPalette.blue,
    tertiary: DesktopPalette.turquoise,
    error: DesktopPalette.red,
  );
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: DesktopPalette.background,
    cardTheme: CardThemeData(
      elevation: 0,
      color: DesktopPalette.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: DesktopPalette.border),
      ),
      margin: EdgeInsets.zero,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: DesktopPalette.sidebar,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: DesktopPalette.border),
      ),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    dividerTheme: const DividerThemeData(color: DesktopPalette.border),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: DesktopPalette.sidebar,
      indicatorColor: DesktopPalette.purple.withValues(alpha: 0.22),
      elevation: 0,
    ),
  );
}
