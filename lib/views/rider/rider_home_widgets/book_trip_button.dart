import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class BookTripButton extends StatelessWidget {
  final MyMapController mapController;
  final RxString paymentMethod;
  final RxDouble totalFare;
  final RxBool isCalculatingFare;
  final AuthController authController;
  final Function({bool isRush}) onRequestTrip;
  final Function(String message) onShowError;

  const BookTripButton({
    super.key,
    required this.mapController,
    required this.paymentMethod,
    required this.totalFare,
    required this.isCalculatingFare,
    required this.authController,
    required this.onRequestTrip,
    required this.onShowError,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final bool isFareInvalid = totalFare.value <= 0;
      final bool isCalculating = isCalculatingFare.value;
      final bool isDisabled = isCalculating || isFareInvalid;

      return SizedBox(
        width: double.infinity,
        height: 50,
        child: ElevatedButton(
          onPressed: isDisabled
              ? null
              : () async {
                  if (!mapController.isPickupConfirmed.value ||
                      !mapController.isDestinationConfirmed.value) {
                    onShowError('يرجى تحديد نقطة الانطلاق والوصول');
                    return;
                  }

                  // 🛡️ Guard against booking with a zero/stale fare even if
                  // the reactive check above is somehow bypassed (e.g. a race
                  // between fare recalculation and a tap that slipped through
                  // just before isCalculatingFare flipped true).
                  if (totalFare.value <= 0) {
                    onShowError(
                        'جاري حساب السعر، يرجى الانتظار قليلاً قبل طلب الرحلة');
                    return;
                  }

                  if (paymentMethod.value == 'app') {
                    final user = authController.currentUser.value;
                    if (user == null || (user.balance) < totalFare.value) {
                      onShowError('رصيدك غير كافٍ، سيتم تحويلك لشحن المحفظة');
                      Get.toNamed(AppRoutes.RIDER_WALLET);
                      return;
                    }
                  }

                  await onRequestTrip();
                },
          style: ElevatedButton.styleFrom(
            backgroundColor:
                isDisabled ? context.palette.textDisabled : Colors.orange.shade400,
            disabledBackgroundColor: context.palette.textDisabled,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            elevation: isDisabled ? 0 : 4,
            shadowColor: Colors.orange.withOpacity(0.4),
          ),
          child: isCalculating
              ? const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          valueColor:
                              AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      ),
                    ),
                    SizedBox(width: 12),
                    Text(
                      'جاري حساب السعر...',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      decoration: const BoxDecoration(
                        color: Colors.white24,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.local_taxi,
                          size: 14, color: Colors.white),
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      'طلب الرحلة',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
        ),
      );
    });
  }
}
