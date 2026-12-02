import 'dart:async';
import 'package:basra_taksi/main.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/services/backend_adapter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

mixin HomeCommonMixin {
  final RxBool isAccountSuspended = false.obs;
  final AuthController authController = Get.find<AuthController>();
  StreamSubscription? _balanceSubscription;
  Timer? _banDialogTimer;

  BuildContext get context;
  bool get mounted;

  Future<void> checkAccountStatus() async {
    final userId = authController.currentUser.value?.id;
    if (userId == null) return;

    try {
      final TripController tripController = Get.find<TripController>();

      final banStatus = await tripController.checkUserBanStatus(userId);
      if (banStatus['isBanned'] == true) {
        isAccountSuspended.value = true;
        if (mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) showBanDialog(banStatus);
          });
        }
        return;
      }

      final userDoc =
          await BackendAdapter.instance.collection('users').doc(userId).get();

      if (!userDoc.exists) return;

      final data = userDoc.data();
      final isSuspended = data?['isSuspended'] == true;
      final isBlocked = data?['isBlocked'] == true;

      isAccountSuspended.value = isSuspended || isBlocked;

      if (isBlocked && mounted) {
        final blockReason = data?['blockReason'] as String?;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) showBlockedDialog(blockReason ?? 'لم يتم تحديد سبب');
        });
        return;
      }

      if (isSuspended && mounted) {
        final suspensionReason = data?['suspensionReason'] as String?;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            showSuspensionDialog(suspensionReason ?? 'لم يتم تحديد سبب');
          }
        });
      }
    } catch (e) {
      logger.w('❌ خطأ في فحص حالة الحساب: $e');
    }
  }

  void showBanDialog(Map<String, dynamic> banStatus) {
    if (!mounted) return;

    _banDialogTimer?.cancel();

    if (ModalRoute.of(context)?.isCurrent != true) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }

    final bannedUntil = banStatus['bannedUntil'] as DateTime?;
    final banReason = banStatus['banReason'] as String? ?? 'غير محدد';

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
          final whatsappUrl = Uri.parse('https://wa.me/9647712998898');
          if (await canLaunchUrl(whatsappUrl)) {
            await launchUrl(whatsappUrl, mode: LaunchMode.externalApplication);
          } else {
            Get.snackbar('خطأ', 'لا يمكن فتح WhatsApp');
          }
        },
      ),
    );
  }

  void showSuspensionDialog(String reason) {
    if (!mounted) return;

    if (ModalRoute.of(context)?.isCurrent != true) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => _buildStatusDialog(
        title: '⛔ حسابك معلق',
        reason: reason,
        description: 'تم تعليق حسابك مؤقتاً',
        additionalInfo:
            'لا يمكنك استقبال رحلات جديدة حالياً. يرجى التواصل مع الدعم الفني.',
      ),
    );
  }

  void showBlockedDialog(String reason) {
    if (!mounted) return;

    if (ModalRoute.of(context)?.isCurrent != true) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => _buildStatusDialog(
        title: '⛔ حسابك محظور',
        reason: reason,
        description: 'تم حظر حسابك',
        additionalInfo:
            'لا يمكنك استقبال رحلات جديدة حالياً. يرجى التواصل مع الدعم الفني.',
      ),
    );
  }

  Widget _buildStatusDialog({
    required String title,
    required String reason,
    required String description,
    required String additionalInfo,
  }) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Center(
          child: Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.red,
              fontSize: 24,
            ),
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.block, color: Colors.red, size: 60),
              const SizedBox(height: 16),
              Text(
                description,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Divider(thickness: 2),
              const SizedBox(height: 8),
              const Text(
                '📝 السبب:',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.tintOf(Colors.red),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.edgeOf(Colors.red)),
                ),
                child: Text(
                  reason,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, height: 1.5),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                additionalInfo,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: context.palette.textSecondary,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        actions: [
          Center(
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                padding:
                    const EdgeInsets.symmetric(horizontal: 40, vertical: 12),
              ),
              child: const Text(
                'تواصل مع الدعم الآن',
                style: TextStyle(color: Colors.white, fontSize: 16),
              ),
              onPressed: () async {
                Get.back();
                final whatsappUrl = Uri.parse("https://wa.me/9647712998898");
                if (await canLaunchUrl(whatsappUrl)) {
                  await launchUrl(whatsappUrl,
                      mode: LaunchMode.externalApplication);
                } else {
                  Get.snackbar("خطأ", "لا يمكن فتح WhatsApp");
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  void setupBalanceListener(Function(double) onBalanceUpdate) {
    final userId = authController.currentUser.value?.id;
    if (userId == null) return;

    _balanceSubscription = BackendAdapter.instance
        .collection('users')
        .doc(userId)
        .snapshots()
        .listen((snapshot) {
      if (!mounted || !snapshot.exists) return;

      final data = snapshot.data();
      final newBalance = (data?['balance'] ?? 0).toDouble();

      if (authController.currentUser.value != null) {
        authController.currentUser.value =
            authController.currentUser.value!.copyWith(
          balance: newBalance,
          additionalData: authController.currentUser.value!.additionalData,
        );
      }

      onBalanceUpdate(newBalance);
    });
  }

  void disposeCommonMixin() {
    _balanceSubscription?.cancel();
    _banDialogTimer?.cancel();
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
          child: Text(
            '⛔ حسابك محظور مؤقتاً',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: Colors.red,
              fontSize: 24,
            ),
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.block, color: Colors.red, size: 60),
              const SizedBox(height: 16),
              const Text(
                'تم حظر حسابك مؤقتاً بسبب الإلغاءات المتكررة',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Divider(thickness: 2),
              const SizedBox(height: 8),
              const Text(
                '📝 السبب:',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.tintOf(Colors.red),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.edgeOf(Colors.red)),
                ),
                child: Text(
                  widget.banReason,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16, height: 1.5),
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
                    const Icon(Icons.timer, color: Colors.orange),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'ينتهي في:',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          remainingTime,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.orange.shade700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'لا يمكنك إنشاء رحلات جديدة حالياً.\nسيتم رفع الحظر تلقائياً بعد انتهاء المدة.',
                textAlign: TextAlign.center,
                style:
                    TextStyle(fontSize: 14, color: context.palette.textSecondary, height: 1.5),
              ),
            ],
          ),
        ),
        actions: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red,
                    side: const BorderSide(color: Colors.red),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const Icon(Icons.logout, size: 18),
                  label:
                      const Text('تسجيل خروج', style: TextStyle(fontSize: 14)),
                  onPressed: widget.onLogout,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: const Icon(Icons.support_agent, size: 18),
                  label: const Text('الدعم', style: TextStyle(fontSize: 14)),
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
