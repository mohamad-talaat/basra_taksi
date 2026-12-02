import 'package:basra_taksi/controllers/app_controller.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/core/theme/app_spacing.dart';
import 'package:basra_taksi/routes/app_pages.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/services/binding/app_binding.dart';
import 'package:basra_taksi/utils/app_upgrade_wrapper.dart';
import 'package:basra_taksi/views/common/no_internet_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AppUpgradeWrapper(
      child: GetMaterialApp(
        title: 'تطبيق النقل',
        debugShowCheckedModeBanner: false,
        initialBinding: AppBindings(),
        initialRoute: AppRoutes.SPLASH,
        getPages: AppPages.routes,
        unknownRoute: GetPage(
          name: '/not-found',
          page: () => _NotFoundPage(),
        ),
        theme: _lightTheme(),
        darkTheme: _darkTheme(),
        themeMode: Get.isRegistered<AppController>()
            ? AppController.to.themeMode.value
            : AppController.readSavedThemeMode(),
        locale: Get.isRegistered<AppController>()
            ? AppController.to.currentLocale.value
            : const Locale('ar', 'IQ'),
        fallbackLocale: const Locale('ar', 'IQ'),
        builder: (context, child) {
          final appCtrl = Get.find<AppController>();
          if (child == null) return const SizedBox.shrink();

          // Edge-to-edge (Android 15+/targetSdk 36) draws the app under the
          // system nav buttons. Reserve that strip once here, for every route
          // (rider + driver, dialogs, sheets), and hand the screens a zero
          // bottom inset so nothing is counted twice. It collapses to 0 while
          // the keyboard is open.
          final navBg = Theme.of(context).appBarTheme.backgroundColor ??
              AppColors.primaryDark;
          final navInset = MediaQuery.paddingOf(context).bottom;

          return Directionality(
            textDirection: appCtrl.currentLanguage.value == 'ar'
                ? TextDirection.rtl
                : TextDirection.ltr,
            child: ColoredBox(
              color: navBg,
              child: Column(
                children: [
                  Expanded(
                    child: MediaQuery.removePadding(
                      context: context,
                      removeBottom: true,
                      child: NoInternetOverlay(child: child),
                    ),
                  ),
                  SizedBox(height: navInset),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  ThemeData _lightTheme() => _buildTheme(Brightness.light, AppPalette.light);

  ThemeData _darkTheme() => _buildTheme(Brightness.dark, AppPalette.dark);

  /// One identity for every screen (light & dark). Screens must NOT set their
  /// own AppBar colors — they inherit [AppBarTheme] from here.
  ThemeData _buildTheme(Brightness brightness, AppPalette p) {
    final dark = brightness == Brightness.dark;
    final barBg = dark ? p.surface : AppColors.primaryDark;
    final barFg = dark ? p.textPrimary : AppColors.white;
    // Gold is the action color in both modes; text on it is always dark navy.
    const accent = AppColors.brand;
    final onAccent = dark ? p.background : AppColors.primary;
    const buttonShape =
        RoundedRectangleBorder(borderRadius: AppSpacing.borderMd);
    const buttonSize = Size(64, AppSpacing.minTouchTarget);

    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: brightness,
    ).copyWith(
      primary: dark ? accent : AppColors.primary,
      onPrimary: dark ? onAccent : AppColors.white,
      secondary: accent,
      onSecondary: onAccent,
      tertiary: AppColors.success,
      error: AppColors.danger,
      surface: p.surface,
      onSurface: p.textPrimary,
      onSurfaceVariant: p.textSecondary,
      surfaceContainerHighest: p.surfaceVariant,
      outline: p.border,
      outlineVariant: p.border,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: 'Cairo',
      colorScheme: scheme,
      extensions: <ThemeExtension<dynamic>>[p],
    );

    return base.copyWith(
      scaffoldBackgroundColor: p.background,
      appBarTheme: AppBarTheme(
        backgroundColor: barBg,
        foregroundColor: barFg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: barFg),
        actionsIconTheme: IconThemeData(color: barFg),
        titleTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: barFg,
        ),
        systemOverlayStyle: SystemUiOverlayStyle.light,
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppSpacing.borderLg,
          side: BorderSide(color: p.border.withValues(alpha: 0.6)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: AppSpacing.borderXl),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: AppSpacing.borderSheetTop,
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: AppSpacing.borderMd),
      ),
      dividerTheme: DividerThemeData(color: p.border, space: 1, thickness: 1),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: buttonSize,
          shape: buttonShape,
          backgroundColor: accent,
          foregroundColor: onAccent,
          disabledBackgroundColor: p.surfaceVariant,
          disabledForegroundColor: p.textDisabled,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonSize,
          shape: buttonShape,
          backgroundColor: accent,
          foregroundColor: onAccent,
          disabledBackgroundColor: p.surfaceVariant,
          disabledForegroundColor: p.textDisabled,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonSize,
          shape: buttonShape,
          side: BorderSide(color: dark ? accent : p.border),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? onAccent : p.textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? accent : p.surfaceVariant,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? accent : p.border,
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: accent),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: accent,
        foregroundColor: onAccent,
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }
}

class _NotFoundPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Get.offAllNamed(AppRoutes.SPLASH);
    });
    return Scaffold(
      backgroundColor: AppColors.brand,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset('assets/images/t.png', width: 140, height: 140),
            const SizedBox(height: 20),
            const Text(
              'تكسي البصرة',
              style: TextStyle(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 40),
            const CircularProgressIndicator(color: Colors.white),
          ],
        ),
      ),
    );
  }
}

