import 'package:flutter/material.dart';

/// Design tokens — colors.
///
/// Every constant is the exact ARGB of the Material color the app already uses
/// (noted per line), so adopting a token never changes what the user sees.
/// Theme-dependent roles (background, surface, text, border…) live in
/// [AppPalette] and are read with `context.palette`.
abstract final class AppColors {
  // ── Brand ────────────────────────────────────────────────────────────────
  /// Taksi orange — splash / identity (`Colors.orange`).
  static const Color brand = Color(0xFFFF9800);
  static const Color brandDark = Color(0xFFF57C00); // orange.shade700
  static const Color brandSoft = Color(0xFFFFF3E0); // orange.shade50

  /// Theme seed / primary actions (`Colors.blue`).
  static const Color primary = Color(0xFF2196F3);
  static const Color primaryDark = Color(0xFF1976D2); // blue.shade700
  static const Color primarySoft = Color(0xFFE3F2FD); // blue.shade50

  // ── Semantic ─────────────────────────────────────────────────────────────
  static const Color success = Color(0xFF4CAF50); // green
  static const Color successDark = Color(0xFF388E3C); // green.shade700
  static const Color successSoft = Color(0xFFE8F5E9); // green.shade50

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
  static const Color canvasLight = Color(0xFFF7F8FA);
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
    surfaceVariant: AppColors.neutral100,
    border: AppColors.neutral300,
    textPrimary: AppColors.neutral900,
    textSecondary: AppColors.neutral600,
    textDisabled: AppColors.neutral400,
    shadow: Color(0x14000000),
    skeletonBase: AppColors.neutral200,
    skeletonHighlight: AppColors.neutral50,
  );

  static const AppPalette dark = AppPalette(
    background: Color(0xFF121212),
    surface: Color(0xFF1E1E1E),
    surfaceVariant: Color(0xFF2A2A2A),
    border: Color(0xFF3A3A3A),
    textPrimary: Color(0xFFEDEDED),
    textSecondary: Color(0xFFB0B0B0),
    textDisabled: Color(0xFF6E6E6E),
    shadow: Color(0x66000000),
    skeletonBase: Color(0xFF2A2A2A),
    skeletonHighlight: Color(0xFF3A3A3A),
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
