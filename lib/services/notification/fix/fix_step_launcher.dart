import 'package:basra_taksi/services/notification/fix/fix_step.dart';
import 'package:basra_taksi/services/notification/fix/fix_storage.dart';
import 'package:basra_taksi/services/notification/fix/permission_gateway.dart';

enum LaunchOutcome { openedScreen, answeredPrompt, failed }

/// Performs the ONE OS interaction a step needs. [onBeforeOpen] arms the caller's
/// "screen never opened" guard right before a Settings screen is launched.
class FixStepLauncher {
  FixStepLauncher._();

  static Future<LaunchOutcome> launch(
    FixStep step, {
    required bool batteryList,
    required void Function() onBeforeOpen,
  }) async {
    switch (step) {
      case FixStep.notifications:
        if (await PermissionGateway.notificationNeedsSettings()) {
          return _open(PermissionGateway.openNotificationSettings, onBeforeOpen);
        }
        await PermissionGateway.requestNotification();
        return LaunchOutcome.answeredPrompt;
      case FixStep.overlay:
        return _open(PermissionGateway.openOverlaySettings, onBeforeOpen);
      case FixStep.fullScreenIntent:
        return _open(PermissionGateway.requestFullScreenIntent, onBeforeOpen);
      case FixStep.battery:
        return _open(
          batteryList ? PermissionGateway.openBatteryList : PermissionGateway.openBatteryPrompt,
          onBeforeOpen,
        );
      // case FixStep.autostart:
      //   final result = await _open(PermissionGateway.openAutostart, onBeforeOpen);
      //   if (result == LaunchOutcome.openedScreen) FixStorage.markAutostartPrompted();
      //   return result;
    }
  }

  static Future<LaunchOutcome> _open(
    Future<bool> Function() action,
    void Function() onBeforeOpen,
  ) async {
    onBeforeOpen();
    return await action() ? LaunchOutcome.openedScreen : LaunchOutcome.failed;
  }
}