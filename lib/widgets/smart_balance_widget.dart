import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/services/app_settings_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../utils/ui/iraqi_currency_helper.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class SmartBalanceWidget extends StatelessWidget {
  final double balance;
  final bool isDriver;
  final VoidCallback? onTap;

  const SmartBalanceWidget({
    super.key,
    required this.balance,
    this.isDriver = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final AuthController authController = AuthController.to;
      
      // لتجنب التداخل (Shadowing)، نستخدم القيمة التفاعلية من المتحكم بشكل صريح
      final currentReactiveBalance = authController.currentBalance.value;
      final roundedBalance = IraqiCurrencyHelper.roundDownTo250(currentReactiveBalance);

      if (!isDriver) return _buildSimpleBadge(roundedBalance);

      // الحالة أ: الرصيد صفر أو موجب (أكبر من أو يساوي 0) -> صندوق رصيد نظيف تماماً بدون أي شريط أو مؤشرات دين
      if (roundedBalance >= 0) {
        return _buildPositiveBalanceBox(context, roundedBalance);
      }

      // الحالة ب: الرصيد تحت الصفر -> شريط مؤشر الدين ومقدار الالتزام المالي
      final debtLimit = Get.isRegistered<AppSettingsService>() &&
              AppSettingsService.to.isSettingsLoaded.value
          ? AppSettingsService.to.driverDebtLimitIqD.toDouble()
          : 15000.0;

      final debt = roundedBalance.abs();
      final progress = debtLimit > 0 ? (debt / debtLimit).clamp(0.0, 1.0) : 0.0;

      Color gaugeColor() {
        if (progress < 0.5) return Colors.blue.shade500;
        if (progress < 0.8) return Colors.orange.shade600;
        return Colors.red.shade700;
      }

      final mainColor = gaugeColor();
      final amountText = '${debt.toInt()} د.ع';

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 168,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: mainColor.withValues(alpha: 0.25), width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(Icons.speed_rounded, color: mainColor, size: 15),
                      const SizedBox(width: 4),
                      Text(
                        'دين',
                        style: TextStyle(
                          color: mainColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  Flexible(
                    child: Text(
                      amountText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: mainColor,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Stack(
                  children: [
                    Container(
                      height: 7,
                      width: double.infinity,
                      color: context.palette.border,
                    ),
                    AnimatedFractionallySizedBox(
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOut,
                      widthFactor: progress,
                      child: Container(
                        height: 7,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.blue.shade400,
                              Colors.orange.shade500,
                              Colors.red.shade700,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'الحد الأقصى: ${debtLimit.toInt()} د.ع',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: context.palette.textDisabled,
                  fontSize: 9,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildPositiveBalanceBox(BuildContext context, double roundedBalance) {
    final isZero = roundedBalance == 0;
    final color = isZero ? context.palette.textSecondary : Colors.green.shade600;
    final label = isZero ? 'رصيدك' : 'رصيدك الحالي';
    final amountText = isZero ? '0 د.ع' : '+${roundedBalance.toInt()} د.ع';

    return _minTapTarget(
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: context.palette.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.25), width: 1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.account_balance_wallet, color: color, size: 14),
            ),
            const SizedBox(width: 6),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    color: context.palette.textDisabled,
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  amountText,
                  maxLines: 1,
                  style: TextStyle(
                    color: color,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Keeps the visual size but guarantees a >= 48dp tap area.
  Widget _minTapTarget(Widget child) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          child: Align(widthFactor: 1, heightFactor: 1, child: child),
        ),
      );

  Widget _buildSimpleBadge(double roundedBalance) {
    final isNegative = roundedBalance < 0;
    final color = isNegative ? Colors.orange.shade600 : Colors.green.shade600;
    return _minTapTarget(
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [color.withValues(alpha: 0.9), color],
            begin: AlignmentDirectional.topEnd,
            end: AlignmentDirectional.bottomStart,
          ),
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.3),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isNegative ? Icons.trending_down : Icons.account_balance_wallet,
              color: Colors.white,
              size: 14,
            ),
            const SizedBox(width: 6),
            Text(
              '${roundedBalance.abs().toInt()} د.ع',
              maxLines: 1,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

