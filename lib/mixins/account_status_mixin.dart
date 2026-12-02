import 'dart:async';
import 'package:basra_taksi/main.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import '../controllers/auth_controller.dart';
import '../services/app_settings_service.dart';
import '../services/unified_api_service.dart';
import '../services/socket_location_service.dart';
import '../routes/app_routes.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

mixin AccountStatusMixin<T extends StatefulWidget> on State<T> {
  Timer? _statusPollTimer;
  StreamSubscription? _socketSub;

  final RxBool isAccountBanned = false.obs;
  final RxBool isAccountSuspended = false.obs;
  final RxBool isPendingApproval = false.obs;
  final RxBool isEditingProfile = false.obs;
  final RxBool hasDebtLimit = false.obs;

  AuthController get authController => Get.find<AuthController>();

  void initAccountStatusMonitoring() {
    checkAccountStatus(showDialogs: false);
    _setupSocketListener();
    _startPolling();
  }

  Future<void> checkAccountStatus({bool showDialogs = true}) async {
    final userId = authController.currentUser.value?.id;
    if (userId == null) return;

    try {
      final userData = await UnifiedApiService.to.getUser(userId);
      if (userData == null) return;

      _updateLocalStatus(userData);

      if (!mounted || !showDialogs) return;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _handleStatusChanges(userData);
      });
    } catch (e) {
      logger.w('❌ Account status check failed: $e');
    }
  }

  void _updateLocalStatus(Map<String, dynamic> data) {
    isAccountBanned.value = data['isBanned'] == true;
    isAccountSuspended.value = data['isSuspended'] == true;
    isPendingApproval.value = data['isApproved'] == false;
    isEditingProfile.value = data['isEditing'] == true;

    final balance = (data['balance'] ?? 0).toDouble();

    final settingsReady = Get.isRegistered<AppSettingsService>() &&
        AppSettingsService.to.isSettingsLoaded.value;
    final debtLimit = settingsReady
        ? AppSettingsService.to.driverDebtLimitIqD.toDouble()
        : 50000.0;
    final newDebtState = settingsReady &&
        (data['hasDebtLimit'] == true || balance <= -debtLimit);

    if (newDebtState && !hasDebtLimit.value) {
      _forceDriverOfflineOnDebt();
    }
    hasDebtLimit.value = newDebtState;

    if (authController.currentUser.value != null) {
      authController.currentBalance.value = balance;
    }
  }

  void _forceDriverOfflineOnDebt() {
    try {
      final driver = Get.find<dynamic>();
      if (driver.runtimeType.toString().contains('DriverController')) {
        driver.forceOfflineDueToDebt();
        return;
      }

      Get.find<dynamic>(tag: 'driver')?.forceOfflineDueToDebt?.call();
    } catch (e) {
      logger.w('⚠️ [DebtMixin] could not reach DriverController: $e');
    }
  }

  void _handleStatusChanges(Map<String, dynamic> data) {
    if (isAccountBanned.value) {
      _showBanDialog(data);
    } else if (isAccountSuspended.value) {
      _showSuspensionDialog(data);
    } else if (isEditingProfile.value && this is _DriverStatusHandler) {
      (this as _DriverStatusHandler).showEditingDialog();
    } else if (isPendingApproval.value && this is _DriverStatusHandler) {
      (this as _DriverStatusHandler).showPendingApprovalDialog();
    } else if (hasDebtLimit.value && this is _DriverStatusHandler) {
      (this as _DriverStatusHandler).showDebtLimitDialog();
    }
  }

  void _setupSocketListener() {
    if (!SocketLocationService.to.isSocketEnabled) return;

    final socket = SocketLocationService.to.socket;
    if (socket == null) return;

    socket.on('account_status_changed', (data) {
      if (!mounted) return;

      final statusData = data as Map<String, dynamic>;
      final targetUserId = statusData['userId'];

      if (targetUserId == authController.currentUser.value?.id) {
        _updateLocalStatus(statusData);
        _handleStatusChanges(statusData);
      }
    });
  }

  void _startPolling() {
    _statusPollTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      checkAccountStatus(showDialogs: true);
    });
  }

  void _showBanDialog(Map<String, dynamic> data) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (Get.currentRoute != AppRoutes.ACCOUNT_BANNED) {
        Get.offAllNamed(AppRoutes.ACCOUNT_BANNED);
      }
    });
  }

  void _showSuspensionDialog(Map<String, dynamic> data) {
    if (ModalRoute.of(context)?.isCurrent != true) {
      if (!context.mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    }

    final reason = data['suspensionReason'] ?? 'لم يتم تحديد سبب';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Center(
            child: Text('⛔ حسابك معلق',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.red,
                    fontSize: 22)),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.block, color: Colors.red, size: 50),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.tintOf(Colors.red),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    const Text('السبب:',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(reason, textAlign: TextAlign.center),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
              icon: const Icon(Icons.support_agent),
              label: const Text('تواصل مع الدعم'),
              onPressed: () async {
                final url = Uri.parse('https://wa.me/9647712998898');
                if (await canLaunchUrl(url)) {
                  await launchUrl(url, mode: LaunchMode.externalApplication);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  void disposeAccountStatusMixin() {
    _statusPollTimer?.cancel();
    _socketSub?.cancel();

    final socket = SocketLocationService.to.socket;
    socket?.off('account_status_changed');
  }
}

mixin _DriverStatusHandler {
  void showEditingDialog();
  void showPendingApprovalDialog();
  void showDebtLimitDialog();
}

class BanDialog extends StatefulWidget {
  final DateTime? bannedUntil;
  final String banReason;

  const BanDialog({
    super.key,
    required this.bannedUntil,
    required this.banReason,
  });

  @override
  State<BanDialog> createState() => _BanDialogState();
}

class _BanDialogState extends State<BanDialog> {
  Timer? _timer;
  String remaining = 'غير محدد';

  @override
  void initState() {
    super.initState();
    _update();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _update());
  }

  void _update() {
    if (widget.bannedUntil == null) {
      setState(() => remaining = 'غير محدد');
      return;
    }

    final now = DateTime.now();
    if (now.isAfter(widget.bannedUntil!)) {
      _timer?.cancel();
      if (mounted) {
        Navigator.of(context).pop();
        Get.snackbar('✅ تم رفع الحظر', 'يمكنك الآن طلب رحلات جديدة',
            backgroundColor: Colors.green, colorText: Colors.white);
      }
      return;
    }

    final diff = widget.bannedUntil!.difference(now);
    final h = diff.inHours;
    final m = diff.inMinutes.remainder(60);
    final s = diff.inSeconds.remainder(60);

    setState(() {
      if (h > 0) {
        remaining = '$h س $m د $s ث';
      } else if (m > 0) {
        remaining = '$m د $s ث';
      } else {
        remaining = '$s ث';
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Center(
          child: Text('⛔ حظر مؤقت',
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.red,
                  fontSize: 20)),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.block, color: Colors.red, size: 50),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.tintOf(Colors.red),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  const Text('السبب:',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                  Text(widget.banReason,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.tintOf(Colors.orange),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.timer, color: Colors.orange, size: 18),
                  const SizedBox(width: 6),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('ينتهي في:',
                          style: TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w600)),
                      Text(remaining,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: Colors.orange.shade700)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                  icon: const Icon(Icons.logout, size: 16),
                  label: const Text('خروج', style: TextStyle(fontSize: 12)),
                  onPressed: () async {
                    Get.back();
                    await Get.find<AuthController>().signOut();
                    Get.offAllNamed(AppRoutes.USER_TYPE_SELECTION);
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  style:
                      ElevatedButton.styleFrom(backgroundColor: Colors.green),
                  icon: const Icon(Icons.support, size: 16),
                  label: const Text('دعم', style: TextStyle(fontSize: 12)),
                  onPressed: () async {
                    final url = Uri.parse('https://wa.me/9647712998898');
                    if (await canLaunchUrl(url)) {
                      await launchUrl(url,
                          mode: LaunchMode.externalApplication);
                    }
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
