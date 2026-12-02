import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/zien_cash/zaincash_service_cloud.dart';
import 'package:basra_taksi/utils/ui/unified_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:basra_taksi/services/backend_adapter.dart';
import 'package:basra_taksi/controllers/wallet_controller.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/core/theme/app_spacing.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class BaseWalletHelper {
  static const String whatsappNumber = '+9647712998898';

  static void showZainCashDialog() {
    final context = Get.context!;
    final amountController = TextEditingController();
    final RxBool isProcessing = false.obs;
    Get.find<ZainCashService>();
    Get.dialog(
      Dialog(
        shape: const RoundedRectangleBorder(borderRadius: AppSpacing.borderLg),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    color: context.tintOf(Colors.purple), shape: BoxShape.circle),
                child:
                    const Icon(Icons.payment, size: 40, color: Colors.purple),
              ),
              AppSpacing.vLg,
              const Text('الدفع بزين كاش',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              AppSpacing.vSm,
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: context.tintOf(Colors.purple),
                  borderRadius: AppSpacing.borderSm,
                ),
                child: Text(
                  '✅ دفع آمن وسريع\n💳 الحد الأدنى: 5000 د.ع',
                  style: TextStyle(fontSize: 13, color: context.palette.textPrimary),
                  textAlign: TextAlign.center,
                ),
              ),
              AppSpacing.vLg,
              TextFormField(
                controller: amountController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'المبلغ بالدينار العراقي',
                  hintText: 'مثال: 10000',
                  prefixIcon: Icon(Icons.attach_money),
                  suffixText: 'د.ع',
                  contentPadding:
                      EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                  border: OutlineInputBorder(
                      borderRadius: AppSpacing.borderMd),
                  helperText: 'سيتم إضافة المبلغ لرصيدك مباشرة بعد الدفع',
                  helperMaxLines: 2,
                ),
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'الرجاء إدخال المبلغ';
                  }

                  final amount = int.tryParse(value);
                  if (amount == null) {
                    return 'الرجاء إدخال رقم صالح';
                  }

                  if (amount < 5000) {
                    return 'المبلغ يجب أن لا يقل عن 5000 د.ع';
                  }

                  return null;
                },
              ),
              AppSpacing.vXl,
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Get.back(),
                      child: const Text('إلغاء'),
                    ),
                  ),
                  AppSpacing.hMd,
                  Expanded(
                    flex: 2,
                    child: Obx(() => ElevatedButton.icon(
                          onPressed: isProcessing.value
                              ? null
                              : () async {
                                  final amount = int.tryParse(
                                      amountController.text.trim());
                                  if (amount == null || amount < 5000) {
                                    Get.snackbar(
                                      'خطأ',
                                      'الحد الأدنى للشحن 5000 د.ع',
                                      snackPosition: SnackPosition.BOTTOM,
                                      backgroundColor: Colors.red,
                                      colorText: Colors.white,
                                    );
                                    return;
                                  }

                                  isProcessing.value = true;
                                  Get.back();

                                  try {
                                    final zainCashService =
                                        Get.find<ZainCashService>();
                                    final authController =
                                        Get.find<AuthController>();
                                    final userId =
                                        authController.currentUser.value?.id;

                                    if (userId == null) {
                                      throw 'المستخدم غير مسجل دخول';
                                    }

                                    final result =
                                        await zainCashService.initiateTopUp(
                                      userId: userId,
                                      amount: amount.toDouble(),
                                      description: 'شحن رصيد عبر زين كاش',
                                    );

                                    if (result['success'] == true) {
                                      await zainCashService.openPaymentPage(
                                        Get.context!,
                                        result['paymentUrl'],
                                      );
                                    } else {
                                      Get.snackbar(
                                        'خطأ',
                                        result['message'] ??
                                            'فشل في إنشاء المعاملة',
                                        snackPosition: SnackPosition.BOTTOM,
                                        backgroundColor: Colors.red,
                                        colorText: Colors.white,
                                      );
                                    }
                                  } catch (e) {
                                    UnifiedToast.error(
                                      'فشل في معالجة الدفع: $e',
                                    );
                                    logger.w('فشل في معالجة الدفع: $e');
                                  } finally {
                                    isProcessing.value = false;
                                  }
                                },
                          icon: isProcessing.value
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    valueColor:
                                        AlwaysStoppedAnimation(Colors.white),
                                  ),
                                )
                              : const Icon(Icons.check_circle),
                          label: Text(isProcessing.value
                              ? 'جاري المعالجة...'
                              : 'متابعة الدفع'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.purple,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(48),
                            shape: const RoundedRectangleBorder(
                                borderRadius: AppSpacing.borderMd),
                          ),
                        )),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget buildBalanceCard({
    required double balance,
    required String title,
    required String subtitle,
    Gradient? gradient,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: gradient ??
            LinearGradient(
              colors: [
                Colors.blue.shade600,
                Colors.blue.shade800,
                Colors.indigo.shade900
              ],
              begin: AlignmentDirectional.topEnd,
              end: AlignmentDirectional.bottomStart,
            ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.withValues(alpha: 0.3),
            blurRadius: 20,
            offset: const Offset(0, 10),
            spreadRadius: 2,
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title,
                  style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 16,
                      fontWeight: FontWeight.w500)),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: AppSpacing.borderXl),
                child: Text(subtitle,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          AppSpacing.vLg,
          Text(
            '${balance.toStringAsFixed(2)} د.ع',
            style: const TextStyle(
                color: Colors.white,
                fontSize: 36,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2),
          ),
          AppSpacing.vSm,
          Container(
              height: 4,
              width: 60,
              decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2))),
        ],
      ),
    );
  }

  static Widget buildActionButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onPressed,
  }) {
    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        elevation: 4,
        shadowColor: color.withValues(alpha: 0.3),
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: const RoundedRectangleBorder(borderRadius: AppSpacing.borderLg),
      ),
      child: Column(
        children: [
          Icon(icon, size: 28),
          AppSpacing.vSm,
          Text(label,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  static Widget buildPaymentMethod({required BuildContext context, 
    required IconData icon,
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
    bool isComingSoon = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppSpacing.borderLg,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(color: context.palette.border),
          borderRadius: AppSpacing.borderLg,
          color: isComingSoon ? context.palette.surfaceVariant : context.palette.surface,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: AppSpacing.borderMd),
              child: Icon(icon, color: color, size: 24),
            ),
            AppSpacing.hLg,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(title,
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color:
                                  isComingSoon ? context.palette.textSecondary : context.palette.textPrimary)),
                      if (isComingSoon) ...[
                        AppSpacing.hSm,
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                              color: Colors.orange.shade100,
                              borderRadius: AppSpacing.borderSm),
                          child: Text('قريباً',
                              style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.orange.shade700)),
                        ),
                      ],
                    ],
                  ),
                  AppSpacing.vXs,
                  Text(subtitle,
                      style: TextStyle(color: context.palette.textSecondary, fontSize: 14)),
                ],
              ),
            ),
            Icon(Icons.arrow_forward_ios, color: context.palette.textDisabled, size: 16),
          ],
        ),
      ),
    );
  }

  static Widget buildLowBalanceWarning({required BuildContext context, required VoidCallback onRecharge}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
            colors: [context.tintOf(Colors.orange), Colors.orange.shade100],
            begin: AlignmentDirectional.topEnd,
            end: AlignmentDirectional.bottomStart),
        borderRadius: AppSpacing.borderLg,
        border: Border.all(color: context.edgeOf(Colors.orange), width: 1),
        boxShadow: [
          BoxShadow(
              color: Colors.orange.withValues(alpha: 0.1),
              blurRadius: 10,
              offset: const Offset(0, 4))
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: Colors.orange.shade100,
                borderRadius: AppSpacing.borderMd),
            child: Icon(Icons.warning_amber_rounded,
                color: Colors.orange.shade700, size: 28),
          ),
          AppSpacing.hLg,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('رصيدك منخفض!',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: context.inkOf(Colors.orange, 800))),
                AppSpacing.vXs,
                Text('برجاء شحن حسابك بالرصيد',
                    style:
                        TextStyle(fontSize: 14, color: Colors.orange.shade700)),
              ],
            ),
          ),
          AppSpacing.hMd,
          ElevatedButton(
            onPressed: onRecharge,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange.shade600,
              foregroundColor: Colors.white,
              elevation: 2,
              shape: const RoundedRectangleBorder(
                  borderRadius: AppSpacing.borderSm),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            ),
            child: const Text('شحن الآن',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  static void showAddBalanceDialog() {
    final context = Get.context!;
    Get.bottomSheet(
      Container(
        padding: EdgeInsets.fromLTRB(
            24, 24, 24, 24 + Get.mediaQuery.viewPadding.bottom),
        decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
                width: 50,
                height: 5,
                decoration: BoxDecoration(
                    color: context.palette.border,
                    borderRadius: BorderRadius.circular(2.5))),
            AppSpacing.vXl,
            const Text('إضافة رصيد',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
            AppSpacing.vSm,
            Text('اختر طريقة إضافة الرصيد المناسبة لك',
                style: TextStyle(color: context.palette.textSecondary, fontSize: 16)),
            AppSpacing.vXxl,
            buildPaymentMethod(context: context, icon: Icons.confirmation_number,
              title: 'كود الشحن',
              subtitle: 'أدخل كود الشحن الخاص بك',
              color: Colors.blue,
              onTap: () {
                Get.back();
                showVoucherDialog();
              },
            ),
            AppSpacing.vMd,
            buildPaymentMethod(context: context, icon: Icons.payment,
              title: 'زين كاش',
              subtitle: 'دفع آمن وسريع',
              color: Colors.purple,
              onTap: () {
                Get.back();
                showZainCashDialog();
              },
            ),
            AppSpacing.vMd,
            buildPaymentMethod(context: context, icon: Icons.credit_card,
              title: 'بطاقة ائتمان',
              subtitle: 'قريباً - ادفع بالبطاقة البنكية',
              color: Colors.green,
              isComingSoon: true,
              onTap: () {
                Get.back();
                Get.snackbar('قريباً', 'سيتم تفعيل الدفع بالبطاقة قريباً',
                    snackPosition: SnackPosition.BOTTOM,
                    backgroundColor: Colors.green,
                    colorText: Colors.white);
              },
            ),
            AppSpacing.vXxl,
          ],
        ),
      ),
      isScrollControlled: true,
    );
  }

  static void showVoucherDialog() {
    final context = Get.context!;
    final voucherController = TextEditingController();
    final walletController = Get.find<WalletController>();

    Get.dialog(
      Dialog(
        shape: const RoundedRectangleBorder(borderRadius: AppSpacing.borderLg),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                    color: context.tintOf(Colors.blue), shape: BoxShape.circle),
                child: const Icon(Icons.confirmation_number_outlined,
                    size: 40, color: Colors.blue),
              ),
              AppSpacing.vLg,
              Text('شحن رصيد المحفظة',
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: context.palette.textPrimary)),
              AppSpacing.vSm,
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: context.tintOf(Colors.blue),
                    borderRadius: AppSpacing.borderSm),
                child: Text(
                  '📌 احصل على كود الشحن من الإدارة عبر واتساب\nوأدخله هنا ليضاف رصيدك فوراً ✅',
                  style: TextStyle(
                      fontSize: 13, color: context.palette.textPrimary, height: 1.4),
                  textAlign: TextAlign.center,
                ),
              ),
              AppSpacing.vMd,
              TextField(
                controller: voucherController,
                decoration: InputDecoration(
                  hintText: 'مثال: ABC123XYZ',
                  hintStyle: TextStyle(color: context.palette.textSecondary, fontSize: 14),
                  contentPadding:
                      const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                  border: const OutlineInputBorder(
                      borderRadius: AppSpacing.borderMd),
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 2),
                inputFormatters: [UpperCaseTextFormatter()],
              ),
              AppSpacing.vXl,
              OutlinedButton.icon(
                onPressed: () => openWhatsAppChat(),
                icon: const Icon(Icons.chat_outlined, color: Colors.green),
                label: const Text('طلب كود عبر واتساب'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.green,
                  side: const BorderSide(color: Colors.green),
                  minimumSize: const Size.fromHeight(48),
                  shape: const RoundedRectangleBorder(
                      borderRadius: AppSpacing.borderMd),
                ),
              ),
              AppSpacing.vLg,
              Row(
                children: [
                  Expanded(
                      child: TextButton(
                          onPressed: () => Get.back(),
                          child: Text('إلغاء',
                              style: TextStyle(
                                  fontSize: 15, color: context.palette.textSecondary)))),
                  AppSpacing.hMd,
                  Expanded(
                    child: Obx(() => ElevatedButton(
                          onPressed: walletController.isLoading.value
                              ? null
                              : () {
                                  if (voucherController.text.isNotEmpty) {
                                    walletController
                                        .redeemVoucher(voucherController.text);
                                    Get.back();
                                  }
                                },
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            backgroundColor:
                                const Color.fromARGB(255, 198, 243, 33),
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(48),
                            shape: const RoundedRectangleBorder(
                                borderRadius: AppSpacing.borderMd),
                          ),
                          child: walletController.isLoading.value
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      valueColor:
                                          AlwaysStoppedAnimation(Colors.white)),
                                )
                              : const Text('استخدام الكود',
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 14)),
                        )),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static void showWithdrawDialog({required String userType}) {
    final context = Get.context!;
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
                  color: context.tintOf(Colors.green), shape: BoxShape.circle),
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
                    Text('الرصيد المتاح: ',
                        style:
                            TextStyle(color: context.palette.textSecondary, fontSize: 14)),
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
                  child: const Column(
                    children: [
                      RadioListTile<String>(
                        value: 'manual',
                        title: Text('سحب يدوي (عبر الإدارة)'),
                        subtitle: Text('يتم التحويل خلال 24 ساعة',
                            style: TextStyle(fontSize: 12)),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                      RadioListTile<String>(
                        value: 'zaincash',
                        title: Text('زين كاش (تحويل سريع)'),
                        subtitle: Text('سيتم معالجة الطلب خلال 24 ساعة',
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
                decoration: InputDecoration(
                  labelText: 'المبلغ المراد سحبه *',
                  suffixText: 'د.ع',
                  border: const OutlineInputBorder(),
                  prefixIcon: const Icon(Icons.payments),
                  helperText: withdrawMethod.value == 'zaincash'
                      ? 'الحد الأدنى: 1000 د.ع'
                      : 'الحد الأدنى: 50 د.ع',
                ),
              ),
              AppSpacing.vMd,
              Obx(() => withdrawMethod.value == 'zaincash'
                  ? TextField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'رقم زين كاش *',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.phone_android),
                        helperText: 'رقم المحفظة لاستلام المبلغ',
                        hintText: '07XXXXXXXXX',
                      ),
                    )
                  : TextField(
                      controller: phoneController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'رقم الهاتف *',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.phone),
                        helperText: 'للتواصل معك بخصوص السحب',
                      ),
                    )),
              AppSpacing.vMd,
              Obx(() => Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: withdrawMethod.value == 'zaincash'
                          ? context.tintOf(Colors.purple)
                          : context.tintOf(Colors.blue),
                      borderRadius: AppSpacing.borderSm,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline,
                            size: 18,
                            color: withdrawMethod.value == 'zaincash'
                                ? Colors.purple
                                : Colors.blue),
                        AppSpacing.hSm,
                        Expanded(
                          child: Text(
                            withdrawMethod.value == 'zaincash'
                                ? 'سيتم معالجة طلب السحب وتحويل المبلغ لرقم زين كاش خلال 24 ساعة'
                                : 'سيتم إرسال طلبك للإدارة وسيتم التواصل معك خلال 24 ساعة لإتمام التحويل',
                            style: TextStyle(
                                fontSize: 12, color: context.palette.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  )),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Get.back(), child: const Text('إلغاء')),
          Obx(() => ElevatedButton.icon(
                onPressed: () {
                  final amount = double.tryParse(amountController.text);
                  final phone = phoneController.text.trim();
                  final method = withdrawMethod.value;

                  final minAmount = method == 'zaincash' ? 1000.0 : 50.0;
                  if (amount == null || amount < minAmount) {
                    UnifiedToast.error(
                      'الحد الأدنى للسحب ${minAmount.toInt()} د.ع',
                    );
                    return;
                  }

                  if (phone.isEmpty) {
                    UnifiedToast.error(
                      method == 'zaincash'
                          ? 'يرجى إدخال رقم زين كاش'
                          : 'يرجى إدخال رقم هاتفك',
                    );
                    return;
                  }

                  Get.back();
                  processWithdraw(amount, phone, method, userType);
                },
                icon: const Icon(Icons.check_circle),
                label: const Text('إرسال الطلب'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: withdrawMethod.value == 'zaincash'
                      ? Colors.purple
                      : Colors.green,
                  foregroundColor: Colors.white,
                ),
              )),
        ],
      ),
    );
  }

  static void openWhatsAppChat() async {
    String phoneNumber = whatsappNumber.replaceAll(' ', '');
    if (phoneNumber.startsWith('+')) {
      phoneNumber = phoneNumber.substring(1);
    }

    const message = 'مرحباً، أريد طلب كود شحن جديد للمحفظة الإلكترونية';
    final url = Uri.parse(
        'https://wa.me/$phoneNumber?text=${Uri.encodeComponent(message)}');

    try {
      if (await canLaunchUrl(url)) {
        await launchUrl(url, mode: LaunchMode.externalApplication);
      } else {
        Get.snackbar('لا يمكن فتح واتساب', 'تحقق من تثبيت واتساب على جهازك',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: Colors.orange,
            colorText: Colors.white);
      }
    } catch (e) {
      Get.snackbar('خطأ', 'تعذر فتح واتساب، حاول مرة أخرى',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.orange,
          colorText: Colors.white);
    }
  }

  static Future<void> processWithdraw(
      double amount, String phone, String method, String userType) async {
    try {
      Get.find<ZainCashService>();

      final authController = Get.find<AuthController>();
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

      if (method == 'zaincash') {
        try {
          final zainCashService = Get.find<ZainCashService>();

          Get.dialog(
            const Center(
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      AppSpacing.vLg,
                      Text('جاري معالجة طلب السحب...'),
                    ],
                  ),
                ),
              ),
            ),
            barrierDismissible: false,
          );

          final result = await zainCashService.initiateWithdrawal(
            userId: userId!,
            amount: amount,
            phoneNumber: phone,
            description: 'سحب أرباح من التطبيق',
          );

          Get.back();

          if (result['success'] == true) {
            Get.snackbar(
              '✅ تم إرسال الطلب',
              result['message'] ?? 'سيتم معالجة طلبك خلال 24 ساعة',
              snackPosition: SnackPosition.BOTTOM,
              backgroundColor: Colors.green,
              colorText: Colors.white,
              duration: const Duration(seconds: 4),
            );
          } else {
            Get.snackbar(
              'خطأ',
              result['message'] ?? 'فشل في إرسال الطلب',
              snackPosition: SnackPosition.BOTTOM,
              backgroundColor: Colors.red,
              colorText: Colors.white,
            );
          }
          return;
        } catch (e) {
          Get.back();
          Get.snackbar(
            'خطأ',
            'فشل في معالجة السحب عبر زين كاش: $e',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: Colors.red,
            colorText: Colors.white,
          );
          return;
        }
      }

      await BackendAdapter.instance.collection('withdrawal_requests').add({
        'userId': userId,
        'userName': authController.currentUser.value?.name ?? '',
        'userType': userType,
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
      Get.snackbar(
        'خطأ',
        'فشل في إرسال الطلب. يرجى المحاولة مرة أخرى',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }
}

class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    return TextEditingValue(
        text: newValue.text.toUpperCase(), selection: newValue.selection);
  }
}
