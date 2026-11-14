import 'package:basra_taksi/services/notification/fix/fix_step.dart';
import 'package:basra_taksi/services/notification/fix/fix_storage.dart';
import 'package:basra_taksi/services/notification/fix/permission_gateway.dart';

/// Reads the REAL state of each step (never opens a screen).
class FixStatusReader {
  FixStatusReader._();

  static Future<Map<FixStep, StepStatus>> readAll(Iterable<FixStep> steps) async {
    final result = <FixStep, StepStatus>{};
    for (final step in steps) {
      result[step] = await read(step);
    }
    return result;
  }

  static Future<StepStatus> read(FixStep step) async {
    switch (step) {
      case FixStep.notifications:
        return _flag(await PermissionGateway.isNotificationGranted());
      case FixStep.overlay: 
      return _flag(await PermissionGateway.isOverlayGranted());
      
      case FixStep.fullScreenIntent:
        return _flag(await PermissionGateway.isFullScreenIntentGranted());
      case FixStep.battery:
        return _flag(await PermissionGateway.isBatteryUnrestricted());
      // case FixStep.autostart:
        // Unverifiable by design: "prompted" is the best the OS lets us know.
        // return FixStorage.autostartPrompted ? StepStatus.unverified : StepStatus.pending;
    }
  }

  static StepStatus _flag(bool granted) =>
      granted ? StepStatus.granted : StepStatus.pending;
}
