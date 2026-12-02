import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/services/backend_adapter.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class AdminNotificationBadgeWidget extends StatelessWidget {
  final VoidCallback onTap;
  final double size;
  const AdminNotificationBadgeWidget(
      {super.key,
      required this.onTap,
      this.size = 40,
      this.top,
      this.start,
      this.end,
      this.bottom});
  final double? top, start, end, bottom;

  @override
  Widget build(BuildContext context) {
    final userId = Get.find<AuthController>().currentUser.value?.id;
    return PositionedDirectional(
      top: top,
      start: start,
      end: end,
      bottom: bottom,
      child: StreamBuilder<QuerySnapshot>(
        stream: BackendAdapter.instance
            .collection('adminnotifications')
            .snapshots(),
        builder: (context, snapshot) {
          final unreadCount = snapshot.data?.docs.where((doc) {
                final data = doc.data();
                final isForMe =
                    (data['target'] == 'all' || data['target'] == 'drivers') ||
                        (data['target'] == 'user' && data['userId'] == userId);
                return isForMe && !(data['isRead'] ?? false);
              }).length ??
              0;

          return GestureDetector(
            onTap: onTap,
            child: Stack(
              children: [
                Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                      color: context.palette.surface,
                      shape: BoxShape.circle,
                      boxShadow: [
                        const BoxShadow(color: Colors.black26, blurRadius: 8)
                      ]),
                  child: Icon(Icons.notifications,
                      color: unreadCount > 0 ? Colors.orange : context.palette.textSecondary),
                ),
                if (unreadCount > 0)
                  PositionedDirectional(
                      start: 0,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                            color: Colors.red, shape: BoxShape.circle),
                        child: Text(unreadCount > 9 ? '9+' : '$unreadCount',
                            style: const TextStyle(
                                color: Colors.white, fontSize: 10)),
                      )),
              ],
            ),
          );
        },
      ),
    );
  }
}
