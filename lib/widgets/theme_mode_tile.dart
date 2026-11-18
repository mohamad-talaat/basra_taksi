import 'package:basra_taksi/controllers/app_controller.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/core/theme/app_spacing.dart';
import 'package:basra_taksi/core/theme/app_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

/// Night-mode row for the rider and driver drawers.
///
/// Tap or flip the switch = light <-> dark (saved). Long-press = back to
/// "follow the device" (`ThemeMode.system`). Reads the effective brightness
/// from the active theme, so it is correct in system mode too.
class ThemeModeTile extends StatelessWidget {
  const ThemeModeTile({super.key});

  void _setDark(bool dark) {
    HapticFeedback.selectionClick();
    AppController.to.setThemeMode(dark ? ThemeMode.dark : ThemeMode.light);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = AppController.to;
    return Obx(() {
      final isSystem = ctrl.themeMode.value == ThemeMode.system;
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final p = context.palette;

      return Padding(
        padding: const EdgeInsetsDirectional.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: Material(
          color: p.surfaceVariant,
          borderRadius: AppSpacing.borderLg,
          child: InkWell(
            borderRadius: AppSpacing.borderLg,
            onTap: () => _setDark(!isDark),
            onLongPress: () {
              HapticFeedback.mediumImpact();
              ctrl.setThemeMode(ThemeMode.system);
            },
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(minHeight: AppSpacing.minTouchTarget + 8),
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      transitionBuilder: (child, anim) => RotationTransition(
                        turns: Tween<double>(begin: 0.85, end: 1).animate(anim),
                        child: FadeTransition(opacity: anim, child: child),
                      ),
                      child: Icon(
                        isDark
                            ? Icons.dark_mode_rounded
                            : Icons.light_mode_rounded,
                        key: ValueKey(isDark),
                        color: isDark
                            ? AppColors.brandBright
                            : AppColors.brandDark,
                      ),
                    ),
                    AppSpacing.hMd,
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'الوضع الليلي',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.bodyStrong.primary(context),
                          ),
                          Text(
                            isSystem
                                ? 'تلقائي (حسب الجهاز)'
                                : (isDark ? 'مفعّل' : 'متوقف'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.secondary(context),
                          ),
                        ],
                      ),
                    ),
                    Switch(value: isDark, onChanged: _setDark),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}
