import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/auth/socket_session_auth.dart';
import 'package:basra_taksi/services/socket_resilience.dart';
import 'package:get/get.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:latlong2/latlong.dart';
import '../config/backend_config.dart';
import 'dart:async';

class SocketLocationService extends GetxService {
  static SocketLocationService get to => Get.find<SocketLocationService>();

  IO.Socket? get socket => _socket;

  IO.Socket? _socket;
  SocketSessionAuth? _socketAuth;
  String? _userRoomId;
  Map<String, String>? _joinedTrip;

  final _locationController = StreamController<LatLng>.broadcast();
  final _tripUpdatesController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<LatLng> get locationStream => _locationController.stream;
  Stream<Map<String, dynamic>> get tripUpdatesStream =>
      _tripUpdatesController.stream;

  final Rx<LatLng?> lastLocation = Rx<LatLng?>(null);

  String get serverUrl => BackendConfig.socketUrl;
  bool get isSocketEnabled => BackendConfig.isSocketEnabled;
  RxBool isConnected = false.obs;
  bool get isEnabled => isSocketEnabled && isConnected.value;

  @override
  void onInit() {
    super.onInit();
    if (isSocketEnabled) {
      connect();
    }
  }

  void connect() {
    if (!isSocketEnabled || _socket != null) return;

    try {
      _socket = IO.io(
          serverUrl,
          IO.OptionBuilder()
              .setTransports(['websocket', 'polling'])
              .disableAutoConnect()
              .resilient()
              .setTimeout(60000)
              .build());

      _setupEventListeners();
      _socketAuth = SocketSessionAuth.attach(_socket!);

      logger.w('🔌 محاولة الاتصال بـ Socket.io: $serverUrl');
    } catch (e) {
      logger.w('❌ خطأ في الاتصال بـ Socket.io: $e');
    }
  }

  void joinUserRoom(String userId) {
    _userRoomId = userId; // remembered even while offline so _rejoinRooms() restores it on connect
    if (!isConnected.value) return;
    emitWithAckRetry(_socket!, 'join_user_room', userId);
    logger.w('🚪 انضم إلى غرفة المستخدم: $userId');
  }

  void onBalanceUpdate(Function(Map<String, dynamic>) callback) {
    if (!isConnected.value || _socket == null) {
      logger.w('⚠️ Socket غير متصل - لا يمكن تفعيل الـ listener');
      return;
    }
    _socket!.on('balance_updated', (data) {
      try {
        callback(Map<String, dynamic>.from(data));
      } catch (e) {
        logger.w('❌ خطأ في balance_updated callback: $e');
      }
    });
  }

  void _setupEventListeners() {
    _socket!.onConnect((_) {
      isConnected.value = true;
      logger.w('✅ Socket.io متصل بنجاح');
      _rejoinRooms();
    });

    _socket!.on('balance_updated', (data) {
      try {
        final map = Map<String, dynamic>.from(data as Map);
        final raw = map['balance'] ?? map['newBalance'];
        final newBalance = (raw as num?)?.toDouble();
        if (newBalance == null) return;

        if (Get.isRegistered<AuthController>()) {
          AuthController.to.updateBalanceLocally(newBalance);
        }
        logger.w('💰 [SOCKET] balance_updated → رصيد جديد: $newBalance د.ع');
      } catch (e) {
        logger.w('❌ خطأ في تحديث الرصيد عبر السوكيت: $e');
      }
    });

    _socket!.onDisconnect((_) {
      isConnected.value = false;
      logger.w('⚠️ Socket.io انقطع');
    });

    _socket!.onConnectError((error) {
      logger.w('❌ Socket.io خطأ الاتصال: $error');
    });

    _socket!.onError((error) {
      logger.w('❌ Socket.io خطأ: $error');
    });

    _socket!.on('location_changed', (data) {
      try {
        final locationData = data as Map<String, dynamic>;
        final lat = locationData['lat']?.toDouble();
        final lng = locationData['lng']?.toDouble();

        if (lat != null && lng != null) {
          final location = LatLng(lat, lng);
          lastLocation.value = location;
          _locationController.add(location);
          logger.w('📍 موقع جديد: $lat, $lng');
        }
      } catch (e) {
        logger.w('❌ خطأ في معالجة location_changed: $e');
      }
    });

    _socket!.on('trip_accepted', (data) {
      try {
        final tripData = data as Map<String, dynamic>;
        _tripUpdatesController.add({'event': 'accepted', 'data': tripData});
        logger.w('✅ تم قبول الرحلة');
      } catch (e) {
        logger.w('❌ خطأ في معالجة trip_accepted: $e');
      }
    });

    _socket!.on('trip_ended', (data) {
      try {
        final tripData = data as Map<String, dynamic>;
        _tripUpdatesController.add({'event': 'ended', 'data': tripData});
        logger.w('🏁 انتهت الرحلة');
      } catch (e) {
        logger.w('❌ خطأ في معالجة trip_ended: $e');
      }
    });

    _socket!.on('trip_cancelled', (data) {
      try {
        final tripData = data as Map<String, dynamic>;
        _tripUpdatesController.add({'event': 'cancelled', 'data': tripData});
        logger.w('❌ تم إلغاء الرحلة');
      } catch (e) {
        logger.w('❌ خطأ في معالجة trip_cancelled: $e');
      }
    });

    _socket!.on('error', (data) {
      try {
        final errorData = data as Map<String, dynamic>;
        logger.w('⚠️ خطأ من السيرفر: ${errorData['message']}');
      } catch (e) {
        logger.w('❌ خطأ في معالجة error: $e');
      }
    });
  }

