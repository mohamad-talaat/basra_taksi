import 'package:flutter/material.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class LocationInputField extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final bool isSet;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  const LocationInputField({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.isSet,
    required this.onTap,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: iconColor.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: iconColor, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      color: context.palette.textSecondary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.2,
                      fontWeight: isSet ? FontWeight.w500 : FontWeight.w400,
                      color: isSet ? context.palette.textPrimary : context.palette.textSecondary,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (onRemove != null) ...[
              const SizedBox(width: 8),
              GestureDetector(
                onTap: onRemove,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: context.tintOf(Colors.red),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.location_on_outlined,
                    size: 16,
                    color: Colors.red.shade400,
                  ),
                ),
              ),
            ] else if (isSet) ...[
              const SizedBox(width: 8),
              Icon(
                Icons.check_circle,
                color: iconColor,
                size: 20,
              ),
            ] else ...[
              const SizedBox(width: 8),
              Icon(
                Icons.edit_location_alt,
                color: context.palette.textDisabled,
                size: 20,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
