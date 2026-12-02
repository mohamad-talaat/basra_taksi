import 'package:basra_taksi/utils/ui/iraqi_currency_helper.dart';
import 'package:basra_taksi/utils/wallet/base_wallet_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/services/backend_adapter.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/core/theme/app_spacing.dart';

class DriverWalletView extends StatefulWidget {
  const DriverWalletView({super.key});

  @override
  State<DriverWalletView> createState() => _DriverWalletViewState();
}

class _DriverWalletViewState extends State<DriverWalletView> {
  final DriverController driverController = Get.find();
  final AuthController authController = AuthController.to;

  @override
  void initState() {
    super.initState();
    driverController.fetchEarningsOverview();
    _ensureBalanceIsUpToDate();
  }

  Widget _buildQuickActions() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: AppSpacing.borderLg,
        border: Border.all(color: context.palette.border.withValues(alpha: 0.6)),
        boxShadow: [
          BoxShadow(
            color: context.palette.shadow,
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'إجراءات سريعة',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          AppSpacing.vXl,
          Row(
            children: [
              Expanded(
                child: BaseWalletHelper.buildActionButton(
                  icon: Icons.add_circle_outline,
                  label: 'إضافة رصيد',
                  color: Colors.green,
                  onPressed: () => BaseWalletHelper.showAddBalanceDialog(),
                ),
              ),
              AppSpacing.hLg,
              Expanded(
                child: BaseWalletHelper.buildActionButton(
                  icon: Icons.account_balance,
                  label: 'سحب الأموال',
                  color: Colors.teal,
                  onPressed: () =>
                      BaseWalletHelper.showWithdrawDialog(userType: 'driver'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              Expanded(
                child: _buildQuickActionButton(
                  'إحصائيات مفصلة',
                  Icons.analytics,
                  Colors.deepPurple,
                  () => _showDetailedStatistics(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _ensureBalanceIsUpToDate() async {
    final userId = authController.currentUser.value?.id;
    if (userId == null) return;

    try {
      final userDoc =
          await BackendAdapter.instance.collection('users').doc(userId).get();

      if (userDoc.exists) {
        final data = userDoc.data();
        final balance = (data?['balance'] ?? 0).toDouble();

        if (authController.currentUser.value != null) {
          authController.currentUser.value =
              authController.currentUser.value!.copyWith(
            balance: balance,
            additionalData: authController.currentUser.value!.additionalData,
          );
        }
        driverController.currentBalance.value = balance;
      }
    } catch (e) {
      logger.w('⚠️ خطأ في تحديث الرصيد: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.palette.background,
      appBar: AppBar(
        title: const Text('المحفظة'),
        actions: [
          IconButton(
            onPressed: () =>
                BaseWalletHelper.showWithdrawDialog(userType: 'driver'),
            icon: const Icon(Icons.account_balance),
            tooltip: 'سحب الأموال',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await driverController.loadEarningsData();
          await authController
              .loadUserData(authController.currentUser.value!.id);
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(context).bottom),
          child: Column(
            children: [
              _buildBalanceCard(),
              AppSpacing.vXl,
              _buildQuickActions(),
              AppSpacing.vXl,
              _buildEarningsOverview(),
              AppSpacing.vXl,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBalanceCard() {
    return Container(
      margin: const EdgeInsets.all(AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.xxl),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [AppColors.primaryDark, AppColors.primary],
        ),
        borderRadius: AppSpacing.borderXl,
        boxShadow: [
          BoxShadow(
            color: Colors.blue.withValues(alpha: 0.3),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.account_balance_wallet,
                color: Colors.white,
                size: 30,
              ),
              const SizedBox(width: 10),
              const Flexible(
                child: Text(
                  'الرصيد الحالي',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Text(
                  'متاح للسحب',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          AppSpacing.vXl,
          Obx(() {
            final userBalance =
                authController.currentUser.value?.balance ?? 0.0;

            final roundedBalance =
                IraqiCurrencyHelper.roundDownTo250(userBalance);
            return FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                '$roundedBalance د.ع',
                maxLines: 1,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 36,
                  fontWeight: FontWeight.bold,
                ),
              ),
            );
          }),
          const SizedBox(height: 10),
          Text(
            'آخر تحديث: ${DateTime.now().hour}:${DateTime.now().minute.toString().padLeft(2, '0')}',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.8),
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEarningsOverview() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: AppSpacing.borderLg,
        border: Border.all(color: context.palette.border.withValues(alpha: 0.6)),
        boxShadow: [
          BoxShadow(
            color: context.palette.shadow,
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'نظرة عامة على الأرباح',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          AppSpacing.vXl,
          Row(
            children: [
              Expanded(
                child: _buildEarningsCard(
                  'اليوم',
                  Obx(() => Text(
                        '${IraqiCurrencyHelper.roundDownTo250(driverController.todayEarnings.value)} د.ع',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.blue,
                        ),
                      )),
                  Icons.today,
                  Colors.blue,
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: _buildEarningsCard(
                  'الأسبوع',
                  Obx(() => Text(
                        '${IraqiCurrencyHelper.roundDownTo250(driverController.weekEarnings.value)} د.ع',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.green,
                        ),
                      )),
                  Icons.calendar_view_week,
                  Colors.green,
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              Expanded(
                child: _buildEarningsCard(
                  'الشهر',
                  Obx(() => Text(
                        '${IraqiCurrencyHelper.roundDownTo250(driverController.monthEarnings.value)} د.ع',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.purple,
                        ),
                      )),
                  Icons.calendar_month,
                  Colors.purple,
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: _buildEarningsCard(
                  'رحلات اليوم',
                  Obx(() => Text(
                        '${driverController.completedTripsToday.value} رحلة',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.orange,
                        ),
                      )),
                  Icons.directions_car,
                  Colors.orange,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEarningsCard(
      String title, Widget amount, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 30),
          const SizedBox(height: 10),
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: color,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 5),
          amount,
        ],
      ),
    );
  }

  Widget _buildQuickActionButton(
      String title, IconData icon, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 30),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: color,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  void _showWithdrawDialogOLD() {
    final TextEditingController amountController = TextEditingController();
    final TextEditingController phoneController = TextEditingController();
    final RxString withdrawMethod = 'manual'.obs;

    Get.dialog(
      AlertDialog(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: context.tintOf(Colors.green),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.account_balance,
                  color: Colors.green, size: 24),
            ),
            AppSpacing.hMd,
            const Text('سحب الأرباح'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.tintOf(Colors.green),
                  borderRadius: AppSpacing.borderSm,
                  border: Border.all(color: context.edgeOf(Colors.green)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.account_balance_wallet,
                        color: Colors.green, size: 20),
                    AppSpacing.hSm,
                    Text(
                      'الرصيد المتاح: ',
                      style: TextStyle(
                          color: context.palette.textSecondary, fontSize: 14),
                    ),
                    Text(
                      '${IraqiCurrencyHelper.roundDownTo250(authController.currentUser.value?.balance ?? 0.0)} د.ع',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: Colors.green,
                      ),
                    ),
                  ],
                ),
              ),
              AppSpacing.vLg,
              const Text('طريقة السحب:',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              AppSpacing.vSm,
              Obx(() => RadioGroup<String>(
                  groupValue: withdrawMethod.value,
                  onChanged: (v) {
                    if (v != null) withdrawMethod.value = v;
                  },
                  child: Column(
                    children: [
                      const RadioListTile<String>(
                        value: 'manual',
                        title: Text('سحب يدوي (عبر الإدارة)'),
                        subtitle: Text('يتم التحويل خلال 24 ساعة',
                            style: TextStyle(fontSize: 12)),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                      RadioListTile<String>(
                        value: 'zaincash',
                        title: Row(
                          children: [
                            const Text('زين كاش'),
                            AppSpacing.hSm,
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: context.isDarkTheme
                                    ? context.tintOf(Colors.orange)
                                    : Colors.orange.shade100,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text('قريباً',
                                  style: TextStyle(
                                      fontSize: 10, color: Colors.orange)),
                            ),
                          ],
                        ),
                        subtitle: const Text('تحويل فوري إلى زين كاش',
                            style: TextStyle(fontSize: 12)),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ],
                  ))),
              AppSpacing.vLg,
              TextField(
                controller: amountController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'المبلغ المراد سحبه *',
                  suffixText: 'د.ع',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.payments),
                  helperText: 'الحد الأدنى: 50 د.ع',
                ),
              ),
              AppSpacing.vMd,
              TextField(
                controller: phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'رقم الهاتف *',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.phone),
                  helperText: 'للتواصل معك بخصوص السحب',
                ),
              ),
              AppSpacing.vMd,
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.tintOf(Colors.blue),
                  borderRadius: AppSpacing.borderSm,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline, size: 18, color: Colors.blue),
                    AppSpacing.hSm,
                    Expanded(
                      child: Text(
                        'سيتم إرسال طلبك للإدارة وسيتم التواصل معك خلال 24 ساعة لإتمام التحويل',
                        style: TextStyle(
                            fontSize: 12, color: context.palette.textPrimary),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: const Text('إلغاء'),
          ),
          Obx(() => ElevatedButton.icon(
                onPressed: () {
                  final amount = double.tryParse(amountController.text);
                  final phone = phoneController.text.trim();

                  if (amount == null || amount < 50) {
                    Get.snackbar(
                      'خطأ',
                      'الحد الأدنى للسحب 50 د.ع',
                      snackPosition: SnackPosition.BOTTOM,
                      backgroundColor: Colors.red,
                      colorText: Colors.white,
                    );
                    return;
                  }

                  if (phone.isEmpty) {
                    Get.snackbar(
                      'خطأ',
                      'يرجى إدخال رقم هاتفك',
                      snackPosition: SnackPosition.BOTTOM,
                      backgroundColor: Colors.red,
                      colorText: Colors.white,
                    );
                    return;
                  }

                  Get.back();
                  _processWithdraw(amount, phone, withdrawMethod.value);
                },
                icon: const Icon(Icons.check_circle),
                label: const Text('إرسال الطلب'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  foregroundColor: Colors.white,
                ),
              )),
        ],
      ),
    );
  }

  Future<void> _processWithdraw(
      double amount, String phone, String method) async {
    final userId = authController.currentUser.value?.id;
    final currentBalance = authController.currentUser.value?.balance ?? 0.0;

    if (amount > currentBalance) {
      Get.snackbar(
        'خطأ',
        'المبلغ أكبر من الرصيد المتاح',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
      return;
    }

    try {
      await BackendAdapter.instance.collection('withdrawal_requests').add({
        'userId': userId,
        'userName': authController.currentUser.value?.name ?? '',
        'userType': 'driver',
        'phone': phone,
        'amount': amount,
        'method': method,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'processedAt': null,
        'processedBy': null,
        'notes': '',
      });

      Get.snackbar(
        'تم إرسال الطلب ✅',
        'سيتم مراجعة طلبك والتواصل معك على $phone\nخلال 24 ساعة',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.green,
        colorText: Colors.white,
        duration: const Duration(seconds: 4),
      );
    } catch (e) {
      logger.e('خطأ في إرسال طلب السحب: $e');
      Get.snackbar(
        'خطأ',
        'فشل في إرسال الطلب. يرجى المحاولة مرة أخرى',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  void _showEarningsReport() {
    Get.snackbar(
      'قريباً',
      'تقرير الأرباح سيكون متاحاً قريباً',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.orange,
      colorText: Colors.white,
    );
  }

  Future<void> _refreshAllData() async {
    try {
      Get.dialog(
        const AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              AppSpacing.hLg,
              Text('جاري تحديث البيانات...'),
            ],
          ),
        ),
      );

      await Future.wait([
        driverController.loadEarningsData(),
        authController.loadUserData(authController.currentUser.value!.id),
      ]);

      Get.back();
      Get.snackbar(
        'نجح',
        'تم تحديث جميع البيانات بنجاح',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.green,
        colorText: Colors.white,
      );
    } catch (e) {
      Get.back();
      Get.snackbar(
        'خطأ',
        'حدث خطأ أثناء تحديث البيانات',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  void _showDetailedStatistics() {
    Get.bottomSheet(
      Container(
        height: Get.height * 0.6,
        padding: EdgeInsets.fromLTRB(
            20, 20, 20, 20 + Get.mediaQuery.viewPadding.bottom),
        decoration: BoxDecoration(
          color: context.palette.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'إحصائيات مفصلة',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Get.back(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            AppSpacing.vXl,
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    Obx(() => _buildDetailedStatCard(
                          'إجمالي الرحلات المكتملة (آخر 3 أشهر)',
                          '${driverController.quarterTrips.value} رحلة',
                          Icons.directions_car,
                          Colors.blue,
                        )),
                    Obx(() {
                      final trips = driverController.quarterTrips.value;
                      final avg = trips == 0
                          ? 0.0
                          : driverController.quarterEarnings.value / trips;
                      return _buildDetailedStatCard(
                        'إجمالي صافي الأرباح (آخر 3 أشهر)',
                        '${IraqiCurrencyHelper.roundDownTo250(driverController.quarterEarnings.value)} د.ع',
                        Icons.account_balance_wallet,
                        Colors.orange,
                        subtitle: trips == 0
                            ? null
                            : 'متوسط ربح الرحلة: ${IraqiCurrencyHelper.roundDownTo250(avg)} د.ع',
                      );
                    }),
                    Obx(() => _buildDetailedStatCard(
                          'عمولة التطبيق (آخر 3 أشهر)',
                          '${IraqiCurrencyHelper.roundDownTo250(driverController.quarterCommission.value)} د.ع',
                          Icons.percent,
                          Colors.green,
                        )),
                    Obx(() {
                      final date = driverController.quarterBestDayDate.value;
                      final value = date == null
                          ? 'لا توجد رحلات بعد'
                          : '${date.length >= 10 ? date.substring(5).replaceAll('-', '/') : date}  •  ${IraqiCurrencyHelper.roundDownTo250(driverController.quarterBestDayEarnings.value)} د.ع';
                      return _buildDetailedStatCard(
                        'أفضل يوم (آخر 3 أشهر)',
                        value,
                        Icons.star,
                        Colors.purple,
                      );
                    }),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailedStatCard(
      String title, String value, IconData icon, Color color,
      {String? subtitle}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: AppSpacing.borderMd,
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 32),
          AppSpacing.hLg,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                AppSpacing.vXs,
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                if (subtitle != null) ...[
                  AppSpacing.vXs,
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 13,
                      color: color.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return TextEditingValue(
      text: newValue.text.toUpperCase(),
      selection: newValue.selection,
    );
  }
}
