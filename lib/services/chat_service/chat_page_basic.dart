import 'dart:async';

import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/chat_service/communication_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart' as intl;
import 'package:basra_taksi/controllers/auth_controller.dart';

import 'package:basra_taksi/models/chat_model.dart';

enum UserType { driver, rider }

class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final TextEditingController _msgController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  final CommunicationService _chatService = Get.find<CommunicationService>();
  final AuthController _authController = Get.find<AuthController>();

  late String chatId;
  late String otherUserId;
  late String otherUserName;
  late String tripId;
  late UserType currentUserType;
  String? otherUserPhone;
  String? otherUserImage;
  final List<String> driverQuickMessages = [
    'أنا في الطريق إليك',
    'وصلت الموقع',
    'أين أنت؟',
    'سأتأخر قليلاً'
  ];
  final List<String> riderQuickMessages = [
    'أنا في الانتظار',
    'سأنزل حالاً',
    'أين مكانك؟',
    'شكراً لك'
  ];
  StreamSubscription? _messageSubscription;

  @override
  void initState() {
    super.initState();

    final args = Get.arguments as Map<String, dynamic>;
    otherUserId = args['otherUserId'];
    otherUserName = args['otherUserName'];
    tripId = args['tripId'];
    otherUserPhone = args['otherUserPhone'];
    otherUserImage = args['otherUserImage'];
    final typeStr = args['currentUserType'] as String? ?? 'rider';
    currentUserType =
        typeStr == UserType.driver.name ? UserType.driver : UserType.rider;

    chatId = _chatService.createChatId(
      _authController.currentUser.value!.id,
      otherUserId,
      tripId,
    );

    if (otherUserPhone == null || otherUserPhone!.isEmpty) {
      _fetchOtherUserDetails();
    }

    _chatService.loadMessages(chatId).then((_) {
      _messageSubscription = _chatService.messageStream.listen((newMsg) {
        logger.w('🔔 Chat Page: رسالة جديدة ${newMsg.message}');
        if (mounted) {
          setState(() {});
          // Scroll after the frame is fully rebuilt with the new message
          WidgetsBinding.instance
              .addPostFrameCallback((_) => _scrollToBottom());
        }
      });

      // Scroll after initial load renders
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients && mounted) {
        try {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        } catch (e) {
          logger.w('⚠️ Scroll error: $e');
        }
      }
    });
  }

  Future<void> _fetchOtherUserDetails() async {
    final userData = await _chatService.getOtherUserProfile(otherUserId);
    if (userData != null && mounted) {
      setState(() {
        otherUserPhone = userData['phone'];
        otherUserImage = userData['profileImage'] ?? userData['image'];
      });
    }
  }

  @override
  void dispose() {
    _chatService.leaveChat();
    _messageSubscription?.cancel();

    _msgController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Color _getUserColor() {
    return currentUserType == UserType.driver
        ? Colors.blue.shade700
        : Colors.green.shade700;
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = _getUserColor();
    final quickMessages = currentUserType == UserType.driver
        ? driverQuickMessages
        : riderQuickMessages;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: primaryColor,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(otherUserName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const Text('متصل الآن',
                style: TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: Obx(() {
              final messageCount = _chatService.messages.length;

              if (_chatService.isLoading.value && messageCount == 0) {
                return Center(
                    child: CircularProgressIndicator(color: primaryColor));
              }

              if (messageCount == 0) {
                return _buildEmptyState(primaryColor);
              }

              return ListView.builder(
                controller: _scrollController,
                reverse: false,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                itemCount: messageCount,
                itemBuilder: (context, index) {
                  final msg = _chatService.messages[index];
                  final isMe =
                      msg.senderId == _authController.currentUser.value!.id;

                  bool showDateSeparator = false;
                  if (index == 0) {
                    showDateSeparator = true;
                  } else {
                    final prevMsg = _chatService.messages[index - 1];
                    if (!_isSameDay(prevMsg.timestamp, msg.timestamp)) {
                      showDateSeparator = true;
                    }
                  }

                  return Column(
                    children: [
                      if (showDateSeparator) _buildDateSeparator(msg.timestamp),
                      _buildMessageBubble(msg, isMe, primaryColor),
                    ],
                  );
                },
              );
            }),
          ),
          Container(
            height: 40,
            margin: const EdgeInsets.symmetric(vertical: 8),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: quickMessages.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                return ActionChip(
                  label: Text(quickMessages[index],
                      style: TextStyle(color: primaryColor, fontSize: 12)),
                  backgroundColor: primaryColor.withValues(alpha: 0.05),
                  side: BorderSide(color: primaryColor.withValues(alpha: 0.2)),
                  onPressed: () => _handleSend(quickMessages[index]),
                );
              },
            ),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                    color: Colors.black12, blurRadius: 4, offset: Offset(0, -2))
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _msgController,
                    decoration: InputDecoration(
                      hintText: 'اكتب رسالتك...',
                      fillColor: Colors.grey.shade100,
                      filled: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(25),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 10),
                    ),
                    onSubmitted: _handleSend,
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => _handleSend(_msgController.text),
                  child: CircleAvatar(
                    backgroundColor: primaryColor,
                    radius: 22,
                    child: const Icon(Icons.send_rounded,
                        color: Colors.white, size: 20),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _handleSend(String text) {
    if (text.trim().isEmpty) return;
    _chatService.sendMessage(
        chatId: chatId, message: text, tripId: tripId, receiverId: otherUserId);
    _msgController.clear();
  }

  Widget _buildEmptyState(Color color) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.chat_bubble_outline,
              size: 64, color: color.withValues(alpha: 0.3)),
          const SizedBox(height: 16),
          Text('ابدأ المحادثة الآن',
              style: TextStyle(color: Colors.grey.shade500, fontSize: 16)),
        ],
      ),
    );
  }

  Widget _buildMessageBubble(ChatMessage msg, bool isMe, Color color) {
    final timeStr = intl.DateFormat('hh:mm a').format(msg.timestamp);
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 8),
      child: Align(
        alignment:
            isMe ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
        child: Container(
          constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.75),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: isMe ? color : Colors.grey.shade200,
            borderRadius: BorderRadiusDirectional.only(
              topStart: const Radius.circular(16),
              topEnd: const Radius.circular(16),
              bottomEnd: isMe ? const Radius.circular(16) : Radius.zero,
              bottomStart: isMe ? Radius.zero : const Radius.circular(16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(msg.message,
                  style: TextStyle(
                      color: isMe ? Colors.white : Colors.black87,
                      fontSize: 15)),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(timeStr,
                      style: TextStyle(
                          color: isMe ? Colors.white70 : Colors.black54,
                          fontSize: 10)),
                  if (isMe) ...[
                    const SizedBox(width: 4),
                    Icon(
                        msg.isSending
                            ? Icons.access_time
                            : (msg.read ? Icons.done_all : Icons.done),
                        size: 12,
                        color: Colors.white70),
                  ]
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDateSeparator(DateTime date) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(8)),
          child: Text(intl.DateFormat('dd/MM/yyyy').format(date),
              style: TextStyle(color: Colors.grey.shade600, fontSize: 11)),
        ),
      ),
    );
  }

  bool _isSameDay(DateTime d1, DateTime d2) =>
      d1.year == d2.year && d1.month == d2.month && d1.day == d2.day;
}
