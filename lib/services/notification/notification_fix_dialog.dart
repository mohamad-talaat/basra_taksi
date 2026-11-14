import 'dart:io';

import 'package:basra_taksi/services/notification/fix/fix_step.dart';
import 'package:basra_taksi/services/notification/fix/fix_storage.dart';
import 'package:basra_taksi/services/notification/fix/fix_texts.dart';
import 'package:basra_taksi/services/notification/fix/notification_fix_controller.dart';
import 'package:basra_taksi/services/notification/fix/permission_gateway.dart';
import 'package:basra_taksi/services/notification/widgets/autostart_tile.dart';
import 'package:basra_taksi/services/notification/widgets/battery_optimization_tile.dart';
import 'package:basra_taksi/services/notification/widgets/fix_colors.dart';
import 'package:basra_taksi/services/notification/widgets/fix_dialog_footer.dart';
import 'package:basra_taksi/services/notification/widgets/fix_dialog_header.dart';
import 'package:basra_taksi/services/notification/widgets/full_screen_intent_tile.dart';
import 'package:basra_taksi/services/notification/widgets/notification_permission_tile.dart';
import 'package:basra_taksi/services/notification/widgets/overlay_permission_tile.dart';
import 'package:basra_taksi/services/notification/widgets/permission_step_tile.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Entry point of the "تحسين الإشعارات" checklist.
///
/// Incoming rides rely on the native full-screen-intent notification
/// (MyFirebaseMessagingService.kt) — no "display over other apps" permission is used.
/// Background location ("Always") has its own prominent-disclosure flow and is not here.
class SmartNotificationFix {
  SmartNotificationFix._();

  static bool _isDialogShowing = false;

  /// [isDriver]: Captains also need full-screen intent, unrestricted battery and (on devices
  /// with a real OEM screen) autostart; riders are only asked for notifications.
  /// [force] bypasses "don't show again" and the 7-day rate limit (manual check in settings).
  static Future<void> showIfNeeded({bool isDriver = true, bool force = false}) async {
    if (!Platform.isAndroid || _isDialogShowing) return;
    if (!force && !await _needsFix(isDriver: isDriver)) return;

    _isDialogShowing = true;
    final controller = Get.put(
      NotificationFixController(isDriver: isDriver, onCompleted: _onCompleted),
    );
    try {
      await Get.dialog(
        NotificationFixDialog(controller: controller),
        barrierDismissible: true,
      );
    } finally {
      Get.delete<NotificationFixController>();
      _isDialogShowing = false;
    }
  }

  /// Live per-permission diagnostic (used by the debug screen).
  static Future<Map<String, bool>> diagnose() async => {
        'notifications': await PermissionGateway.isNotificationGranted(),
        'fullScreenIntent': await PermissionGateway.isFullScreenIntentGranted(),
        'batteryUnrestricted': await PermissionGateway.isBatteryUnrestricted(),
   'overlay': await PermissionGateway.isOverlayGranted(),
      };

  static void markHidePermanently() => FixStorage.hideForever();

  static void reset() => FixStorage.reset();

  static Future<bool> _needsFix({required bool isDriver}) async {
    if (FixStorage.isHiddenForever || FixStorage.isRateLimited) return false;
    if (!await PermissionGateway.isNotificationGranted()) return true;
    if (!await PermissionGateway.isOverlayGranted()) return true;
    if (!isDriver) return false;
    if (!await PermissionGateway.isFullScreenIntentGranted()) return true;
    if (!await PermissionGateway.isBatteryUnrestricted()) return true;
    return await PermissionGateway.canOpenAutostart() && !FixStorage.autostartPrompted;
  }

  static void _onCompleted() {
    if (Get.isDialogOpen == true) Get.back();
    Get.snackbar(
      FixTexts.successTitle,
      FixTexts.successBody,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: const Color(0xFFE8F5E9),
      colorText: const Color(0xFF1B5E20),
      duration: const Duration(seconds: 3),
      margin: const EdgeInsets.all(16),
      borderRadius: 14,
      icon: const Icon(Icons.check_circle_rounded, color: Color(0xFF2E7D32)),
    );
  }
}

class NotificationFixDialog extends StatelessWidget {
  final NotificationFixController controller;

  const NotificationFixDialog({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) FixStorage.markShown();
      },
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        elevation: 0,
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 360,
            maxHeight: MediaQuery.of(context).size.height * 0.8,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(28),
              boxShadow: [
                BoxShadow(
                  color: FixColors.accent.withValues(alpha: 0.18),
                  blurRadius: 40,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const FixDialogHeader(),
                  _buildBody(),
                  FixDialogFooter(controller: controller),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody() {
    return Obx(() {
      if (!controller.ready.value) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 36),
          child: Center(
            child: SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ),
        );
      }

      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
        child: Column(
          children: [
            for (final step in controller.steps) ...[
              _buildTile(step),
              const SizedBox(height: 10),
            ],
            Text(
              FixTexts.footerHint,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12, height: 1.5),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildTile(FixStep step) {
    final state = StepTileState(
      status: controller.statuses[step] ?? StepStatus.pending,
      hint: controller.hints[step],
      isActive: controller.awaiting.value == step,
      onTap: controller.busy ? null : () => controller.runStep(step),
    );

    switch (step) {
      case FixStep.notifications:
        return NotificationPermissionTile(isDriver: controller.isDriver, state: state);
   case FixStep.overlay:
  return OverlayPermissionTile(state: state);
   case FixStep.fullScreenIntent:
        return FullScreenIntentTile(state: state);
      case FixStep.battery:
        return BatteryOptimizationTile(state: state);
      // case FixStep.autostart:
      //   return AutostartTile(state: state);
    }
  }
}
