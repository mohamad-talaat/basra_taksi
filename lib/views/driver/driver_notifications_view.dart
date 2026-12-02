import 'dart:async';
import 'package:basra_taksi/widgets/state_views.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/services/backend_adapter.dart';
import 'package:basra_taksi/services/notification/notification_service.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/services/socket_location_service.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:basra_taksi/core/theme/app_colors.dart';

class DriverNotificationsView extends StatefulWidget {
  const DriverNotificationsView({super.key});

  @override
  State<DriverNotificationsView> createState() =>
      _DriverNotificationsViewState();
}

class _DriverNotificationsViewState extends State<DriverNotificationsView> {
  final authController = Get.find<AuthController>();

  Future<List<QueryDocumentSnapshot>>? _notifFuture;
  Timer? _refreshTimer;
  dynamic _socketSub;

  @override
  void initState() {
    super.initState();
    timeago.setLocaleMessages('ar', timeago.ArMessages());
    _reload();

    _refreshTimer =
        Timer.periodic(const Duration(seconds: 30), (_) => _reload());

    SocketLocationService.to.socket
        ?.on('collection:adminnotifications', (_) => _reload());
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    SocketLocationService.to.socket?.off('collection:adminnotifications');
    super.dispose();
  }

  void _reload() {
    final userId = authController.currentUser.value?.id;
    if (userId == null || !mounted) return;
    setState(() {
      _notifFuture = _fetchAll(userId);
    });
  }

  Future<List<QueryDocumentSnapshot>> _fetchAll(String userId) async {
    final snap =
        await BackendAdapter.instance.collection('adminnotifications').get();

    final docs = snap.docs.where((doc) {
      final data = doc.data();
      final target = (data['target'] ?? '').toString().toLowerCase();
      return target == 'all' ||
          target == 'drivers' ||
          (target == 'user' && data['userId']?.toString() == userId);
    }).toList();

    docs.sort((a, b) {
      final ta = a.data()['createdAt'] as Timestamp?;
      final tb = b.data()['createdAt'] as Timestamp?;
      if (ta == null && tb == null) return 0;
      if (ta == null) return 1;
      if (tb == null) return -1;
      return tb.compareTo(ta);
    });
    return docs;
  }

  @override
  Widget build(BuildContext context) {
    final userId = authController.currentUser.value?.id;
    if (userId == null) {
      return const Scaffold(body: Center(child: Text('يرجى تسجيل الدخول')));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('الإشعارات'),
        actions: [_buildMenu(userId)],
      ),
      body: Obx(() {
        if (!NotificationService.to.notifEnabled.value) {
          return const Center(child: Text('الإشعارات متوقفة 🔕'));
        }
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: FutureBuilder<List<QueryDocumentSnapshot>>(
            future: _notifFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SkeletonList(itemCount: 6);
              }
              final notifications = snapshot.data ?? [];
              if (notifications.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.notifications_none,
                          size: 80, color: context.palette.textDisabled),
                      const SizedBox(height: 16),
                      const Text('لا توجد إشعارات حالياً',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w500)),
                    ],
                  ),
                );
              }
              return ListView.separated(
                padding: EdgeInsets.only(
                    top: 8, bottom: 8 + MediaQuery.viewPaddingOf(context).bottom),
                itemCount: notifications.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 1, indent: 72),
                itemBuilder: (context, index) {
                  final doc = notifications[index];
                  final data = doc.data();
                  final isRead = data['isRead'] ?? false;
                  final ts = data['createdAt'] as Timestamp?;
                  return Container(
                    color: isRead ? null : Colors.orange.withOpacity(0.05),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: Colors.orange.withOpacity(0.15),
                        child: const Icon(Icons.campaign,
                            color: Colors.orange, size: 24),
                      ),
                      title: Row(children: [
                        Expanded(
                          child: Text(data['title'] ?? 'إشعار',
                              style: TextStyle(
                                  fontWeight: isRead
                                      ? FontWeight.normal
                                      : FontWeight.bold)),
                        ),
                        if (!isRead)
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                                color: Colors.orange, shape: BoxShape.circle),
                          ),
                      ]),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 4),
                          Text(data['body'] ?? ''),
                          const SizedBox(height: 4),
                          Text(
                            ts != null
                                ? timeago.format(ts.toDate(), locale: 'ar')
                                : 'توقيت غير محدد',
                            style: TextStyle(
                                fontSize: 12, color: context.palette.textSecondary),
                          ),
                        ],
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      onTap: () {
                        BackendAdapter.instance
                            .collection('adminnotifications')
                            .doc(doc.id)
                            .update({'isRead': true}).then((_) => _reload());
                      },
                    ),
                  );
                },
              );
            },
          ),
        );
      }),
    );
  }

  Widget _buildMenu(String userId) => PopupMenuButton(
        itemBuilder: (context) => [
          PopupMenuItem(
              child: const Text('تحديد الكل كمقروء'),
              onTap: () => _bulkAction(userId, 'mark')),
          PopupMenuItem(
              child:
                  const Text('مسح الكل', style: TextStyle(color: Colors.red)),
              onTap: () => _bulkAction(userId, 'delete')),
        ],
      );

  void _bulkAction(String userId, String type) async {
    final snap =
        await BackendAdapter.instance.collection('adminnotifications').get();
    for (var doc in snap.docs) {
      final data = doc.data();
      final target = (data['target'] ?? '').toString().toLowerCase();
      final isMyNotif = target == 'all' ||
          target == 'drivers' ||
          (target == 'user' && data['userId']?.toString() == userId);
      if (isMyNotif) {
        if (type == 'mark') {
          BackendAdapter.instance
              .collection('adminnotifications')
              .doc(doc.id)
              .update({'isRead': true});
        } else {
          BackendAdapter.instance
              .collection('adminnotifications')
              .doc(doc.id)
              .delete();
        }
      }
    }
    Future.delayed(const Duration(milliseconds: 500), _reload);
  }
}
