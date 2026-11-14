import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/utils/ui/iraqi_currency_helper.dart';
import 'package:basra_taksi/views/shared/widgets/trip_detail_row.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Fare row that switches to the rush style as soon as the live trip changes
/// (socket, FCM or HTTP response) — no parent rebuild or app restart needed.
class RushFareIndicator extends StatelessWidget {
  final TripModel trip;
  final bool isDriver;

  const RushFareIndicator({
    super.key,
    required this.trip,
    required this.isDriver,
  });

  Rx<TripModel?>? _liveTrip() {
    if (isDriver) {
      return Get.isRegistered<DriverController>()
          ? Get.find<DriverController>().currentTrip
          : null;
    }
    return Get.isRegistered<TripController>()
        ? Get.find<TripController>().currentTrip
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final live = _liveTrip();
    if (live == null) return _buildRow(trip);

    return Obx(() {
      final current = live.value;
      return _buildRow(current != null && current.id == trip.id ? current : trip);
    });
  }

  Widget _buildRow(TripModel source) {
    final rush = source.isRush;
    final fare = IraqiCurrencyHelper.roundUpTo250(source.newFare ?? source.fare);

    return TripDetailRow(
      icon: rush ? Icons.flash_on : Icons.attach_money,
      label: rush ? 'تكلفة مستعجلة' : 'التكلفة',
      value: '$fare د.ع',
      color: rush ? Colors.red : Colors.green,
    );
  }
}
