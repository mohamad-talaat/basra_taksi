import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// Design tokens — typography.
///
/// Sizes are the ones the app already uses most (24/20/18/16/14/13/12/11).
/// Styles carry no color and no font family, so they inherit from the active
/// theme (Cairo, light/dark) exactly like a bare `TextStyle(fontSize: …)`.
/// Tint them with `.primary(context)` / `.secondary(context)` / `.copyWith`.
abstract final class AppText {
  static const double sizeMicro = 11;
  static const double sizeCaption = 12;
  static const double sizeLabel = 13;
  static const double sizeBody = 14;
  static const double sizeBodyLg = 16;
  static const double sizeTitle = 18;
  static const double sizeHeadline = 20;
  static const double sizeDisplay = 24;

  static const TextStyle display =
      TextStyle(fontSize: sizeDisplay, fontWeight: FontWeight.bold);
  static const TextStyle headline =
      TextStyle(fontSize: sizeHeadline, fontWeight: FontWeight.bold);
  static const TextStyle title =
      TextStyle(fontSize: sizeTitle, fontWeight: FontWeight.bold);
  static const TextStyle subtitle =
      TextStyle(fontSize: sizeBodyLg, fontWeight: FontWeight.w600);
  static const TextStyle bodyLarge = TextStyle(fontSize: sizeBodyLg);
  static const TextStyle body = TextStyle(fontSize: sizeBody);
  static const TextStyle bodyStrong =
      TextStyle(fontSize: sizeBody, fontWeight: FontWeight.w600);
  static const TextStyle label =
      TextStyle(fontSize: sizeLabel, fontWeight: FontWeight.w600);
  static const TextStyle caption = TextStyle(fontSize: sizeCaption);
  static const TextStyle micro = TextStyle(fontSize: sizeMicro);
  static const TextStyle button =
      TextStyle(fontSize: sizeBodyLg, fontWeight: FontWeight.bold);
}

extension AppTextTint on TextStyle {
  /// Main text color of the current theme.
  TextStyle primary(BuildContext context) =>
      copyWith(color: context.palette.textPrimary);

  /// Gold accent text (links, highlights) — readable on both themes.
  TextStyle accent(BuildContext context) => copyWith(
        color: Theme.of(context).brightness == Brightness.dark
            ? AppColors.brandBright
            : AppColors.brandDark,
      );

  /// Secondary / hint text color of the current theme.
  TextStyle secondary(BuildContext context) =>
      copyWith(color: context.palette.textSecondary);
}
