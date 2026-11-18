import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/services/app_settings_service.dart';

class TripClassSection extends StatelessWidget {
  final RxBool isPlusTrip;
  final VoidCallback onCalculateFare;

  const TripClassSection({
    super.key,
    required this.isPlusTrip,
    required this.onCalculateFare,
  });

  @override
  Widget build(BuildContext context) {
    final AppSettingsService settingsService = Get.find<AppSettingsService>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('فئة الرحلة',
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: context.palette.textPrimary)),
        const SizedBox(height: 6),
        Obx(() {
          final double plusFee =
              settingsService.currentSettings.value?.plusTripSurcharge ?? 0.0;

          return Row(
            children: [
              Expanded(
                child: _ClassCard(
                  selected: !isPlusTrip.value,
                  icon: Icons.local_taxi,
                  label: 'عادي',
                  onTap: () {
                    isPlusTrip.value = false;
                    onCalculateFare();
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ClassCard(
                  selected: isPlusTrip.value,
                  icon: Icons.star_rounded,
                  label: 'بلس',
                  sublabel: '${plusFee.toStringAsFixed(0)} د.ع',
                  onTap: () {
                    isPlusTrip.value = true;
                    onCalculateFare();
                  },
                ),
              ),
            ],
          );
        })
      ],
    );
  }
}

class _ClassCard extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String label;
  final String? sublabel;
  final VoidCallback onTap;

  const _ClassCard({
    required this.selected,
    required this.icon,
    required this.label,
    required this.onTap,
    this.sublabel,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final fg = selected ? AppColors.brandDark : palette.textSecondary;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.brand.withValues(alpha: 0.14)
              : palette.surfaceVariant,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.brand : palette.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: fg, size: 18),
            const SizedBox(width: 4),
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: selected ? palette.textPrimary : fg,
                      fontWeight: FontWeight.w700)),
            ),
            if (sublabel != null) ...[
              const SizedBox(width: 4),
              Flexible(
                child: Text(sublabel!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: fg, fontSize: 10)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}