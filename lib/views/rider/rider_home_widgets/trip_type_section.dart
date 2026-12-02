import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class TripTypeSection extends StatelessWidget {
  final RxBool isRoundTrip;
  final VoidCallback onCalculateFare;

  const TripTypeSection({
    super.key,
    required this.isRoundTrip,
    required this.onCalculateFare,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'نوع الرحلة',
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
                        isRoundTrip.value = false;
                        onCalculateFare();
                        
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: !isRoundTrip.value
                              ? Colors.orange.shade400
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.arrow_forward,
                              size: 16,
                              color: !isRoundTrip.value
                                  ? Colors.white
                                  : context.palette.textSecondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'ذهاب فقط',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: !isRoundTrip.value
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
                        isRoundTrip.value = true;
                        onCalculateFare();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: isRoundTrip.value
                              ? Colors.orange.shade400
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.swap_horiz,
                              size: 16,
                              color: isRoundTrip.value
                                  ? Colors.white
                                  : context.palette.textSecondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'ذهاب وعودة',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: isRoundTrip.value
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