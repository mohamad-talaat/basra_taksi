import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/discount_code_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class PromoCodeDialog {
  static void show({
    required double currentFare,
    required Function(String promoCode, double discountAmount, double finalFare)
        onApplied,
    required VoidCallback onSkipped,
  }) {
    final context = Get.context!;
    final promoCodeController = TextEditingController();
    final RxBool isLoading = false.obs;
    final RxString errorMessage = ''.obs;

    Get.dialog(
      Obx(() => PopScope(
        canPop: !isLoading.value,
        child: AlertDialog(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: context.tintOf(Colors.green),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.discount,
                        color: Colors.green.shade700, size: 22),
                  ),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'هل لديك كود خصم؟',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'أدخل الكود للحصول على خصم على رحلتك',
                      style: TextStyle(
                        fontSize: 10,
                        color: context.palette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: promoCodeController,
                      enabled: !isLoading.value,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        labelText: 'كود الخصم',
                        hintText: 'مثال: SAVE20',
                        prefixIcon: const Icon(Icons.confirmation_number),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(5),
                        ),
                        errorText: errorMessage.value.isEmpty
                            ? null
                            : errorMessage.value,
                      ),
                      onChanged: (_) {
                        if (errorMessage.value.isNotEmpty) {
                          errorMessage.value = '';
                        }
                      },
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: context.tintOf(Colors.blue),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: context.edgeOf(Colors.blue)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'سعر الرحلة الحالي:',
                            style: TextStyle(
                              fontSize: 14,
                              color: context.inkOf(Colors.blue, 900),
                            ),
                          ),
                          Text(
                            '${currentFare.toStringAsFixed(0)} د.ع',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: context.inkOf(Colors.blue, 900),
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
                  onPressed: isLoading.value
                      ? null
                      : () {
                          Get.back();
                          onSkipped();
                        },
                  child: Text(
                    'تخطي',
                    style: TextStyle(
                      color: context.palette.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
                ElevatedButton(
                  onPressed: isLoading.value
                      ? null
                      : () async {
                          final code =
                              promoCodeController.text.trim().toUpperCase();

                          if (code.isEmpty) {
                            errorMessage.value = 'يرجى إدخال كود الخصم';
                            return;
                          }

                          isLoading.value = true;
                          errorMessage.value = '';

                          try {
                            var a = Get.put(DiscountCodeService());
                            final result = await a.validateDiscountCode(
                              code,
                              currentFare,
                            );

                            if (result.isValid) {
                              final discountCode = result.code!;
                              final discountAmount =
                                  discountCode.calculateDiscount(currentFare);
                              final finalFare = currentFare - discountAmount;

                              Get.back();
                              Get.snackbar(
                                'تم التطبيق بنجاح! 🎉',
                                'تم تطبيق خصم ${discountAmount.toStringAsFixed(0)} دينار',
                                backgroundColor: Colors.green,
                                colorText: Colors.white,
                                snackPosition: SnackPosition.TOP,
                                duration: const Duration(seconds: 3),
                                icon: const Icon(Icons.check_circle,
                                    color: Colors.white),
                              );

                              onApplied(code, discountAmount, finalFare);
                            } else {
                              // ✅ رسالة الخادم (منتهي / مستخدم من قبل / غير صالح)
                              // بتتعرض للمستخدم زي ما هي لأنها بالفعل عربي وواضحة
                              // (جاية من discount_codes_routes.js: كود الخصم منتهي
                              // الصلاحية / لقد استخدمت هذا الكود من قبل / غير صحيح...)
                              errorMessage.value = result.message?.toString() ??
                                  'كود الخصم غير صالح';
                            }
                          } catch (e) {
                            // ✅ لا نعرض تفاصيل الخطأ التقنية (DEBUG) للمستخدم أبداً.
                            // بنسجلها في اللوج بس، ونعرض رسالة عربي واضحة بدلاً منها.
                            if (kDebugMode) {
                              logger.w('[PromoCodeDialog] apply error: $e');
                            }
                            errorMessage.value =
                                'تعذر التحقق من الكود، حاول مرة أخرى';
                          } finally {
                            isLoading.value = false;
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    foregroundColor: Colors.white,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
                  child: isLoading.value
                      ? const SizedBox(
                          height: 15,
                          width: 15,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'تطبيق',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                ),
              ],
            )),
      ),
      barrierDismissible: false,
    );
  }
}
