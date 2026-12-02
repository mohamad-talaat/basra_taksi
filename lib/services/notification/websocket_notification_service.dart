import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/auth/socket_session_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/services/notification/fcm_setup.dart'
    show claimNotificationKey;
import 'package:basra_taksi/services/chat_service/sound_service.dart';
import 'dart:async';

class WebSocketNotificationService extends GetxService {
  static WebSocketNotificationService get to => Get.find();

  IO.Socket? _socket;
  SocketSessionAuth? _socketAuth;
  Timer? _heartbeatTimer;
  // HTTPS via nginx (BackendConfig), not the raw-IP :3000.
  String get serverUrl => BackendConfig.socketUrl;

  final RxBool isConnected = false.obs;
  final RxList<Map<String, dynamic>> pendingNotifications =
      <Map<String, dynamic>>[].obs;

  @override
  Future<void> onInit() async {
    super.onInit();
    await _connect();
    _startHeartbeat();
  }

  Future<void> _connect() async {
    try {
      _socket = IO.io(serverUrl, <String, dynamic>{
        'transports': ['websocket', 'polling'],
        'autoConnect': false,
        'reconnection': true,
        'reconnectionAttempts': 1000000,
        'reconnectionDelay': 1000,
        'reconnectionDelayMax': 15000,
        'randomizationFactor': 0.5,
      });

      _socket!.onConnect((_) {
        if (kDebugMode) {
          logger.w('🔌 WebSocket connected');
        }
        isConnected.value = true;
        _registerForNotifications();
      });

      _socket!.onDisconnect((_) {
        if (kDebugMode) {
          logger.w('🔌 WebSocket disconnected');
        }
        isConnected.value = false;
      });

      _socket!.on('notification', (data) {
        _handleNotification(data);
      });

      _socket!.on('notification_registered', (data) {
        if (kDebugMode) {
          logger.w('✅ Notification registration confirmed: \$data');
        }
      });

      _socket!.on('heartbeat_ack', (data) {});

      _socketAuth = SocketSessionAuth.attach(_socket!);
    } catch (e) {
      if (kDebugMode) {
        logger.w('❌ WebSocket connection error: \$e');
      }
    }
  }

  void _registerForNotifications() {
    if (!Get.isRegistered<AuthController>()) return;
    final user = AuthController.to.currentUser.value;
    if (user == null) return;

    final userId = user.id;
    final userType = user.userType.name;

    _socket?.emit('register_notifications', {
      'userId': userId,
      'userType': userType,
    });

    if (kDebugMode) {
      logger.w('📝 Registered for notifications: $userId ($userType)');
    }
  }

  bool wasRecentlyHandled(String key) => _recentWsIds.contains(key);

  final _recentWsIds = <String>{};

  void _handleNotification(dynamic data) {
    try {
      final notification = data as Map<String, dynamic>;

      final ndata = notification['data'] as Map<String, dynamic>?;
      final type = ndata?['type'] ?? notification['type'] ?? '';
      final action = ndata?['action'] ?? notification['type'] ?? '';

      // ⚠️ Chat messages are fully owned by CommunicationService's 'new_message'
      // socket listener (local notif + snackbar). Showing them here too would
      // triple-fire the same chat notification, so we skip entirely.
      if (type == 'chat' || action == 'open_chat') {
        return;
      }

      final dedupKey =
          ndata?['tripId'] ?? ndata?['chatId'] ?? notification['id'] ?? '';
      final dedupAction = '$action:$dedupKey';

      // ✅ Shared cross-channel dedup: whichever of (socket, FCM) arrives FIRST
      // wins and shows the UI; the other channel is suppressed.
      if (claimNotificationKey(dedupAction)) {
        if (kDebugMode) {
          logger.w(
              '⚠️ [WS] Duplicate suppressed (already shown via FCM/socket): $dedupAction');
        }
        return;
      }

      _showNotification(notification);
      _markAsDelivered(notification['id'], notification['userId']);
      _handleNotificationAction(notification);
    } catch (e) {
      if (kDebugMode) {
        logger.w('❌ Error handling notification: $e');
      }
    }
  }

  void _showNotification(Map<String, dynamic> notification) {
    final type = notification['type'] as String?;
    final title = notification['title'] as String;
    final body = notification['body'] as String;

    // Route all sound playback through the unified SoundService instead of
    // an ad-hoc AudioPlayer here — prevents Audio Focus conflicts with the
    // native system notification sound.
    if (Get.isRegistered<SoundService>()) {
      if (type == 'new_trip_request') {
        SoundService.to.playNewTripSound();
      } else if (type == 'chat') {
        SoundService.to.playChatSound();
      } else {
        SoundService.to.playTripUpdateSound();
      }
    }

    Get.snackbar(
      title,
      body,
      snackPosition: SnackPosition.TOP,
      backgroundColor: type == 'new_trip_request'
          ? Colors.green.shade700
          : Colors.blue.shade700,
      colorText: Colors.white,
      icon: Icon(
        type == 'new_trip_request' ? Icons.local_taxi : Icons.notifications,
        color: Colors.white,
      ),
      duration: const Duration(milliseconds: 2500),
      isDismissible: true,
      dismissDirection: DismissDirection.horizontal,
      onTap: (_) => _handleNotificationAction(notification),
    );
  }

  void _handleNotificationAction(Map<String, dynamic> notification) {
    if (kDebugMode) {
      logger.w('🎯 Notification action: \$action');
    }
  }

  void _markAsDelivered(String? notificationId, String? userId) {
    if (notificationId == null) return;

    _socket?.emit('notification_delivered', {
      'notificationId': notificationId,
      'userId': userId,
    });
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!isConnected.value) return;
      if (!Get.isRegistered<AuthController>()) return;
      final user = AuthController.to.currentUser.value;
      if (user == null) return;
      _socket?.emit('heartbeat', {'userId': user.id});
    });
  }

  @override
  void onClose() {
    _heartbeatTimer?.cancel();
    _socketAuth?.dispose();
    _socket?.disconnect();
    _socket?.dispose();
    super.onClose();
  }
}
