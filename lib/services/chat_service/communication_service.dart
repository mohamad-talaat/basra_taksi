import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/models/chat_model.dart';
import 'package:basra_taksi/services/auth/session_auth.dart';
import 'package:basra_taksi/services/auth/socket_session_auth.dart';
import 'package:basra_taksi/services/notification/fcm_setup.dart';
import 'package:basra_taksi/services/notification/notification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:socket_io_client/socket_io_client.dart' as IO;
import 'package:url_launcher/url_launcher.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/utils/safe_log.dart';

// Resolved from BackendConfig (HTTPS by default) instead of the raw-IP :3000.
String get kBaseUrl => BackendConfig.apiBaseUrl;
String get kSocketUrl => BackendConfig.socketUrl;

class CommunicationService extends GetxService {
  static CommunicationService get to => Get.find();

  late IO.Socket socket;
  SocketSessionAuth? _socketAuth;
  final AuthController _authController = Get.find<AuthController>();
  final NotificationService _notifService = Get.find<NotificationService>();
  final _messageStreamController = StreamController<ChatMessage>.broadcast();
  Stream<ChatMessage> get messageStream => _messageStreamController.stream;

  RxList<ChatMessage> messages = <ChatMessage>[].obs;
  RxBool isLoading = false.obs;
  String? currentOpenedChatId;

  Map<String, String> get _headers {
    return {
      'Content-Type': 'application/json',
      'x-api-key': BackendConfig.apiSecret.toString().trim(),
    };
  }

  @override
  void onInit() {
    super.onInit();
    _initSocket();
  }

  void _initSocket() {
    socket = IO.io(
        kSocketUrl,
        IO.OptionBuilder()
            .setTransports(['websocket'])
            .disableAutoConnect()
            .setExtraHeaders(_headers)
            .build());

    _socketAuth = SocketSessionAuth.attach(socket);

    socket.onConnect((_) {
      logger.w('✅ Socket Connected');
      _joinUserRooms();
      if (currentOpenedChatId != null) {
        socket.emit('join_chat', currentOpenedChatId);
      }
    });

    socket.onReconnect((_) {
      logger.w('🔄 Socket Reconnected - rejoining rooms');
      _joinUserRooms();
      if (currentOpenedChatId != null) {
        socket.emit('join_chat', currentOpenedChatId);
      }
    });

    ever(_authController.currentUser, (user) {
      if (user != null && socket.connected) {
        logger.w('🔄 Late join - user now available: ${user.id}');
        _joinUserRooms();
      }
    });

    socket.on('new_message', (data) {
      logger.w('📩 New Socket Message Received: $data');
      try {
        final newMsg = ChatMessage.fromJson(data['message']);
        final String incomingChatId = data['chatId'] ?? '';

        if (incomingChatId.trim().toLowerCase() ==
            currentOpenedChatId?.trim().toLowerCase()) {
          final bool messageExists = messages.any((m) =>
              (m.id != null && m.id == newMsg.id) ||
              (m.tempId != null &&
                  m.senderId == newMsg.senderId &&
                  m.message == newMsg.message &&
                  m.timestamp.difference(newMsg.timestamp).inSeconds.abs() <
                      5));

          if (!messageExists) {
            final tempIndex = messages.indexWhere((m) =>
                m.tempId != null &&
                m.senderId == newMsg.senderId &&
                m.message == newMsg.message &&
                m.timestamp.difference(newMsg.timestamp).inSeconds.abs() < 5);

            if (tempIndex != -1) {
              messages[tempIndex] = newMsg;
            } else {
              messages.add(newMsg);
            }

            messages.sort((a, b) {
              final cmp = a.timestamp.compareTo(b.timestamp);
              if (cmp != 0) return cmp;
              if (a.tempId != null && b.tempId == null) return -1;
              if (a.tempId == null && b.tempId != null) return 1;
              return 0;
            });
            messages.refresh();
            _messageStreamController.add(newMsg);
          }
        } else {
          final tripId = (data['tripId'] ?? '').toString();
          final senderName = (data['senderName'] ?? 'مستخدم').toString();
          logger.w('🔔 New message badge: tripId=$tripId, from=$senderName');
          _notifService.handleNewChatMessage(tripId: tripId);
          _notifService.playSound('message');

          final msgPreview = newMsg.message.length > 50
              ? '${newMsg.message.substring(0, 50)}...'
              : newMsg.message;

          // ❌ تم تعطيل الإشعار المحلي المكرر لمنع الظهور مرتين في شريط الإشعارات
          /*
          _showChatLocalNotif(
            senderName: senderName,
            body: msgPreview,
            tripId: tripId,
            chatId: incomingChatId,
          );
          */

          // ✅ نكتفي بعرض التنبيه العائم الجميل داخل التطبيق فقط
          Future.microtask(() {
            Get.snackbar(
              '💬 رسالة من $senderName',
              msgPreview,
              snackPosition: SnackPosition.TOP,
              backgroundColor: Colors.indigo.shade800,
              colorText: Colors.white,
              icon: const Icon(Icons.chat_bubble, color: Colors.white),
              duration: const Duration(seconds: 4),
              margin: const EdgeInsets.all(12),
              borderRadius: 16,
              isDismissible: true,
              forwardAnimationCurve: Curves.easeOutBack,
            );
          });
        }
      } catch (e) {
        logger.w('❌ Socket parsing error: $e');
      }
    });
  }

