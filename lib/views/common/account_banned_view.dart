import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/widgets/state_views.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/routes/app_routes.dart';

class AccountBannedView extends StatefulWidget {
  const AccountBannedView({super.key});

  @override
  State<AccountBannedView> createState() => _AccountBannedViewState();
}

class _AccountBannedViewState extends State<AccountBannedView> {
  final AuthController authController = Get.find<AuthController>();

  String? banReason;
  DateTime? bannedUntil;
  DateTime? bannedAt;
  int cancellationsCount = 0;
  bool isLoadingData = true;
  bool isChecking = false;

  @override
  void initState() {
    super.initState();
    _loadBanData();
    _startAutoCheckTimer();
  }

  Future<void> _loadBanData() async {
    try {
      final userId = authController.currentUser.value?.id;
      if (userId == null) return;

      final data = await UnifiedApiService.to.getUser(userId);
      if (!mounted) return;
      if (data != null) {
        setState(() {
          banReason = data['banReason'];
          bannedUntil = data['bannedUntil'] != null
              ? DateTime.tryParse(data['bannedUntil'].toString())
              : null;
          bannedAt = data['bannedAt'] != null
              ? DateTime.tryParse(data['bannedAt'].toString())
              : null;
          cancellationsCount = data['dailyCancellationsCount'] ?? 0;
          isLoadingData = false;
        });

        if (bannedUntil != null && DateTime.now().isAfter(bannedUntil!)) {
          await _checkAndLiftBan();
        }
      }
    } catch (e) {
      if (mounted) setState(() => isLoadingData = false);
      logger.e('❌ خطأ في تحميل بيانات الحظر: $e');
    }
  }

  void _startAutoCheckTimer() {
    Future.delayed(const Duration(minutes: 1), () {
      if (!mounted) return;
      _checkAndLiftBan();
      _startAutoCheckTimer();
    });
  }

  Future<void> _checkAndLiftBan() async {
    if (isChecking) return;
    setState(() => isChecking = true);

    try {
      final userId = authController.currentUser.value?.id;
      if (userId == null) return;

      final data = await UnifiedApiService.to.getUser(userId);
      if (data == null) return;

      final isBanned = data['isBanned'] == true;
      final bannedUntilStr = data['bannedUntil']?.toString();
      final bannedUntilDate =
          bannedUntilStr != null ? DateTime.tryParse(bannedUntilStr) : null;

      final banExpired =
          bannedUntilDate == null || DateTime.now().isAfter(bannedUntilDate);

      if (!isBanned || banExpired) {
        await UnifiedApiService.to.updateUser(userId, {
          'isBanned': false,
          'bannedUntil': null,
          'banReason': null,
          'bannedAt': null,
          'dailyCancellationsCount': 0,
          'lastCancellationDate': null,
        });

        Get.snackbar(
          '🎉 تم رفع الحظر',
          'يمكنك الآن استخدام التطبيق بشكل طبيعي',
          snackPosition: SnackPosition.TOP,
          backgroundColor: Colors.green.shade600,
          colorText: Colors.white,
          duration: const Duration(seconds: 3),
        );

        await Future.delayed(const Duration(milliseconds: 500));
        final userType = authController.currentUser.value?.userType;
        if (userType == UserType.driver) {
          Get.offAllNamed(AppRoutes.DRIVER_HOME);
        } else {
          Get.offAllNamed(AppRoutes.RIDER_HOME);
        }
      } else if (mounted) {
        setState(() {
          bannedUntil = bannedUntilDate;
          banReason = data['banReason'];
          cancellationsCount = data['dailyCancellationsCount'] ?? 0;
        });
      }
    } catch (e) {
      logger.e('❌ خطأ في فحص رفع الحظر: $e');
    } finally {
      if (mounted) setState(() => isChecking = false);
    }
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'غير محدد';
    return '${date.day}/${date.month}/${date.year} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
  }

  String _getRemainingTime() {
    if (bannedUntil == null) return 'غير محدد';

    final remaining = bannedUntil!.difference(DateTime.now());
    if (remaining.isNegative) {
      return 'انتهى الحظر - جارٍ التحديث...';
    }

    final hours = remaining.inHours;
    final minutes = remaining.inMinutes.remainder(60);

    if (hours > 0) {
      return '$hours ساعة و $minutes دقيقة';
    } else if (minutes > 0) {
      return '$minutes دقيقة';
    } else {
      return 'أقل من دقيقة';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.palette.background,
      appBar: AppBar(
        title: const Text('حساب محظور مؤقتاً'),
        backgroundColor: AppColors.dangerDark,
        foregroundColor: Colors.white,
        centerTitle: true,
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: isLoadingData
            ? const SkeletonList(itemCount: 4)
            : RefreshIndicator(
                onRefresh: _checkAndLiftBan,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      const SizedBox(height: 40),
                      Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(
                          color: Colors.red.shade100,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.block,
                          size: 60,
                          color: Colors.red.shade600,
                        ),
                      ),
                      const SizedBox(height: 32),
                      Text(
                        'تم حظر حسابك مؤقتاً',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: Colors.red.shade700,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'تم حظر حسابك مؤقتاً بسبب الإلغاءات المتكررة',
                        style: TextStyle(
                          fontSize: 16,
                          color: context.palette.textSecondary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 32),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: context.palette.surface,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.05),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.info_outline,
                                    color: Colors.red.shade600),
                                const SizedBox(width: 8),
                                const Text(
                                  'تفاصيل الحظر',
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 24),
                            _buildDetailRow('السبب:', banReason ?? 'غير محدد'),
                            _buildDetailRow(
                                'عدد الإلغاءات:', '$cancellationsCount مرة'),
                            _buildDetailRow(
                                'تاريخ الحظر:', _formatDate(bannedAt)),
                            _buildDetailRow(
                                'ينتهي في:', _formatDate(bannedUntil)),
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: context.tintOf(Colors.orange),
                                borderRadius: BorderRadius.circular(8),
                                border:
                                    Border.all(color: context.edgeOf(Colors.orange)),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.timer,
                                      color: Colors.orange.shade700),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'الوقت المتبقي',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: context.inkOf(Colors.orange, 900),
                                          ),
                                        ),
                                        Text(
                                          _getRemainingTime(),
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.orange.shade700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: context.tintOf(Colors.blue),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: context.edgeOf(Colors.blue)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.lightbulb_outline,
                                    color: Colors.blue.shade700),
                                const SizedBox(width: 8),
                                Text(
                                  'نصائح لتجنب الحظر',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: context.inkOf(Colors.blue, 900),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            _buildTip('تأكد من التزامك بالرحلة قبل قبولها'),
                            _buildTip('تواصل مع الطرف الآخر قبل الإلغاء'),
                            _buildTip('استخدم خاصية الإلغاء بحكمة'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 32),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton.icon(
                          onPressed: isChecking ? null : _checkAndLiftBan,
                          icon: isChecking
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh),
                          label: Text(
                            isChecking
                                ? 'جارٍ الفحص...'
                                : 'تحقق من حالة الحساب',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blue.shade600,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton(
                        onPressed: () async {
                          await authController.signOut();
                          Get.offAllNamed(AppRoutes.USER_TYPE_SELECTION);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red.shade600,
                          side: BorderSide(color: Colors.red.shade600),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 32,
                            vertical: 12,
                          ),
                        ),
                        child: const Text('تسجيل الخروج'),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: context.palette.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTip(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_circle, size: 16, color: Colors.blue.shade600),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 14,
                color: context.inkOf(Colors.blue, 800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
