import 'dart:async';

import 'package:basra_taksi/services/notification/fix/fix_status_reader.dart';
import 'package:basra_taksi/services/notification/fix/fix_step.dart';
import 'package:basra_taksi/services/notification/fix/fix_step_launcher.dart';
import 'package:basra_taksi/services/notification/fix/fix_storage.dart';
import 'package:basra_taksi/services/notification/fix/fix_texts.dart';
import 'package:basra_taksi/services/notification/fix/permission_gateway.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

/// State machine behind the optimisation dialog.
class NotificationFixController extends GetxController with WidgetsBindingObserver {
  NotificationFixController({required this.isDriver, required this.onCompleted});

  static const _launchGuardTimeout = Duration(seconds: 4);
  static const _recheckTimeout = Duration(seconds: 3);
  static const _closeDelay = Duration(milliseconds: 900);

  final bool isDriver;
  final VoidCallback onCompleted;

  final steps = <FixStep>[].obs;
  final statuses = <FixStep, StepStatus>{}.obs;
  final hints = <FixStep, String>{}.obs;
  final awaiting = Rxn<FixStep>();
  final ready = false.obs;
  final checking = false.obs;
  final closing = false.obs;
  final batteryRetry = false.obs;

  bool _leftApp = false;
  Timer? _launchGuard;
  int _refreshToken = 0;

  bool get busy => awaiting.value != null || checking.value || closing.value;

  bool isDone(FixStep step) =>
      (statuses[step] ?? StepStatus.pending) != StepStatus.pending;

  FixStep? get nextPending => steps.firstWhereOrNull((s) => !isDone(s));

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    _init();
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _launchGuard?.cancel();
    super.onClose();
  }

  Future<void> _init() async {
    final device = await PermissionGateway.device();
    final list = <FixStep>[FixStep.notifications];
    if (isDriver) {
      list.add(FixStep.overlay);
      if (device.sdkInt >= 34) list.add(FixStep.fullScreenIntent);
      list.add(FixStep.battery);
      // if (await PermissionGateway.canOpenAutostart()) list.add(FixStep.autostart);
    }
    steps.assignAll(list);
    await _refresh();
    ready.value = true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        if (awaiting.value != null) {
          _leftApp = true;
          _launchGuard?.cancel();
        }
        break;
      case AppLifecycleState.resumed:
        _launchGuard?.cancel();
        _refresh();
        break;
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _refresh() async {
    if (closing.value) return;
    final token = ++_refreshToken;
    checking.value = true;

    Map<FixStep, StepStatus>? fresh;
    try {
      fresh = await FixStatusReader.readAll(steps).timeout(_recheckTimeout);
    } catch (_) {
      fresh = null;
    }
    if (isClosed || token != _refreshToken) return;

    final waitingFor = awaiting.value;
    if (fresh != null) statuses.assignAll(fresh);
    checking.value = false;
    awaiting.value = null;
    hints.removeWhere((step, _) => isDone(step));
    if (waitingFor != null && !isDone(waitingFor)) {
      hints[waitingFor] =
          fresh == null ? FixTexts.couldNotRead : FixTexts.hintAfterAttempt(waitingFor);
    }

    if (steps.isNotEmpty && steps.every(isDone)) _finish();
  }

  Future<void> _finish() async {
    if (closing.value) return;
    closing.value = true;
    FixStorage.markShown();
    await Future.delayed(_closeDelay);
    if (!isClosed) onCompleted();
  }

  Future<void> runStep(FixStep step) async {
    if (busy) return;
    awaiting.value = step;
    _leftApp = false;
    hints.remove(step);

    final useBatteryList = step == FixStep.battery && batteryRetry.value;
    if (step == FixStep.battery) batteryRetry.value = true;

    var outcome = LaunchOutcome.failed;
    try {
      outcome = await FixStepLauncher.launch(
        step,
        batteryList: useBatteryList,
        onBeforeOpen: () => _armLaunchGuard(step),
      );
    } catch (e) {
      if (kDebugMode) debugPrint('Fix step launch failed: $e');
    }

    if (outcome == LaunchOutcome.answeredPrompt) {
      await _refresh();
    } else if (outcome == LaunchOutcome.failed && !isClosed) {
      _launchGuard?.cancel();
      _onLaunchNotShown(step);
    }
  }

  void _armLaunchGuard(FixStep step) {
    _launchGuard?.cancel();
    _launchGuard = Timer(_launchGuardTimeout, () {
      if (!isClosed && awaiting.value == step && !_leftApp) _onLaunchNotShown(step);
    });
  }

  void _onLaunchNotShown(FixStep step) {
    awaiting.value = null;
    checking.value = false;
    if (step == FixStep.battery) {
      batteryRetry.value = true;
      hints[step] = FixTexts.couldNotOpenBattery;
    } else {
      hints[step] = FixTexts.couldNotOpen;
    }
  }
}