import 'dart:async';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/auth/socket_session_auth.dart';
import 'package:get/get.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/services/socket_resilience.dart';

class TripSocketService extends GetxService {
  static TripSocketService get to => Get.find();

  IO.Socket? _socket;
  SocketSessionAuth? _socketAuth;
  final isConnected = false.obs;

  String? _currentRiderId;
  String? _currentDriverId;

  final _tripRequestController = StreamController<TripModel>.broadcast();
  final _tripUpdateController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<TripModel> get tripRequestStream => _tripRequestController.stream;
  Stream<Map<String, dynamic>> get tripUpdateStream =>
      _tripUpdateController.stream;

  @override
  void onInit() {
    super.onInit();
    if (BackendConfig.isSocketEnabled) connect();
  }

  void connect() {
    if (_socket != null) return;

    try {
      _socket = IO.io(
        BackendConfig.socketUrl,
        IO.OptionBuilder()
            .setTransports(['websocket', 'polling'])
            .disableAutoConnect()
            .resilient()
            .build(),
      );

      _setupEventListeners();
      _socketAuth = SocketSessionAuth.attach(_socket!);
      logger.w('🔌 [TRIP_SOCKET] Connecting to ${BackendConfig.socketUrl}');
    } catch (e) {
      logger.w('❌ [TRIP_SOCKET] Connection error: $e');
    }
  }

  void _setupEventListeners() {
    _socket!.onConnect((_) {
      isConnected.value = true;
      logger.w('✅ [TRIP_SOCKET] Connected');
      _reRegisterUsers();
    });

    _socket!.onDisconnect((_) {
      isConnected.value = false;
      logger.w('⚠️ [TRIP_SOCKET] Disconnected');
    });

    _socket!.onReconnect((_) {
      isConnected.value = true;
      logger.w('🔄 [TRIP_SOCKET] Reconnected - Restoring listeners and rooms');
      _setupTripListeners();
      _reRegisterUsers();
    });

    _setupTripListeners();
  }

  void _reRegisterUsers() {
    if (_currentRiderId != null) registerRider(_currentRiderId!);
    if (_currentDriverId != null) registerDriver(_currentDriverId!);
  }

  void _setupTripListeners() {
    _socket!.off('new_trip_request');
    _socket!.on('new_trip_request', (data) {
      try {
        final trip = TripModel.fromMap(Map<String, dynamic>.from(data));
        _tripRequestController.add(trip);
      } catch (e) {
        logger.w('❌ Error parsing trip: $e');
      }
    });

    _socket!.off('trip_accepted');
    _socket!.on('trip_accepted', (data) {
      logger.w('🎉 [TRIP_SOCKET] Trip accepted!');
      _tripUpdateController.add({'event': 'accepted', 'data': data});
    });

    _socket!.off('trip_updated');
    _socket!.on('trip_updated', (data) {
      _tripUpdateController.add({'event': 'updated', 'data': data});
    });

    _socket!.off('trip_cancelled');
    _socket!.on('trip_cancelled', (data) {
      _tripUpdateController.add({'event': 'cancelled', 'data': data});
    });
  }

  void registerRider(String riderId) {
    _currentRiderId = riderId;
    if (isConnected.value) {
      emitWithAckRetry(_socket!, 'register_rider', riderId);
      logger.w('✅ [SOCKET] Rider Registered: $riderId');
    }
  }

  void registerDriver(String driverId) {
    _currentDriverId = driverId;
    if (isConnected.value) {
      emitWithAckRetry(_socket!, 'register_driver', driverId);
      logger.w('🚖 [SOCKET] Driver Online: $driverId');
    }
  }

  void clearRider() => _currentRiderId = null;

  void disconnect() {
    _socketAuth?.dispose();
    _socketAuth = null;
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    isConnected.value = false;
  }

  @override
  void onClose() {
    _tripRequestController.close();
    _tripUpdateController.close();
    disconnect();
    super.onClose();
  }
}
