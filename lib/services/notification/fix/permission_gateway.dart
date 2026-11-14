import 'dart:io';

import 'package:basra_taksi/services/notification/fix/fix_step.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Thin wrapper over the OS: status checks never open a screen, every action opens
/// exactly ONE system screen/prompt.
class PermissionGateway {
  PermissionGateway._();

  static const _channel = MethodChannel('com.ns21arb/permissions');
  static Future<DeviceSnapshot>? _deviceFuture;
  static Future<bool> isOverlayGranted() => _check('canDrawOverlays');
  static Future<bool> openOverlaySettings() => _launch('openOverlaySettings');
 
  // -- device ---------------------------------------------------------------
  static Future<DeviceSnapshot> device() => _deviceFuture ??= _loadDevice();

  static Future<DeviceSnapshot> _loadDevice() async {
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      return DeviceSnapshot(info.manufacturer.toLowerCase(), info.version.sdkInt);
    } catch (_) {
      return const DeviceSnapshot('', 0);
    }
  }

  // -- status checks --------------------------------------------------------
  static Future<bool> isNotificationGranted() async {
    if (!Platform.isAndroid) return true;
    try {
      return await Permission.notification.isGranted;
    } catch (_) {
      return true;
    }
  }

  /// Android 14+ only; the native side answers true on older versions.
  static Future<bool> isFullScreenIntentGranted() =>
      _check('canUseFullScreenIntent');

  static Future<bool> isBatteryUnrestricted() =>
      _check('isIgnoringBatteryOptimizations');

  /// True only when a REAL OEM autostart screen exists on this device. Pixel, Samsung,
  /// Oppo and Realme (no reliable direct intent) answer false, so the step is omitted.
  static Future<bool> canOpenAutostart() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('canOpenAutostartScreen') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _check(String method) async {
    if (!Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>(method) ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Permanently denied, or Android < 13 (no runtime prompt exists): only Settings can help.
  static Future<bool> notificationNeedsSettings() async {
    final status = await Permission.notification.status;
    final snapshot = await device();
    final noRuntimePrompt = snapshot.sdkInt > 0 && snapshot.sdkInt < 33;
    return status.isPermanentlyDenied || (noRuntimePrompt && !status.isGranted);
  }

  /// Native runtime prompt — completes when the user answers it.
  static Future<void> requestNotification() => Permission.notification.request();
  // -- actions (return false when nothing could be opened) -----------------
  static Future<bool> _launch(String method) async {
    try {
      return (await _channel.invokeMethod<bool>(method)) ?? true;
    } catch (_) {
      return false;
    }
  }

  /// Native handler answers `false` after opening Settings ("not granted yet"),
  /// so only an exception means the screen could not be opened.
  static Future<bool> requestFullScreenIntent() async {
    try {
      await _channel.invokeMethod<bool>('requestFullScreenIntent');
      return true;
    } catch (_) {
      return false;
    }
  }

  /// ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS (direct system dialog).
  static Future<bool> openBatteryPrompt() =>
      _launch('openBatteryOptimizationSettings');

  /// Fallback: the full battery-optimisation list.
  static Future<bool> openBatteryList() => _launch('openBatterySettings');

  static Future<bool> openNotificationSettings() =>
      _launch('openNotificationSettings');

  static Future<bool> openAutostart() => _launch('openAutostartSettings');
}
