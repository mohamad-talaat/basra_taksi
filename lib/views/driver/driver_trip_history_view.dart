import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:basra_taksi/views/common/trip_history_widgets.dart';
import 'package:basra_taksi/widgets/state_views.dart';

class DriverTripHistoryView extends StatefulWidget {
  const DriverTripHistoryView({super.key});

  @override
  State<DriverTripHistoryView> createState() => _DriverTripHistoryViewState();
}

class _DriverTripHistoryViewState extends State<DriverTripHistoryView> {
  final DriverController driverController = Get.find<DriverController>();
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted && _hasError) setState(() => _hasError = false);
    try {
      await driverController.loadTripHistory();
    } catch (e) {
      logSwallowed('DriverTripHistory.load', e);
      if (mounted) setState(() => _hasError = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.palette.background,
      appBar: AppBar(
        title: const Text('تاريخ رحلات السائق'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Obx(() {
          if (driverController.isLoadingHistory.value) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [SkeletonList(itemCount: 5)],
            );
          }
          if (_hasError && driverController.tripHistory.isEmpty) {
            return AppErrorState(onRetry: _load);
          }
          return TripHistoryList(
            trips: driverController.tripHistory.toList(),
            role: 'driver',
          );
        }),
      ),
    );
  }
}
