import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/services/notification/notification_service.dart';
import 'package:basra_taksi/main.dart';

class ChatBadgeButton extends StatelessWidget {
  final String tripId;
  final VoidCallback onPressed;
  final Color color;
  final String label;
  final IconData icon;

  const ChatBadgeButton({
    super.key,
    required this.tripId,
    required this.onPressed,
    this.color = Colors.blue,
    this.label = 'رسالة',
    this.icon = Icons.chat_bubble_outline,
  });

  @override
  Widget build(BuildContext context) {
    final notifService = Get.find<NotificationService>();

    return Obx(() {
      // ignore: invalid_use_of_protected_member
      final _ = notifService.unreadChatPerTrip.value;
      final unreadCount = notifService.getUnreadChatCountForTrip(tripId);

      if (unreadCount > 0) {
        logger.d(
            '🔴 ChatBadgeButton: trip $tripId has $unreadCount unread messages');
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                onPressed: onPressed,
                icon: Icon(icon),
                color: color,
                iconSize: 20,
                style: IconButton.styleFrom(
                  backgroundColor: color.withValues(alpha: 0.2),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                  padding: const EdgeInsets.all(1),
                ),
              ),
              if (unreadCount > 0)
                PositionedDirectional(
                  start: 0,
                  top: 0,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    constraints: const BoxConstraints(
                      minWidth: 18,
                      minHeight: 18,
                    ),
                    child: Text(
                      unreadCount > 9 ? '9+' : '$unreadCount',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      );
    });
  }
}