  /// A reconnect (token upgrade, network drop) lands on a fresh server socket: rooms are lost.
  void _rejoinRooms() {
    final userId = _userRoomId;
    if (userId != null) emitWithAckRetry(_socket!, 'join_user_room', userId);
    final trip = _joinedTrip;
    if (trip != null) emitWithAckRetry(_socket!, 'join_trip', trip);
  }

  void disconnect() {
    _socketAuth?.dispose();
    _socketAuth = null;
    _socket?.disconnect();
    _socket?.dispose();
    _socket = null;
    isConnected.value = false;
    logger.w('🔌 تم قطع الاتصال بـ Socket.io');
  }

  void joinTrip({
    required String tripId,
    required String userId,
    required String userType,
  }) {
    _joinedTrip = {'tripId': tripId, 'userId': userId, 'userType': userType}; // remembered even while offline so _rejoinRooms() restores it on connect
    if (!isConnected.value) {
      logger.w('⚠️ Socket غير متصل - تخطي joinTrip');
      return;
    }

    emitWithAckRetry(_socket!, 'join_trip', _joinedTrip!);

    logger.w('📍 تم الانضمام للرحلة: $tripId ($userType)');
  }

  void updateLocation({
    required String tripId,
    required double lat,
    required double lng,
  }) {
    if (!isConnected.value) {
      logger.w('⚠️ Socket غير متصل - تخطي تحديث الموقع');
      return;
    }

    _socket!.emit('update_location', {
      'tripId': tripId,
      'lat': lat,
      'lng': lng,
      'timestamp': DateTime.now().toIso8601String(),
    });

    lastLocation.value = LatLng(lat, lng);
  }

  void endTrip(String tripId) {
    if (!isConnected.value) {
      logger.w('⚠️ Socket غير متصل - تخطي endTrip');
      return;
    }

    _joinedTrip = null;
    _socket!.emit('end_trip', {'tripId': tripId});
    logger.w('🏁 تم إرسال إنهاء الرحلة: $tripId');
  }

  void leaveTrip(String tripId) {
    if (!isConnected.value) return;

    _joinedTrip = null;
    _socket!.emit('leave_trip', {'tripId': tripId});
    logger.w('🚪 تم الخروج من الرحلة: $tripId');
  }

  void onLocationChanged(Function(Map<String, dynamic>) callback) {
    if (!isConnected.value) return;

    _socket!.on('location_changed', (data) {
      try {
        final locationData = data as Map<String, dynamic>;
        final lat = locationData['lat']?.toDouble();
        final lng = locationData['lng']?.toDouble();

        if (lat != null && lng != null) {
          lastLocation.value = LatLng(lat, lng);
        }

        callback(locationData);
      } catch (e) {
        logger.w('❌ خطأ في معالجة location_changed: $e');
      }
    });
  }

  void listenForBalanceUpdates() {
    if (!isConnected.value) return;
    _socket?.off('balance_updated');
    _socket!.on('balance_updated', (data) {
      try {
        final map = Map<String, dynamic>.from(data as Map);
        final newBalance =
            (map['balance'] ?? map['newBalance'] as num?)?.toDouble();
        if (newBalance == null) return;

        if (Get.isRegistered<AuthController>()) {
          final auth = Get.find<AuthController>();
          final user = auth.currentUser.value;
          if (user != null) {
            auth.currentUser.value = user.copyWith(balance: newBalance);
            auth.currentUser.refresh();
            logger.w('✅ [SOCKET] balance_updated → رصيد جديد: $newBalance د.ع');
          }
        }
      } catch (e) {
        logger.w('❌ خطأ في معالجة balance_updated: $e');
      }
    });
  }

  void onTripEnded(Function(Map<String, dynamic>) callback) {
    if (!isConnected.value) return;

    _socket!.on('trip_ended', (data) {
      callback(data as Map<String, dynamic>);
    });
  }

  void onError(Function(Map<String, dynamic>) callback) {
    if (!isConnected.value) return;

    _socket!.on('error', (data) {
      callback(data as Map<String, dynamic>);
    });
  }

  void removeAllListeners() {
    _socket?.off('location_changed');
    _socket?.off('trip_ended');
    _socket?.off('error');
  }

  @override
  void onClose() {
    _locationController.close();
    _tripUpdatesController.close();
    disconnect();
    super.onClose();
  }
}
