import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:basra_taksi/views/common/trip_history_widgets.dart';
import 'package:basra_taksi/widgets/state_views.dart';

class RiderTripHistoryView extends StatefulWidget {
  const RiderTripHistoryView({super.key});

  @override
  State<RiderTripHistoryView> createState() => _RiderTripHistoryViewState();
}

class _RiderTripHistoryViewState extends State<RiderTripHistoryView> {
  final TripController tripController = Get.find<TripController>();
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted && _hasError) setState(() => _hasError = false);
    try {
      await tripController.loadTripHistory();
    } catch (e) {
      logSwallowed('RiderTripHistory.load', e);
      if (mounted) setState(() => _hasError = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.palette.background,
      appBar: AppBar(
        title: const Text('تاريخ الرحلات'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: Obx(() {
          if (tripController.isLoadingHistory.value) {
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [SkeletonList(itemCount: 5)],
            );
          }
          if (_hasError && tripController.tripHistory.isEmpty) {
            return AppErrorState(onRetry: _load);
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
