import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/views/common/trip_history_widgets.dart';

class RiderTripHistoryView extends StatefulWidget {
  const RiderTripHistoryView({super.key});

  @override
  State<RiderTripHistoryView> createState() => _RiderTripHistoryViewState();
}

class _RiderTripHistoryViewState extends State<RiderTripHistoryView> {
  final TripController tripController = Get.find<TripController>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await tripController.loadTripHistory();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FA),
      appBar: AppBar(
        title: const Text('تاريخ الرحلات'),
        centerTitle: true,
        backgroundColor: const Color(0xFF1E3A8A),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Obx(() {
          if (tripController.isLoadingHistory.value) {
            return const Center(child: CircularProgressIndicator());
          }
          return TripHistoryList(
            trips: tripController.tripHistory.toList(),
            role: 'rider',
          );
        }),
      ),
    );
  }
}
