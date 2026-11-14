import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/services/auth/auth_navigation_service.dart';

class SplashView extends StatefulWidget {
  const SplashView({super.key});

  @override
  State<SplashView> createState() => _SplashViewState();
}

class _SplashViewState extends State<SplashView> {
  AuthController authController = Get.find();

  Future<void> _runMigrationOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final migrated = prefs.getBool('migration_completed') ?? false;
      if (!migrated) {
        logger.i('🚀 Starting first-time migration...');
        await prefs.setBool('migration_completed', true);
        logger.i('✅ Migration completed and marked');
      } else {
        logger.i('✅ Migration already completed, skipping');
      }
    } catch (e) {
      logger.e('❌ Migration error: $e');
    }
  }

  bool _hasNavigated = false;
  Timer? _failsafeTimer;

  @override
  void initState() {
    super.initState();
    logger.w('🟠 [Splash] initState start');
    try {
      _runMigrationOnce();
    } catch (e, s) {
      logger.w('🔥 [Splash] _runMigrationOnce threw: $e\n$s');
    }

    // 🛡️ Absolute failsafe: no matter what happens inside
    // _decideNextRoute() (a hung dependency, an unexpected deep-link race,
    // a future that never resolves), the splash screen must NEVER be able
    // to freeze forever. If nothing has navigated within this window, force
    // a safe fallback route ourselves.
    // 🛡️ Hard 3s ceiling — navigation must never depend on network/socket.
    _failsafeTimer = Timer(const Duration(seconds: 3), () {
      if (!_hasNavigated && mounted) {
        logger
            .w('⏱️ [Splash] Failsafe triggered - forcing fallback navigation');
        _forceFallbackNavigation();
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      logger.w('🟠 [Splash] first frame rendered, deciding route...');
      // 🛡️ _decideNextRoute() already catches its own errors, but if
      // ANYTHING outside that (including a rethrow) slips through, the
      // app's global error handlers used to swallow it silently with zero
      // console output. logger.w here is unconditional and always visible,
      // and we still force a safe navigation instead of relying on the
      // 3s timer to eventually catch it.
      try {
        await _decideNextRoute();
      } catch (e, s) {
        logger.w('🔥 [Splash] _decideNextRoute threw uncaught: $e\n$s');
        _forceFallbackNavigation();
      } finally {
        _markNavigated();
      }
    });
  }

  // 🛡️ Single gate for every navigation in this screen. Whichever fires
  // first — the failsafe timer or _decideNextRoute's own result — wins;
  // the other becomes a no-op. This prevents the double Get.offAllNamed()
  // race that can leave the Navigator stuck mid-transition on the splash.
  void _navigate(String route, {Object? arguments}) {
    if (_hasNavigated) return;
    _hasNavigated = true;
    _failsafeTimer?.cancel();
    Get.offAllNamed(route, arguments: arguments);
  }

  void _forceFallbackNavigation() {
    try {
      if (Get.isRegistered<AuthController>() &&
          authController.isLoggedIn.value) {
        final type = authController.currentUser.value?.userType;
        if (type == UserType.driver) {
          _navigate(AppRoutes.DRIVER_HOME);
        } else {
          _navigate(AppRoutes.Rider_TYPE_SELECTION);
        }
      } else {
        _navigate(AppRoutes.USER_TYPE_SELECTION);
      }
    } catch (e) {
      _navigate(AppRoutes.USER_TYPE_SELECTION);
    }
  }

  void _markNavigated() {
    _hasNavigated = true;
    _failsafeTimer?.cancel();
  }

  @override
  void dispose() {
    _failsafeTimer?.cancel();
    super.dispose();
  }

  Future<void> _decideNextRoute() async {
    try {
      logger.i('🚀 بدء عملية تحديد المسار وفحص الجلسة...');

      try {
        await authController.initializationComplete
            .timeout(const Duration(seconds: 5));
      } catch (_) {
        logger.w('⏱️ Auth init timeout - using cached state');
      }

      final user = authController.currentUser.value;

      if (user == null || user.id.isEmpty) {
        logger.w('⚠️ لا توجد جلسة نشطة أو المستخدم غير موجود بالسيرفر');
        _navigate(AppRoutes.USER_TYPE_SELECTION);
        return;
      }

      logger.i('✅ مستخدم مؤكد: ${user.name} | النوع: ${user.userType}');

      // Local-only decision (cached trip ids / locks): the home screen is never delayed by
      // the network. The active trip is verified in the background and only corrects the route.
      final target = AuthNavigationService.initialRoute(user);
      _navigate(target.name, arguments: target.arguments);
      unawaited(AuthNavigationService.reconcileActiveTrip(user, target.name));
    } catch (e, stackTrace) {
      logger.e('❌ خطأ فادح في Splash: $e');
      logger.e(stackTrace);
      if (authController.isLoggedIn.value) {
        final type = authController.currentUser.value?.userType;
        if (type == UserType.driver) {
          final storage = GetStorage();
          final lock = storage.read('paymentLock');
          if (lock != null && lock['status'] == 'pending') {
            _navigate(AppRoutes.DRIVER_PAYMENT_CONFIRMATION);
            return;
          }
          _navigate(AppRoutes.DRIVER_HOME);
        } else {
          _navigate(AppRoutes.Rider_TYPE_SELECTION);
        }
      } else {
        _navigate(AppRoutes.USER_TYPE_SELECTION);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.orange,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset("assets/images/t.png", width: 140, height: 140),
            const SizedBox(height: 20),
            const Text("تكسي البصرة",
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 40),
            const CircularProgressIndicator(color: Colors.white),
          ],
        ),
      ),
    );
  }
}
