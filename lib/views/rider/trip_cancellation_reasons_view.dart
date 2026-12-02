import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/routes/app_routes.dart';

import '../../main.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class TripCancellationReasonsView extends StatefulWidget {
  const TripCancellationReasonsView({super.key});

  @override
  State<TripCancellationReasonsView> createState() =>
      _TripCancellationReasonsViewState();
}

class _TripCancellationReasonsViewState
    extends State<TripCancellationReasonsView> {
  final TripController tripController = Get.find<TripController>();
  String? selectedReason;
  bool isCancelling = false;

  final List<Map<String, String>> cancellationReasons = [
    {
      'id': 'changed_mind',
      'title': 'غيرت رأيي',
      'description': 'قررت عدم الحاجة للرحلة',
      'icon': '🤔',
    },
    {
      'id': 'driver_delay',
      'title': 'تأخر السائق',
      'description': 'السائق تأخر عن الموعد المحدد',
      'icon': '⏰',
    },
    {
      'id': 'in_hurry',
      'title': 'أنا في عجلة من أمري',
      'description': 'أحتاج لوسيلة نقل أسرع',
      'icon': '🏃‍♂️',
    },
    {
      'id': 'cash_payment',
      'title': 'السائق طلب الدفع نقدي',
      'description': 'السائق يريد الدفع نقداً بدلاً من التطبيق',
      'icon': '💵',
    },
    {
      'id': 'wrong_driver',
      'title': 'السائق غير مناسب',
      'description': 'السائق لا يبدو مناسباً للرحلة',
      'icon': '👤',
    },
    {
      'id': 'vehicle_issue',
      'title': 'مشكلة في السيارة',
      'description': 'السيارة في حالة غير جيدة',
      'icon': '🚗',
    },
    {
      'id': 'safety_concern',
      'title': 'مخاوف أمنية',
      'description': 'لا أشعر بالأمان مع هذا السائق',
      'icon': '🛡️',
    },
    {
      'id': 'price_dispute',
      'title': 'خلاف على السعر',
      'description': 'السائق يطلب سعر مختلف عن المتفق عليه',
      'icon': '💰',
    },
    {
      'id': 'other',
      'title': 'سبب آخر',
      'description': 'سبب مختلف لم يذكر في القائمة',
      'icon': '📝',
    },
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.palette.background,
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.orange[700],
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(30),
                bottomRight: Radius.circular(30),
              ),
            ),
            child: const Column(
              children: [
                SizedBox(
                  height: 20,
                ),
                Icon(
                  Icons.cancel_outlined,
                  size: 60,
                  color: Colors.white,
                ),
                SizedBox(height: 16),
                Text(
                  'لماذا تريد إلغاء الرحلة؟',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: 8),
                Text(
                  'اختر السبب الذي يوضح لماذا تريد إلغاء هذه الرحلة',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.white70,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: cancellationReasons.length,
              itemBuilder: (context, index) {
                final reason = cancellationReasons[index];
                final isSelected = selectedReason == reason['id'];

                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          selectedReason = reason['id'];
                        });
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: isSelected ? context.tintOf(Colors.red) : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color:
                                isSelected ? Colors.red : context.palette.border,
                            width: isSelected ? 2 : 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.05),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 50,
                              height: 50,
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? Colors.red.shade100
                                    : context.palette.surfaceVariant,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Center(
                                child: Text(
                                  reason['icon']!,
                                  style: const TextStyle(fontSize: 24),
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    reason['title']!,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: isSelected
                                          ? Colors.red.shade700
                                          : context.palette.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    reason['description']!,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: isSelected
                                          ? Colors.red.shade600
                                          : context.palette.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isSelected)
                              Container(
                                width: 24,
                                height: 24,
                                decoration: const BoxDecoration(
                                  color: Colors.red,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.check,
                                  color: Colors.white,
                                  size: 16,
                                ),
                              )
                            else
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: context.palette.border,
                                  shape: BoxShape.circle,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(
                20, 20, 20, 20 + MediaQuery.viewPaddingOf(context).bottom),
            decoration: BoxDecoration(
              color: context.palette.surface,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.1),
                  blurRadius: 10,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Column(
              children: [
                if (selectedReason != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    child: ElevatedButton(
                      onPressed: isCancelling
                          ? null
                          : () => _cancelTrip(selectedReason!),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      child: isCancelling
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            )
                          : const Text(
                              'إلغاء الرحلة',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                    ),
                  ),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Get.back(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.palette.textSecondary,
                      side: BorderSide(color: context.palette.border),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'إلغاء',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _cancelTrip(dynamic reasonText) async {
    if (selectedReason == null) return;

    setState(() {
      isCancelling = true;
    });

    try {

      await tripController.cancelTrip(
          tripId: tripController.activeTrip.value!.id, reason: reasonText);

      await Future.delayed(const Duration(milliseconds: 800));

      if (mounted) {
        Get.until((route) => route.settings.name == AppRoutes.RIDER_HOME);
      }
    } catch (e) {
      logger.e('خطأ في إلغاء الرحلة: $e');
      if (mounted) {
        Get.snackbar(
          'خطأ',
          'تعذر إلغاء الرحلة، يرجى المحاولة مرة أخرى',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.red,
          colorText: Colors.white,
          duration: const Duration(seconds: 3),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          isCancelling = false;
        });
      }
    }
  }
}
