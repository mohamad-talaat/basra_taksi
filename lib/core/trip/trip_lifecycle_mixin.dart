import 'package:get/get.dart';
import '../../models/trip_model.dart';
import '../../services/trip_services/trip_stream_manager.dart';
import '../../services/unified_api_service.dart';
import 'dart:async';

mixin TripLifecycleMixin on GetxController {
  final _api = UnifiedApiService.to;

  TripStreamManager get streamManager;
  Rx<TripModel?> get currentTrip;

  Timer? _tripPollingTimer;

  void listenToTrip(String tripId) {
    _stopPolling();

    _fetchAndUpdateTrip(tripId);

    _tripPollingTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _fetchAndUpdateTrip(tripId);
    });
  }

  Future<void> _fetchAndUpdateTrip(String tripId) async {
    try {
      final trip = await _api.getTrip(tripId);

      if (trip == null) {
        currentTrip.value = null;
        onTripDeleted();
        _stopPolling();
        return;
      }

      final tripModel = TripModel.fromMap(trip);
      currentTrip.value = tripModel;
      onTripUpdated(tripModel);
    } catch (_) {}
  }

  void _stopPolling() {
    _tripPollingTimer?.cancel();
    _tripPollingTimer = null;
  }

  void onTripUpdated(TripModel trip);
  void onTripDeleted();

  void stopListeningToTrip() => _stopPolling();
}
