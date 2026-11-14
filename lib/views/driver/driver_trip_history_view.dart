import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/views/common/trip_history_widgets.dart';

class DriverTripHistoryView extends StatefulWidget {
  const DriverTripHistoryView({super.key});

  @override
  State<DriverTripHistoryView> createState() => _DriverTripHistoryViewState();
}

class _DriverTripHistoryViewState extends State<DriverTripHistoryView> {
  final DriverController driverController = Get.find<DriverController>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await driverController.loadTripHistory();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FA),
      appBar: AppBar(
        title: const Text('تاريخ رحلات السائق'),
        centerTitle: true,
        backgroundColor: const Color(0xFF1E3A8A),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Obx(() {
          if (driverController.isLoadingHistory.value) {
            return const Center(child: CircularProgressIndicator());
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
