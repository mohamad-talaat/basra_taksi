import 'dart:async';
import 'package:basra_taksi/main.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import '../../services/location_service.dart';
import '../../services/socket_location_service.dart';
import '../../services/unified_api_service.dart';

class UnifiedLocationService extends GetxService {
  static UnifiedLocationService get to => Get.find();

  final _location = LocationService.to;
  final _api = UnifiedApiService.to;

  SocketLocationService? get _socket =>
      Get.isRegistered<SocketLocationService>()
          ? SocketLocationService.to
          : null;

  final currentLocation = Rx<LatLng?>(null);
  final lastUpdateTime = Rx<DateTime?>(null);
  String? _userId;
  String? _tripId;
  TrackingMode _mode = TrackingMode.idle;

  Timer? _uiTimer;
  Timer? _syncTimer;

  LatLng? _lastSent;
  final List<LocationUpdate> _batch = [];

  final socketHealth = RxBool(false);
  Timer? _healthCheck;

  static const _uiInterval = Duration(seconds: 1);
  static const _syncInterval = Duration(seconds: 30);
  static const _idleInterval = Duration(minutes: 1);
  static const _minDistance = 10.0;

  @override
  void onInit() {
    super.onInit();
    _startHealthMonitoring();
  }

  void _startHealthMonitoring() {
    _healthCheck = Timer.periodic(const Duration(seconds: 30), (_) async {
      socketHealth.value = _socket?.isConnected.value ?? false;
    });
  }

  void startIdle(String userId) {
    _cleanup();
    _userId = userId;
    _mode = TrackingMode.idle;

    _syncTimer = Timer.periodic(_idleInterval, (_) => _sendIdleUpdate());
    logger.w('🐌 Idle tracking بدأ: $userId');
  }

  void startActive(String userId, String tripId) {
    _cleanup();
    _userId = userId;
    _tripId = tripId;
    _mode = TrackingMode.active;

    if (socketHealth.value && _socket != null) {
      _socket!.joinTrip(
        tripId: tripId,
        userId: userId,
        userType: 'driver',
      );
      logger.w('⚡ Socket tracking بدأ');
    }

    _uiTimer = Timer.periodic(_uiInterval, (_) => _collectUpdate());

    _syncTimer = Timer.periodic(_syncInterval, (_) => _flushBatch());

    logger.w('🔥 Active tracking بدأ: $tripId');
  }

  Future<void> _collectUpdate() async {
    final loc = await _location.getCurrentLocation();
    if (loc == null) return;

    if (_lastSent != null &&
        _location.calculateDistance(_lastSent!, loc) < _minDistance) {
      return;
    }

    currentLocation.value = loc;
    lastUpdateTime.value = DateTime.now();
    _batch.add(LocationUpdate(loc, DateTime.now()));

    if (_mode == TrackingMode.active && socketHealth.value && _socket != null) {
      _socket!.updateLocation(
        tripId: _tripId!,
        lat: loc.latitude,
        lng: loc.longitude,
      );
    }
  }

  Future<void> _flushBatch() async {
    if (_batch.isEmpty || _userId == null) return;

    final avg = _average(_batch.map((u) => u.location).toList());
    _batch.clear();
    _lastSent = avg;

    if (_tripId != null) {
      await _api.updateTrip(_tripId!, {
        'driverLocation': {
          'lat': avg.latitude,
          'lng': avg.longitude,
        },
        'lastLocationUpdate': DateTime.now().toIso8601String(),
      });
    } else {
      await _api.updateDriverLocation(_userId!, avg.latitude, avg.longitude);
    }

    logger.w('✅ Location synced');
  }

  Future<void> _sendIdleUpdate() async {
    final loc = await _location.getCurrentLocation();
    if (loc == null || _userId == null) return;

    await _api.updateDriverLocation(_userId!, loc.latitude, loc.longitude);
  }

  LatLng _average(List<LatLng> locations) {
    if (locations.length == 1) return locations.first;

    final last5 = locations.length > 5
        ? locations.sublist(locations.length - 5)
        : locations;

    return LatLng(
      last5.map((l) => l.latitude).reduce((a, b) => a + b) / last5.length,
      last5.map((l) => l.longitude).reduce((a, b) => a + b) / last5.length,
    );
  }

  void stop() {
    if (_tripId != null && _socket != null) {
      _socket!.endTrip(_tripId!);
    }

    if (_batch.isNotEmpty) _flushBatch();
    _cleanup();
    logger.w('🛑 Tracking متوقف');
  }

  void _cleanup() {
    _uiTimer?.cancel();
    _syncTimer?.cancel();
    _uiTimer = null;
    _syncTimer = null;
    _batch.clear();
    _userId = null;
    _tripId = null;
    _lastSent = null;
    _mode = TrackingMode.idle;
  }

  @override
  void onClose() {
    stop();
    _healthCheck?.cancel();
    super.onClose();
  }
}

class LocationUpdate {
  final LatLng location;
  final DateTime timestamp;
  LocationUpdate(this.location, this.timestamp);
}

enum TrackingMode { idle, active }
