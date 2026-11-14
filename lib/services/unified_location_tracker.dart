import 'dart:async';
import 'package:basra_taksi/models/user_model.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:basra_taksi/services/location_service.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/main.dart';

class UnifiedLocationTracker extends GetxService {
  static UnifiedLocationTracker get to => Get.find<UnifiedLocationTracker>();

  final _location = LocationService.to;
  final _backend = BackendService();
  final _auth = Get.find<AuthController>();
  final _api = UnifiedApiService.to;

  Timer? _heartbeatTimer;

  final currentLocation = Rx<LatLng?>(null);
  final isTracking = false.obs;

  Timer? _updateTimer;
  LatLng? _lastSentLocation;
  DateTime? _lastUpdateTime;

  static const int _minUpdateIntervalSeconds = 3;
  static const double _minDistanceMeters = 5.0;

  @override
  void onInit() {
    super.onInit();
    _initLocationListener();
  }

  void _initLocationListener() {
    ever(_location.currentLocation, (location) {
      if (location != null) {
        currentLocation.value = location;
        _handleLocationUpdate(location);
      }
    });
  }

  void startTracking({
    int intervalSeconds = 3,
    double minDistance = 5.0,
  }) {
    if (isTracking.value) return;

    isTracking.value = true;
    logger.w('📍 [TRACKER] Started tracking');

    _location.startLocationTracking(
      intervalSeconds: intervalSeconds,
      distanceMeters: minDistance,
      onLocationUpdate: (loc) {
        currentLocation.value = loc;
      },
    );

    _startPeriodicUpdates(intervalSeconds);

    if (_auth.currentUser.value?.userType == UserType.driver) {
      _startHeartbeat();
    }
  }

  void _startPeriodicUpdates(int intervalSeconds) {
    _updateTimer?.cancel();
    _updateTimer = Timer.periodic(
      Duration(seconds: intervalSeconds),
      (_) => _sendLocationToBackend(),
    );
  }

  Future<void> _sendLocationToBackend() async {
    final loc = currentLocation.value;
    final userId = _auth.currentUser.value?.id;

    if (loc == null || userId == null || !isTracking.value) return;

    if (_lastSentLocation?.latitude == loc.latitude &&
        _lastSentLocation?.longitude == loc.longitude) {
      return;
    }

    try {
      final success = await _backend.updateUserLocation(
        userId,
        loc.latitude,
        loc.longitude,
      );

      if (success) {
        _lastSentLocation = loc;
        _lastUpdateTime = DateTime.now();
        logger.w('📍 [TRACKER] Location Synced');
      }
    } catch (e) {
      logger.w('❌ [TRACKER] Sync Failed: $e');
    }
  }

  void _handleLocationUpdate(LatLng location) {
    if (!isTracking.value) return;

    final now = DateTime.now();
    final timeSinceLastUpdate = _lastUpdateTime != null
        ? now.difference(_lastUpdateTime!).inSeconds
        : _minUpdateIntervalSeconds + 1;

    final distance = _lastSentLocation != null
        ? _calculateDistance(_lastSentLocation!, location)
        : _minDistanceMeters + 1;

    if (timeSinceLastUpdate >= _minUpdateIntervalSeconds &&
        distance >= _minDistanceMeters) {
      _sendLocationToBackend();
    }
  }

  void stopTracking() {
    isTracking.value = false;
    _updateTimer?.cancel();
    _updateTimer = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    logger.w('📍 [TRACKER] Stopped tracking');
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      final userId = _auth.currentUser.value?.id;
      final userType = _auth.currentUser.value?.userType;
      final loc = currentLocation.value;

      if (userId != null && userType == UserType.driver && loc != null) {
        try {
          await _api.sendDriverHeartbeat(
            driverId: userId,
            lat: loc.latitude,
            lng: loc.longitude,
          );
          logger.d('💓 Heartbeat sent: $userId');
        } catch (e) {
          logger.w('⚠️ Heartbeat failed: $e');
        }
      }
    });
  }

  double _calculateDistance(LatLng from, LatLng to) {
    const Distance distance = Distance();
    return distance(from, to);
  }

  Timer? _simTimer;
  int _simIndex = 0;
  final isSimulating = false.obs;

  void startSimulation({
    LatLng? origin,
    double speedKmh = 40,
    int steps = 20,
  }) {
    if (!kDebugMode) return;
    stopSimulation();

    final start =
        origin ?? currentLocation.value ?? const LatLng(30.5085, 47.7804);
    final route = _generateSimRoute(start, steps);

    _simIndex = 0;
    isSimulating.value = true;

    final intervalMs = ((3.6 / speedKmh) * 40 * 1000).toInt().clamp(800, 3000);

    logger.w(
        '🧪 [SIM] Started: ${route.length} points, interval: ${intervalMs}ms');

    _simTimer = Timer.periodic(Duration(milliseconds: intervalMs), (t) {
      if (_simIndex >= route.length) {
        _simIndex = 0;
        return;
      }
      final loc = route[_simIndex++];
      currentLocation.value = loc;
      _handleLocationUpdate(loc);
      logger.w(
          '🧪 [SIM] Point $_simIndex: ${loc.latitude.toStringAsFixed(5)}, ${loc.longitude.toStringAsFixed(5)}');
    });
  }

  void stopSimulation() {
    _simTimer?.cancel();
    _simTimer = null;
    isSimulating.value = false;
    _simIndex = 0;
    logger.w('🧪 [SIM] Stopped');
  }

  List<LatLng> _generateSimRoute(LatLng start, int steps) {
    final points = <LatLng>[];
    double lat = start.latitude;
    double lng = start.longitude;

    const step = 0.0003;

    for (int i = 0; i < steps ~/ 2; i++) {
      lat += step;
      points.add(LatLng(lat, lng));
    }

    for (int i = 0; i < steps ~/ 2; i++) {
      lng += step;
      points.add(LatLng(lat, lng));
    }
    return points;
  }

  @override
  void onClose() {
    stopTracking();
    stopSimulation();
    _heartbeatTimer?.cancel();
    super.onClose();
  }
}
