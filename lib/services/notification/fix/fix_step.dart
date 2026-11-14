/// Steps the optimisation dialog can show. Each one is a SEPARATE user action.
enum FixStep { notifications,overlay, fullScreenIntent, battery,
//  autostart
  }
 
/// `unverified` exists because Android exposes no API to read the autostart toggle:
/// we can only say "the user was taken there", never "it is enabled".
enum StepStatus { granted, pending, unverified }

class DeviceSnapshot {
  final String manufacturer;
  final int sdkInt;

  const DeviceSnapshot(this.manufacturer, this.sdkInt);
}
