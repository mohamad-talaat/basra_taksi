import 'dart:async';
import 'package:basra_taksi/main.dart' show logger;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

mixin UnifiedAccountRestrictionMixin {
  Timer? _restrictionCheckTimer;

  final RxBool isAccountSuspended = false.obs;
  final RxBool isAccountBanned = false.obs;
  final RxBool isPendingApproval = false.obs;
  final RxBool isEditingProfile = false.obs;
  final RxBool hasDebtLimit = false.obs;

  final BackendService _backend = BackendService();
  AuthController get authController => Get.find<AuthController>();

  BuildContext get context;
  bool get mounted;

  void startRestrictionMonitoring(
      {Duration interval = const Duration(seconds: 30)}) {
    _restrictionCheckTimer?.cancel();
    checkAccountRestrictions();
    _restrictionCheckTimer =
        Timer.periodic(interval, (_) => checkAccountRestrictions());
  }

  void stopRestrictionMonitoring() {
    _restrictionCheckTimer?.cancel();
  }

  Future<void> checkAccountRestrictions({bool showDialogs = true}) async {
    final userId = authController.currentUser.value?.id;
    if (userId == null) return;

    try {
      final userData = await _backend.getUser(userId);
      if (userData == null) return;

      isAccountBanned.value = userData['isBanned'] == true;
      isAccountSuspended.value = userData['isSuspended'] == true;
      isPendingApproval.value = userData['isApproved'] == false;
      isEditingProfile.value = userData['isEditing'] == true;

      final balance = (userData['balance'] ?? 0).toDouble();
      hasDebtLimit.value = balance < -14700;

      if (authController.currentUser.value != null) {
        authController.currentUser.value =
            authController.currentUser.value!.copyWith(
          balance: balance,
        );
      }

      if (!mounted || !showDialogs) return;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;

        if (isAccountBanned.value) {
          _showBanDialog(userData);
        } else if (isAccountSuspended.value) {
          _showSuspensionDialog(userData);
        } else if (isEditingProfile.value) {
        } else if (isPendingApproval.value) {
        } else if (hasDebtLimit.value) {}
      });
    } catch (e) {
      logger.w('❌ خطأ في فحص قيود الحساب: $e');
    }
  }

  void _showBanDialog(Map<String, dynamic> data) {
    if (ModalRoute.of(context)?.isCurrent != true) {
      if (!context.mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    }

    final bannedUntil = data['bannedUntil'] != null
        ? DateTime.parse(data['bannedUntil'])
        : null;
    final banReason = data['banReason'] ?? 'غير محدد';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => _BanDialogWithTimer(
        bannedUntil: bannedUntil,
        banReason: banReason,
        onLogout: () async {
          Get.back();
          await authController.signOut();
          Get.offAllNamed(AppRoutes.USER_TYPE_SELECTION);
        },
        onSupport: () async {
          Get.back();
          final url = Uri.parse('https://wa.me/9647712998898');
          if (await canLaunchUrl(url)) {
            await launchUrl(url, mode: LaunchMode.externalApplication);
          }
        },
      ),
    );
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
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Center(
            child: Text('⛔ حسابك معلق',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.red,
                    fontSize: 24)),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.block, color: Colors.red, size: 60),
                const SizedBox(height: 16),
                const Text('تم تعليق حسابك مؤقتاً',
                    textAlign: TextAlign.center,
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.tintOf(Colors.red),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: context.edgeOf(Colors.red)),
                  ),
                  child: Column(
                    children: [
                      const Text('📝 السبب:',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text(reason, textAlign: TextAlign.center),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            Center(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 32, vertical: 12)),
                icon: const Icon(Icons.support_agent),
                label: const Text('تواصل مع الدعم'),
                onPressed: () async {
                  Get.back();
                  final url = Uri.parse('https://wa.me/9647712998898');
                  if (await canLaunchUrl(url)) {
                    await launchUrl(url, mode: LaunchMode.externalApplication);
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildRestrictedContent({
    required Widget child,
    Widget? restrictedWidget,
  }) {
    return Obx(() {
      if (isAccountBanned.value || isAccountSuspended.value) {
        return restrictedWidget ?? const SizedBox.shrink();
      }
      return child;
    });
  }

  void disposeRestrictionMixin() {
    stopRestrictionMonitoring();
  }
}

class _BanDialogWithTimer extends StatefulWidget {
  final DateTime? bannedUntil;
  final String banReason;
  final VoidCallback onLogout;
  final VoidCallback onSupport;

  const _BanDialogWithTimer({
    required this.bannedUntil,
    required this.banReason,
    required this.onLogout,
    required this.onSupport,
  });

  @override
  State<_BanDialogWithTimer> createState() => _BanDialogWithTimerState();
}

class _BanDialogWithTimerState extends State<_BanDialogWithTimer> {
  Timer? _timer;
  String remainingTime = 'غير محدد';

  @override
  void initState() {
    super.initState();
    _updateTimer();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _updateTimer();
    });
  }

  void _updateTimer() {
    if (widget.bannedUntil == null) {
      setState(() => remainingTime = 'غير محدد');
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

    final remaining = widget.bannedUntil!.difference(now);
    final hours = remaining.inHours;
    final minutes = remaining.inMinutes.remainder(60);
    final seconds = remaining.inSeconds.remainder(60);

    setState(() {
      if (hours > 0) {
        remainingTime = '$hours ساعة و $minutes دقيقة و $seconds ثانية';
      } else if (minutes > 0) {
        remainingTime = '$minutes دقيقة و $seconds ثانية';
      } else {
        remainingTime = '$seconds ثانية';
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
          child: Text('⛔ حسابك محظور مؤقتاً',
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.red,
                  fontSize: 24)),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.block, color: Colors.red, size: 60),
              const SizedBox(height: 16),
              const Text('تم حظر حسابك مؤقتاً بسبب الإلغاءات المتكررة',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.tintOf(Colors.red),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.edgeOf(Colors.red)),
                ),
                child: Column(
                  children: [
                    const Text('📝 السبب:',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(widget.banReason, textAlign: TextAlign.center),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.tintOf(Colors.orange),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.edgeOf(Colors.orange)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.timer, color: Colors.orange, size: 20),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('ينتهي في:',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w600)),
                        Text(remainingTime,
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: Colors.orange.shade700)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red,
                    side: const BorderSide(color: Colors.red),
                  ),
                  icon: const Icon(Icons.logout, size: 18),
                  label: const Text('خروج', style: TextStyle(fontSize: 13)),
                  onPressed: widget.onLogout,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  style:
                      ElevatedButton.styleFrom(backgroundColor: Colors.green),
                  icon: const Icon(Icons.support_agent, size: 18),
                  label: const Text('دعم', style: TextStyle(fontSize: 13)),
                  onPressed: widget.onSupport,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
