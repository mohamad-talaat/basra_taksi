import 'package:flutter/material.dart';

/// Design tokens — colors.
///
/// Every constant is the exact ARGB of the Material color the app already uses
/// (noted per line), so adopting a token never changes what the user sees.
/// Theme-dependent roles (background, surface, text, border…) live in
/// [AppPalette] and are read with `context.palette`.
abstract final class AppColors {
  // ── Brand ────────────────────────────────────────────────────────────────
  /// Taksi gold identity (2026) — splash / identity (`Colors.orange`).
  static const Color brand = Color(0xFFF59E0B); // taxi gold (amber-500)
  static const Color brandBright = Color(0xFFFFC107); // highlight gold
  static const Color brandDark = Color(0xFFD97706); // amber-600
  static const Color brandSoft = Color(0xFFFEF3C7); // amber-100

  /// Dark ink for any text/icon drawn over a yellow/amber surface (both themes).
  static const Color inkOnAccent = Color(0xFF0F172A);

  /// Charcoal navy primary (2026) (`Colors.blue`).
  static const Color primary = Color(0xFF0F172A); // charcoal navy (slate-900)
  static const Color primaryDark = Color(0xFF0B1220); // app bars / deepest navy
  static const Color primarySoft = Color(0xFFE2E8F0); // slate-200

  // ── Semantic ─────────────────────────────────────────────────────────────
  static const Color success = Color(0xFF10B981); // emerald-500
  static const Color successDark = Color(0xFF059669); // emerald-600
  static const Color successSoft = Color(0xFFD1FAE5); // emerald-100

  static const Color danger = Color(0xFFF44336); // red
  static const Color dangerDark = Color(0xFFE53935); // red.shade600
  static const Color dangerSoft = Color(0xFFFFEBEE); // red.shade50

  static const Color warning = brand;
  static const Color warningDark = brandDark;
  static const Color warningSoft = brandSoft;

  static const Color info = primary;
  static const Color infoDark = primaryDark;
  static const Color infoSoft = primarySoft;

  // ── Neutrals (grey scale) ────────────────────────────────────────────────
  static const Color white = Color(0xFFFFFFFF);
  static const Color black = Color(0xFF000000);
  static const Color neutral50 = Color(0xFFFAFAFA);
  static const Color neutral100 = Color(0xFFF5F5F5);
  static const Color neutral200 = Color(0xFFEEEEEE);
  static const Color neutral300 = Color(0xFFE0E0E0);
  static const Color neutral400 = Color(0xFFBDBDBD);
  static const Color neutral500 = Color(0xFF9E9E9E);
  static const Color neutral600 = Color(0xFF757575);
  static const Color neutral700 = Color(0xFF616161);
  static const Color neutral800 = Color(0xFF424242);
  static const Color neutral900 = Color(0xFF212121);

  /// Light screen canvas used by several screens (`0xFFF7F8FA`).
  static const Color canvasLight = Color(0xFFF6F7FB);
}

/// Theme-aware color roles. Registered on both themes in `app.dart`;
/// read via `context.palette`.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.background,
    required this.surface,
    required this.surfaceVariant,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textDisabled,
    required this.shadow,
    required this.skeletonBase,
    required this.skeletonHighlight,
  });

  final Color background;
  final Color surface;
  final Color surfaceVariant;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color textDisabled;
  final Color shadow;
  final Color skeletonBase;
  final Color skeletonHighlight;

  static const AppPalette light = AppPalette(
    background: AppColors.canvasLight,
    surface: AppColors.white,
    surfaceVariant: Color(0xFFEEF1F7),
    border: Color(0xFFE2E8F0),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF64748B),
    textDisabled: Color(0xFF94A3B8),
    shadow: Color(0x140F172A),
    skeletonBase: Color(0xFFE5E9F2),
    skeletonHighlight: Color(0xFFF6F7FB),
  );

  static const AppPalette dark = AppPalette(
    background: Color(0xFF0B0F17),
    surface: Color(0xFF141B26),
    surfaceVariant: Color(0xFF1C2533),
    border: Color(0xFF2A3445),
    textPrimary: Color(0xFFF1F5F9),
    textSecondary: Color(0xFF94A3B8),
    textDisabled: Color(0xFF64748B),
    shadow: Color(0x80000000),
    skeletonBase: Color(0xFF1C2533),
    skeletonHighlight: Color(0xFF2A3445),
  );

  @override
  AppPalette copyWith({
    Color? background,
    Color? surface,
    Color? surfaceVariant,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? textDisabled,
    Color? shadow,
    Color? skeletonBase,
    Color? skeletonHighlight,
  }) {
    return AppPalette(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceVariant: surfaceVariant ?? this.surfaceVariant,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textDisabled: textDisabled ?? this.textDisabled,
      shadow: shadow ?? this.shadow,
      skeletonBase: skeletonBase ?? this.skeletonBase,
      skeletonHighlight: skeletonHighlight ?? this.skeletonHighlight,
    );
  }

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceVariant: Color.lerp(surfaceVariant, other.surfaceVariant, t)!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textDisabled: Color.lerp(textDisabled, other.textDisabled, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      skeletonBase: Color.lerp(skeletonBase, other.skeletonBase, t)!,
      skeletonHighlight:
          Color.lerp(skeletonHighlight, other.skeletonHighlight, t)!,
    );
  }
}

extension AppPaletteContext on BuildContext {
  /// Palette for the current theme; falls back by brightness if the extension
  /// is missing (e.g. in a test harness with a bare `ThemeData`).
  AppPalette get palette {
    final theme = Theme.of(this);
    return theme.extension<AppPalette>() ??
        (theme.brightness == Brightness.dark
            ? AppPalette.dark
            : AppPalette.light);
  }
}

/// Theme-aware helpers for pastel "status" cards (green / orange / blue ...).
/// Light: the classic `shade50` card with `shade700` ink (unchanged look).
/// Dark: a translucent tint over the dark surface with a light `shade200` ink,
/// so default (light) text and the tinted ink both stay readable.
extension AppTintContext on BuildContext {
  bool get isDarkTheme => Theme.of(this).brightness == Brightness.dark;

  Color tintOf(MaterialColor c) =>
      isDarkTheme ? c.withValues(alpha: 0.16) : c.shade50;

  Color accentOf(MaterialColor c) => isDarkTheme ? c.shade200 : c.shade700;

  /// Strong ink (text/icon) over a pastel tint: shade[light] in light, shade200 in dark.
  Color inkOf(MaterialColor c, [int light = 800]) =>
      isDarkTheme ? c.shade200 : c[light]!;

  Color edgeOf(MaterialColor c, {int light = 200}) =>
      isDarkTheme ? c.withValues(alpha: 0.45) : c[light]!;
}
