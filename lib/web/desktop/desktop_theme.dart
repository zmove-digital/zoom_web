import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/app_settings.dart';

/// Tokens de superfície/texto do shell desktop, variáveis conforme o tema.
class DesktopPaletteData {
  const DesktopPaletteData({
    required this.background,
    required this.sidebar,
    required this.card,
    required this.cardHover,
    required this.border,
    required this.text,
    required this.muted,
  });

  final Color background;
  final Color sidebar;
  final Color card;
  final Color cardHover;
  final Color border;
  final Color text;
  final Color muted;
}

/// Paleta do Painel Central desktop (padrão escuro grafite, com variante clara).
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

  static const DesktopPaletteData dark = DesktopPaletteData(
    background: background,
    sidebar: sidebar,
    card: card,
    cardHover: cardHover,
    border: border,
    text: text,
    muted: muted,
  );

  static const DesktopPaletteData light = DesktopPaletteData(
    background: Color(0xFFF4F6FB),
    sidebar: Color(0xFFFFFFFF),
    card: Color(0xFFFFFFFF),
    cardHover: Color(0xFFEEF1F8),
    border: Color(0xFFE1E5F0),
    text: Color(0xFF171923),
    muted: Color(0xFF667085),
  );

  static DesktopPaletteData of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  /// Identifica se a tela está dentro do shell desktop/web (claro ou escuro).
  static bool isDesktopShell(BuildContext context) {
    final Color bg = Theme.of(context).scaffoldBackgroundColor;
    return bg == dark.background || bg == light.background;
  }
}

/// Tema aplicado ao shell desktop/web, respeitando claro/escuro.
ThemeData buildDesktopTheme(AppSettings settings, {bool dark = true}) {
  final ThemeData base = AppTheme.build(
    settings,
    dark ? Brightness.dark : Brightness.light,
  );
  final DesktopPaletteData p = dark ? DesktopPalette.dark : DesktopPalette.light;
  final ColorScheme scheme = base.colorScheme.copyWith(
    surface: p.background,
    surfaceContainerLowest: dark
        ? const Color(0xFF0C0D11)
        : const Color(0xFFE9EDF6),
    surfaceContainerLow: p.sidebar,
    surfaceContainer: p.card,
    surfaceContainerHigh: p.cardHover,
    surfaceContainerHighest: p.card,
    onSurface: p.text,
    onSurfaceVariant: p.muted,
    outline: p.border,
    outlineVariant: p.border,
    primary: DesktopPalette.purple,
    onPrimary: Colors.white,
    secondary: DesktopPalette.blue,
    tertiary: DesktopPalette.turquoise,
    error: DesktopPalette.red,
  );
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: p.background,
    cardTheme: CardThemeData(
      elevation: 0,
      color: p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: p.border),
      ),
      margin: EdgeInsets.zero,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.sidebar,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: p.border),
      ),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    dividerTheme: DividerThemeData(color: p.border),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.sidebar,
      indicatorColor: DesktopPalette.purple.withValues(alpha: 0.22),
      elevation: 0,
    ),
  );
}