  Future<void> loadMessages(String chatId) async {
    _clearBadgeForChat(chatId);

    if (currentOpenedChatId != chatId) {
      messages.clear();
      isLoading.value = true;
    }

    currentOpenedChatId = chatId;

    socket.emit('join_chat', chatId);
    try {
      final uri = Uri.parse('$kBaseUrl/chat/$chatId/messages?limit=50');
      final response =
          await http.get(uri, headers: await SessionAuth.headers());

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          final List<dynamic> list = data['messages'];
          final parsed = list.map((e) => ChatMessage.fromJson(e)).toList();

          // Merge any socket-delivered messages that arrived before HTTP response
          final existingIds =
              parsed.map((m) => m.id).whereType<String>().toSet();
          final socketOnly = messages
              .where((m) => m.id == null || !existingIds.contains(m.id))
              .toList();
          parsed.addAll(socketOnly);

          // Stable sort oldest→newest
          parsed.sort((a, b) {
            final cmp = a.timestamp.compareTo(b.timestamp);
            if (cmp != 0) return cmp;
            if (a.tempId != null && b.tempId == null) return -1;
            if (a.tempId == null && b.tempId != null) return 1;
            return 0;
          });
          messages.assignAll(parsed);
        }
      }
    } catch (e) {
      logger.w('❌ Error loading messages: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> sendMessage({
    required String chatId,
    required String message,
    required String tripId,
    required String receiverId,
  }) async {
    if (message.trim().isEmpty) return false;
    final currentUser = _authController.currentUser.value;
    if (currentUser == null) return false;

    final tempId = 'temp_${DateTime.now().millisecondsSinceEpoch}';
    final clientMessageId = '${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(1 << 30).toRadixString(16)}';
    final tempMsg = ChatMessage(
      id: null,
      tempId: tempId,
      chatId: chatId,
      senderId: currentUser.id,
      receiverId: receiverId,
      message: message,
      tripId: tripId,
      timestamp: DateTime.now(),
      isSending: true,
    );

    messages.add(tempMsg);
    messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    messages.refresh();

    try {
      final uri = Uri.parse('$kBaseUrl/chat/send');
      final payload = jsonEncode({
        'chatId': chatId,
        'senderId': currentUser.id,
        'receiverId': receiverId,
        'message': message,
        'tripId': tripId,
        // Idempotency key: the same id is re-sent on retry, the server stores the message once.
        'clientMessageId': clientMessageId,
      });

      Future<http.Response> post() async => http
          .post(uri, headers: await SessionAuth.headers(), body: payload)
          .timeout(const Duration(seconds: 12));

      http.Response response;
      try {
        response = await post();
      } on Exception catch (e) {
        logSwallowed('chat.send.retry', e); // lost response / flaky network: one safe retry (deduplicated server-side)
        response = await post();
      }

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          final realMsg = ChatMessage.fromJson(data['message']);

          final index = messages.indexWhere((m) => m.tempId == tempId);
          if (index != -1) {
            messages[index] = realMsg;
          } else {
            // tempMsg was already removed (e.g. socket beat the HTTP response)
            // Only add if not already present
            final alreadyExists =
                messages.any((m) => m.id != null && m.id == realMsg.id);
            if (!alreadyExists) messages.add(realMsg);
          }
          // Re-sort after replacement so sender UI matches receiver
          messages.sort((a, b) {
            final cmp = a.timestamp.compareTo(b.timestamp);
            if (cmp != 0) return cmp;
            // Stable tie-break: temp messages (local) go before server-confirmed
            if (a.tempId != null && b.tempId == null) return -1;
            if (a.tempId == null && b.tempId != null) return 1;
            return 0;
          });
          messages.refresh();

          // ✅ Broadcast the confirmed message to any listeners on messageStream
          _messageStreamController.add(realMsg);

          return true;
        }
      }

      messages.removeWhere((m) => m.tempId == tempId);
      return false;
    } catch (e) {
      logger.w('❌ Send error: $e');
      messages.removeWhere((m) => m.tempId == tempId);
      return false;
    }
  }

  void _clearBadgeForChat(String chatId) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        final parts = chatId.split('_');
        if (parts.length >= 3) {
          final tripId = parts.sublist(2).join('_');
          _notifService.clearChatCountForTrip(tripId);
        }
      } catch (e) {
        logger.w('Error clearing badge: $e');
      }
    });
  }

  void _joinUserRooms() {
    if (_authController.currentUser.value != null) {
      final uid = _authController.currentUser.value!.id;
      socket.emit('join', uid);
      socket.emit('join', 'user:$uid');
      logger.w('✅ Joined rooms: $uid & user:$uid');
    }
  }

  void leaveChat() {
    currentOpenedChatId = null;
  }

  String createChatId(String userId1, String userId2, String tripId) {
    final userIds = [userId1, userId2]..sort();
    return '${userIds[0]}_${userIds[1]}_$tripId';
  }

  Future<void> markMessagesAsSeen(String chatId, String userId) async {
    try {
      await http.post(
        Uri.parse('$kBaseUrl/chat/$chatId/seen'),
        headers: await SessionAuth.headers(),
        body: jsonEncode({'userId': userId}),
      );
    } catch (e) {
      logger.w('Failed to mark seen: $e');
    }
  }

  Future<Map<String, dynamic>?> getOtherUserProfile(String userId) async {
    try {
      final uri = Uri.parse('$kBaseUrl/users/$userId/profile');

      final response =
          await http.get(uri, headers: await SessionAuth.headers());

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['success'] == true) {
          return data['user'];
        }
      }
      return null;
    } catch (e) {
      logger.w('❌ Error fetching user profile: $e');
      return null;
    }
  }

  Future<void> makePhoneCall(String? phoneNumber) async {
    if (phoneNumber == null || phoneNumber.isEmpty) {
      Get.snackbar('تنبيه', 'رقم الهاتف غير متاح',
          backgroundColor: Colors.orange, colorText: Colors.white);
      return;
    }
    final cleanNumber = phoneNumber.replaceAll(RegExp(r'[^0-9+]'), '');
    final Uri phoneUri = Uri.parse('tel:$cleanNumber');
    if (await canLaunchUrl(phoneUri)) {
      await launchUrl(phoneUri);
    } else {
      Get.snackbar('خطأ', 'تعذر إجراء الاتصال');
    }
  }

  Future<void> openWhatsApp(String? phone) async {
    if (phone == null || phone.isEmpty) {
      Get.snackbar('تنبيه', 'رقم الهاتف غير متاح للواتساب',
          backgroundColor: Colors.orange, colorText: Colors.white);
      return;
    }

    String cleanPhone =
        phone.replaceAll(' ', '').replaceAll('+', '').replaceAll('-', '');

    if (!cleanPhone.startsWith('964')) {
      if (cleanPhone.startsWith('0')) {
        cleanPhone = cleanPhone.substring(1);
      }
      cleanPhone = '964$cleanPhone';
    }

    final url = 'https://wa.me/$cleanPhone';
    final uri = Uri.parse(url);

    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      Get.snackbar('خطأ', 'واتساب غير مثبت أو الرابط غير صالح');
    }
  }

  Future<void> _showChatLocalNotif({
    required String senderName,
    required String body,
    required String tripId,
    required String chatId,
  }) async {
    try {
      final notifId = chatId.hashCode.abs() % 100000;
      await fcmLocalNotifications.show(
        notifId,
        '💬 رسالة من $senderName',
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'chat',
            'الرسائل',
            importance: Importance.high,
            priority: Priority.high,
            autoCancel: true,
            visibility: NotificationVisibility.public,
          ),
          iOS: DarwinNotificationDetails(
              presentAlert: true, presentSound: false),
        ),
        payload: 'chat:$chatId:$tripId',
      );
    } catch (err) { logSwallowed('communication_service._showChatLocalNotif', err); }
  }

  @override
  void onClose() {
    _socketAuth?.dispose();
    _messageStreamController.close();
    super.onClose();
  }
}
