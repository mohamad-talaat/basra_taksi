import 'package:basra_taksi/utils/ui/iraqi_currency_helper.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/services/app_settings_service.dart';

class FareDisplaySection extends StatelessWidget {
  final RxDouble baseFare;
  final RxDouble totalFare;
  final MyMapController mapController;
  final RxInt waitingTime;
  final RxBool isRoundTrip;
  final RxBool isPlusTrip;
  final Animation<double> priceAnimation;

  const FareDisplaySection({
    super.key,
    required this.baseFare,
    required this.totalFare,
    required this.mapController,
    required this.waitingTime,
    required this.isRoundTrip,
    required this.isPlusTrip,
    required this.priceAnimation,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final settings = Get.find<AppSettingsService>().currentSettings.value;
      if (settings == null) {
        return const SizedBox.shrink();
      }

      final double finalDisplayFare = totalFare.value;

      final double plusTripFee = settings.plusTripSurcharge;
      final double additionalStopFee = settings.additionalStopCost;
      final double waitingMinuteFee = settings.waitingMinuteCost;
      final double roundTripMult = settings.roundTripPercentage;

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [Colors.green.shade500, Colors.green.shade700],
            begin: AlignmentDirectional.topEnd,
            end: AlignmentDirectional.bottomStart,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Flexible(
                  child: Text('التكلفة الإجمالية',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600)),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: AnimatedBuilder(
                    animation: priceAnimation,
                    builder: (context, child) {
                      return Transform.scale(
                        scale: priceAnimation.value,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerEnd,
                          child: Text(
                            '${finalDisplayFare.toStringAsFixed(0)} د.ع',
                            maxLines: 1,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 24,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: _buildFareBreakdown(
                baseFare: baseFare.value,
                plusTripFee: plusTripFee,
                additionalStopFee: additionalStopFee,
                waitingMinuteFee: waitingMinuteFee,
                roundTripMult: roundTripMult.toDouble(),
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildFareBreakdown({
    required double baseFare,
    required double plusTripFee,
    required double additionalStopFee,
    required double waitingMinuteFee,
    required double roundTripMult,
  }) {
    final hasExtras = mapController.additionalStops.isNotEmpty ||
        waitingTime.value > 0 ||
        isRoundTrip.value ||
        isPlusTrip.value;

    if (!hasExtras) return const SizedBox.shrink();

    final double routeFare = IraqiCurrencyHelper.roundUpTo250(
      baseFare + (mapController.additionalStops.length * additionalStopFee),
    );
    final double roundTripExtra =
        isRoundTrip.value ? routeFare * (roundTripMult / 100.0) : 0;

    return Column(
      children: [
        Container(
            height: 1,
            color: Colors.white24,
            margin: const EdgeInsets.only(top: 4)),
        _buildBreakdownRow('الأجرة الأساسية:',
            '${IraqiCurrencyHelper.roundUpTo250(baseFare)} د.ع'),
        if (mapController.additionalStops.isNotEmpty)
          _buildBreakdownRow(
            'وجهات إضافية (${mapController.additionalStops.length}):',
            '+${(mapController.additionalStops.length * additionalStopFee).toStringAsFixed(0)} د.ع',
          ),
        if (isRoundTrip.value)
          _buildBreakdownRow(
            'ذهاب وعودة (+${roundTripMult.toStringAsFixed(0)}% من المسار):',
            '+${IraqiCurrencyHelper.roundUpTo250(roundTripExtra)} د.ع',
          ),
        if (isPlusTrip.value)
          _buildBreakdownRow('بلس:', '+${plusTripFee.toStringAsFixed(0)} د.ع'),
        if (waitingTime.value > 0)
          _buildBreakdownRow(
            'وقت انتظار (${waitingTime.value} دقيقة):',
            '+${(waitingTime.value * waitingMinuteFee).toStringAsFixed(0)} د.ع',
          ),
      ],
    );
  }

  Widget _buildBreakdownRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 4.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ),
          const SizedBox(width: 8),
          Text(value,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}
