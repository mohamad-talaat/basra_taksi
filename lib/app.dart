import 'package:basra_taksi/controllers/app_controller.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/routes/app_pages.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/services/binding/app_binding.dart';
import 'package:basra_taksi/utils/app_upgrade_wrapper.dart';
import 'package:basra_taksi/views/common/no_internet_overlay.dart';
import 'package:flutter/material.dart';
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
            ? (AppController.to.isDarkMode.value ? ThemeMode.dark : ThemeMode.light)
            : ThemeMode.light,
        locale: Get.isRegistered<AppController>()
            ? AppController.to.currentLocale.value
            : const Locale('ar', 'IQ'),
        fallbackLocale: const Locale('ar', 'IQ'),
        builder: (context, child) {
          final appCtrl = Get.find<AppController>();
          if (child == null) return const SizedBox.shrink();
          
          return Directionality(
            textDirection: appCtrl.currentLanguage.value == 'ar'
                ? TextDirection.rtl
                : TextDirection.ltr,
            // تمرير child الأصلي للتطبيق إلى الـ NoInternetOverlay ليعمل كـ غطاء فوقه
            child: NoInternetOverlay(child: child), 
          );
        },
      ),
    );
  }

  ThemeData _lightTheme() => ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        primarySwatch: Colors.blue,
        primaryColor: Colors.blue,
        fontFamily: 'Cairo',
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          brightness: Brightness.light,
        ),
        extensions: const <ThemeExtension<dynamic>>[AppPalette.light],
      );

  ThemeData _darkTheme() => ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        primarySwatch: Colors.blue,
        primaryColor: Colors.blue,
        fontFamily: 'Cairo',
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          brightness: Brightness.dark,
        ),
        extensions: const <ThemeExtension<dynamic>>[AppPalette.dark],
      );
}

class _NotFoundPage extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Get.offAllNamed(AppRoutes.SPLASH);
    });
    return Scaffold(
      backgroundColor: Colors.orange,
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

