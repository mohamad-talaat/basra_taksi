import 'dart:async';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import '../../services/data_service.dart';
import '../../services/location_service.dart';
import '../../services/socket_location_service.dart';

class LocationTracker extends GetxService {
  static LocationTracker get to => Get.find();

  final _location = LocationService.to;
  final _db = DataService();

  BackendService get _backend => BackendService();
  SocketLocationService? get _socket =>
      Get.isRegistered<SocketLocationService>() ? Get.find() : null;

  final Rx<LatLng?> currentLocation = Rx<LatLng?>(null);
  String? _driverId;
  String? _tripId;
  TrackingMode _mode = TrackingMode.idle;

  Timer? _uiTimer;
  Timer? _networkTimer;

  LatLng? _lastSent;
  final List<_Update> _batch = [];

  static const _uiInterval = Duration(seconds: 1);
  static const _networkInterval = Duration(seconds: 30);
  static const _idleInterval = Duration(minutes: 1);
  static const _minDistance = 10.0;

  void startIdle(String driverId) {
    _cleanup();
    _driverId = driverId;
    _mode = TrackingMode.idle;

    _networkTimer = Timer.periodic(_idleInterval, (_) => _sendIdleUpdate());
  }

  void startActive(String driverId, String tripId) {
    _cleanup();
    _driverId = driverId;
    _tripId = tripId;
    _mode = TrackingMode.active;

    _socket?.joinTrip(tripId: tripId, userId: driverId, userType: 'driver');

    _uiTimer = Timer.periodic(_uiInterval, (_) => _collectUpdate());

    _networkTimer = Timer.periodic(_networkInterval, (_) => _flushBatch());
  }

  Future<void> _collectUpdate() async {
    final loc = await _location.getCurrentLocation();
    if (loc == null) return;

    if (_lastSent != null &&
        _location.calculateDistance(_lastSent!, loc) < _minDistance) {
      return;
    }

    currentLocation.value = loc;
    _batch.add(_Update(loc, DateTime.now()));

    if (_mode == TrackingMode.active && _socket?.isConnected.value == true) {
      _socket!.updateLocation(
        tripId: _tripId!,
        lat: loc.latitude,
        lng: loc.longitude,
      );
    }
  }

  Future<void> _flushBatch() async {
    if (_batch.isEmpty || _driverId == null) return;

    final avg = _average(_batch.map((u) => u.location).toList());
    _batch.clear();
    _lastSent = avg;

    final data = {
      'lat': avg.latitude,
      'lng': avg.longitude,
      'timestamp': DateTime.now().toIso8601String(),
    };

    try {
      if (_tripId != null) {
        if (Get.isRegistered<UnifiedApiService>()) {
          await UnifiedApiService.to.updateTrip(_tripId!, {
            'driverLocation': data,
            'lastLocationUpdate': data['timestamp'],
          });
        }
        await _db.collection('trips').doc(_tripId.toString()).update({
          'driverLocation': data,
          'lastLocationUpdate': data['timestamp'],
        });
      } else {
        await _db.collection('users').doc(_driverId.toString()).update({
          'additionalData.currentLat': data['lat'],
          'additionalData.currentLng': data['lng'],
          'additionalData.lastLocationUpdate': data['timestamp'],
        });
      }
    } catch (e) {
      logger.w('⚠️ Flush error: $e');
    }
  }

  Future<void> _sendIdleUpdate() async {
    final loc = await _location.getCurrentLocation();
    if (loc == null || _driverId == null) return;

    await _db.collection('users').doc(_driverId.toString()).update({
      'additionalData.currentLat': loc.latitude,
      'additionalData.currentLng': loc.longitude,
      'additionalData.lastLocationUpdate': DateTime.now().toIso8601String(),
      'lastSeen': DateTime.now().toIso8601String(),
    });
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
  }

  void _cleanup() {
    _uiTimer?.cancel();
    _networkTimer?.cancel();
    _uiTimer = null;
    _networkTimer = null;
    _batch.clear();
    _driverId = null;
    _tripId = null;
    _lastSent = null;
    _mode = TrackingMode.idle;
  }

  @override
  void onClose() {
    stop();
    super.onClose();
  }
}

class _Update {
  final LatLng location;
  final DateTime timestamp;
  _Update(this.location, this.timestamp);
}

enum TrackingMode { idle, active }
