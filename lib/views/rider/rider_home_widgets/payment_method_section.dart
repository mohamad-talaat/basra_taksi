import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class PaymentMethodSection extends StatelessWidget {
  final RxString paymentMethod;
  final VoidCallback onCalculateFare;

  const PaymentMethodSection({
    super.key,
    required this.paymentMethod,
    required this.onCalculateFare,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'طريقة الدفع',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: context.palette.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Container(
          decoration: BoxDecoration(
            color: context.palette.surfaceVariant,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: context.palette.border),
          ),
          child: Obx(() => Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        paymentMethod.value = 'cash';
                        onCalculateFare();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: paymentMethod.value == 'cash'
                              ? Colors.orange.shade400
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.payments,
                              size: 16,
                              color: paymentMethod.value == 'cash'
                                  ? Colors.white
                                  : context.palette.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'نقدي',
                              style: TextStyle(
                                color: paymentMethod.value == 'cash'
                                    ? Colors.white
                                    : context.palette.textSecondary,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        paymentMethod.value = 'app';
                        onCalculateFare();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: paymentMethod.value == 'app'
                              ? Colors.orange.shade400
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.account_balance_wallet,
                              size: 16,
                              color: paymentMethod.value == 'app'
                                  ? Colors.white
                                  : context.palette.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'التطبيق',
                              style: TextStyle(
                                color: paymentMethod.value == 'app'
                                    ? Colors.white
                                    : context.palette.textSecondary,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              )),
        ),
      ],
    );
  }
}
