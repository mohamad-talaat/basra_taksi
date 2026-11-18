import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

/// Yellow-accented confirmation shown before Rush Mode raises the fare.
/// Resolves to `true` only when the rider taps "موافق"; closing the sheet any other way is a cancel.
Future<bool> showRushConfirmSheet({
  required BuildContext context,
  required double currentFare,
  required double newFare,
}) async {
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 300),
      reverseDuration: Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    ),
    builder: (_) => _RushConfirmSheet(currentFare: currentFare, newFare: newFare),
  );
  return confirmed ?? false;
}

const Color _kRushYellow = Color(0xFFFFC107);
const Color _kRushYellowSoft = Color(0xFFFFF8E1);

class _RushConfirmSheet extends StatelessWidget {
  const _RushConfirmSheet({required this.currentFare, required this.newFare});

  final double currentFare;
  final double newFare;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(24, 12, 24, 16),
          child: SingleChildScrollView(
            child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.palette.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              const CircleAvatar(
                radius: 28,
                backgroundColor: _kRushYellow,
                child: Icon(Icons.bolt, size: 32, color: AppColors.inkOnAccent),
              ),
              const SizedBox(height: 12),
              Text(
                'أنا مستعجل'.tr,
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: context.palette.textPrimary),
              ),
              const SizedBox(height: 8),
              Text(
                'سيتم رفع الأجرة وإبلاغ السائقين القريبين ليقبلوا طلبك بشكل أسرع'.tr,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: context.palette.textSecondary, height: 1.4),
              ),
              const SizedBox(height: 16),
              _FareComparison(currentFare: currentFare, newFare: newFare),
              const SizedBox(height: 20),
              _Actions(onConfirm: () {
                HapticFeedback.mediumImpact();
                Navigator.pop(context, true);
              }),
            ],
          ),
          ),
        ),
      ),
    );
  }
}

class _FareComparison extends StatelessWidget {
  const _FareComparison({required this.currentFare, required this.newFare});

  final double currentFare;
  final double newFare;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: _kRushYellowSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kRushYellow),
      ),
      child: Column(
        children: [
          Text(
            'الأجرة الجديدة'.tr,
            style: const TextStyle(color: AppColors.inkOnAccent, fontSize: 14),
          ),
          const SizedBox(height: 4),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: currentFare, end: newFare),
            duration: MediaQuery.of(context).disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => Text(
              '${value.toInt()} ${'د.ع'.tr}',
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.bold,
                color: AppColors.inkOnAccent,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${currentFare.toInt()} ${'د.ع'.tr}',
            style: TextStyle(
              color: AppColors.inkOnAccent.withValues(alpha: 0.7),
              decoration: TextDecoration.lineThrough,
              decorationColor: AppColors.inkOnAccent,
            ),
          ),
        ],
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({required this.onConfirm});

  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: context.palette.textSecondary,
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.pop(context, false);
            },
            child: Text('إلغاء'.tr),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _kRushYellow,
              foregroundColor: AppColors.inkOnAccent,
              elevation: 0,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: onConfirm,
            child: Text(
              'موافق'.tr,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
        ),
      ],
    );
  }
}
