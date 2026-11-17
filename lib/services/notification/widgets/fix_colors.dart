import 'package:basra_taksi/core/theme/app_colors.dart';

/// Palette shared by every widget of the optimisation dialog.
/// Thin aliases over [AppColors] so the dialog follows the app identity.
class FixColors {
  FixColors._();

  static const accent = AppColors.primaryDark;
  static const accentDark = AppColors.primary;
  static const blue = AppColors.primary;
  static const green = AppColors.success;
  static const amber = AppColors.warningDark;
}
