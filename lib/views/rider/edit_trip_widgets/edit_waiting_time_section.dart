import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class EditWaitingTimeSection extends StatelessWidget {
  final RxInt tripWaitingTime;

  const EditWaitingTimeSection({
    super.key,
    required this.tripWaitingTime,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() => Row(
          children: [
            Expanded(child: _buildTimeOption(context, 0, 'بدون', Icons.flash_on)),
            const SizedBox(width: 6),
            Expanded(child: _buildTimeOption(context, 5, '5 د', Icons.schedule)),
            const SizedBox(width: 6),
            Expanded(child: _buildTimeOption(context, 10, '10 د', Icons.access_time)),
            const SizedBox(width: 6),
            Expanded(child: _buildTimeOption(context, 15, '15 د', Icons.timer)),
          ],
        ));
  }

  Widget _buildTimeOption(BuildContext context, int minutes, String label, IconData icon) {
    final isSelected = tripWaitingTime.value == minutes;
    return GestureDetector(
      onTap: () => tripWaitingTime.value = minutes,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF2E7D32) : context.palette.surfaceVariant,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? const Color(0xFF2E7D32) : context.palette.border,
            width: 1.5,
          ),
        ),
        child: Column(
          children: [
            Icon(icon,
                size: 16,
                color: isSelected ? Colors.white : context.palette.textSecondary),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : context.palette.textSecondary,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
