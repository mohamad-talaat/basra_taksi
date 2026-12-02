import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// First-time profile step: nothing is saved until the user presses "حفظ", so leaving it
/// (AppBar back or system back) signs the temporary session out and returns to role/account selection.
class OnboardingBackGuard extends StatelessWidget {
  const OnboardingBackGuard({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  /// AppBar leading: an explicit back button only while onboarding (otherwise the default applies).
  static Widget? leading(bool enabled) =>
      enabled ? const BackButton(onPressed: confirmExit) : null;

  static Future<void> confirmExit() async {
    final leave = await Get.dialog<bool>(
      AlertDialog(
        title: const Text('الرجوع لاختيار نوع الحساب؟'),
        content: const Text(
            'لم يتم حفظ بياناتك بعد. سيتم تسجيل خروجك لتتمكن من اختيار نوع الحساب أو الحساب من جديد.'),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Get.back(result: false),
            child: const Text('البقاء'),
          ),
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Get.back(result: true),
            child: const Text('رجوع'),
          ),
        ],
      ),
    );
    if (leave == true && Get.isRegistered<AuthController>()) {
      await Get.find<AuthController>().cancelOnboarding();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !enabled,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) confirmExit();
      },
      child: child,
    );
  }
}