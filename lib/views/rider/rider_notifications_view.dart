import 'dart:async';
import 'package:basra_taksi/widgets/state_views.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/services/backend_adapter.dart';
import 'package:basra_taksi/services/notification/notification_service.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/services/socket_location_service.dart';
import 'package:timeago/timeago.dart' as timeago;
import 'package:basra_taksi/core/theme/app_colors.dart';

class RiderNotificationsView extends StatefulWidget {
  const RiderNotificationsView({super.key});

  @override
  State<RiderNotificationsView> createState() => _RiderNotificationsViewState();
}

class _RiderNotificationsViewState extends State<RiderNotificationsView> {
  final notificationService = NotificationService.to;
  final authController = Get.find<AuthController>();

  Future<List<QueryDocumentSnapshot>>? _notifFuture;
  Timer? _refreshTimer;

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
          target == 'riders' ||
          (target == 'user' && data['userId']?.toString() == userId);
    }).toList();
    docs.sort((a, b) {
      final ta = (a.data()['createdAt'] ?? a.data()['timestamp']) as Timestamp?;
      final tb = (b.data()['createdAt'] ?? b.data()['timestamp']) as Timestamp?;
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
      return Scaffold(
        appBar: AppBar(title: const Text('الإشعارات'),),
        body: const Center(child: Text('يرجى تسجيل الدخول')),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('الإشعارات'),
        centerTitle: true,
        actions: [
          PopupMenuButton(
            icon: const Icon(Icons.more_vert),
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'mark_all',
                child: const Row(children: [
                  Icon(Icons.done_all, size: 20),
                  SizedBox(width: 8),
                  Text('تعليم الكل كمقروء'),
                ]),
                onTap: () => _markAllAsRead(userId),
              ),
              PopupMenuItem(
                value: 'clear_all',
                child: const Row(children: [
                  Icon(Icons.clear_all, size: 20, color: Colors.red),
                  SizedBox(width: 8),
                  Text('مسح الكل', style: TextStyle(color: Colors.red)),
                ]),
                onTap: () => _clearAll(userId),
              ),
            ],
          ),
        ],
      ),
      body: Obx(() {
        if (!notificationService.notifEnabled.value) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.notifications_off,
                    size: 80, color: context.palette.textDisabled),
                const SizedBox(height: 16),
                const Text('الإشعارات متوقفة 🔕',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),
                const SizedBox(height: 8),
                Text('قم بتفعيل الإشعارات من الإعدادات',
                    style: TextStyle(color: context.palette.textSecondary)),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: () => Get.toNamed(AppRoutes.RIDER_SETTINGS),
                  icon: const Icon(Icons.settings),
                  label: const Text('الذهاب للإعدادات'),
                ),
              ],
            ),
          );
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
                      const Text('لا توجد إشعارات',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w500)),
                      const SizedBox(height: 8),
                      Text('ستظهر إشعاراتك هنا',
                          style: TextStyle(color: context.palette.textSecondary)),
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
                  return _NotificationTile(
                    notifId: doc.id,
                    data: doc.data(),
                    userId: userId,
                    onRead: _reload,
                  );
                },
              );
            },
          ),
        );
      }),
    );
  }

  void _markAllAsRead(String userId) {
    BackendAdapter.instance.collection('adminnotifications').get().then((snap) {
      for (final doc in snap.docs) {
        final data = doc.data();
        final target = (data['target'] ?? '').toString().toLowerCase();
        final isMyNotif = target == 'all' ||
            target == 'riders' ||
            (target == 'user' && data['userId']?.toString() == userId);
        if (isMyNotif && data['isRead'] != true) {
          BackendAdapter.instance
              .collection('adminnotifications')
              .doc(doc.id)
              .update({'isRead': true});
        }
      }
      Future.delayed(const Duration(milliseconds: 500), _reload);
    });
  }

  void _clearAll(String userId) {
    Get.dialog(AlertDialog(
      title: const Text('مسح جميع الإشعارات'),
      content: const Text('هل أنت متأكد من مسح جميع الإشعارات؟'),
      actions: [
        TextButton(onPressed: () => Get.back(), child: const Text('إلغاء')),
        ElevatedButton(
          onPressed: () {
            BackendAdapter.instance
                .collection('adminnotifications')
                .get()
                .then((snap) {
              for (final doc in snap.docs) {
                final data = doc.data();
                final target = (data['target'] ?? '').toString().toLowerCase();
                final isMyNotif = target == 'all' ||
                    target == 'riders' ||
                    (target == 'user' && data['userId']?.toString() == userId);
                if (isMyNotif) {
                  BackendAdapter.instance
                      .collection('adminnotifications')
                      .doc(doc.id)
                      .delete();
                }
              }
              Future.delayed(const Duration(milliseconds: 500), _reload);
            });
            Get.back();
          },
          style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
          child: const Text('مسح'),
        ),
      ],
    ));
  }
}

class _NotificationTile extends StatelessWidget {
  final String notifId;
  final Map<String, dynamic> data;
  final String userId;
  final VoidCallback? onRead;

  const _NotificationTile({
    required this.notifId,
    required this.data,
    required this.userId,
    this.onRead,
  });

  @override
  Widget build(BuildContext context) {
    final type = data['type'] ?? 'general';
    final isRead = data['isRead'] ?? false;
    final Timestamp? timestamp =
        (data['createdAt'] ?? data['timestamp']) as Timestamp?;

    final icon = _getIcon(type);
    final color = _getColor(type);

    return Container(
      color: isRead ? null : Colors.blue.withOpacity(0.05),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withOpacity(0.15),
          child: Icon(icon, color: color, size: 24),
        ),
        title: Row(children: [
          Expanded(
            child: Text(data['title'] ?? 'إشعار',
                style: TextStyle(
                    fontWeight: isRead ? FontWeight.w500 : FontWeight.bold)),
          ),
          if (!isRead)
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                  color: Colors.blue, shape: BoxShape.circle),
            ),
        ]),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            Text(data['body'] ?? ''),
            const SizedBox(height: 4),
            Text(
              timestamp != null
                  ? timeago.format(timestamp.toDate(), locale: 'ar')
                  : 'توقيت غير محدد',
              style: TextStyle(fontSize: 12, color: context.palette.textSecondary),
            ),
          ],
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        onTap: () => _handleTap(context),
      ),
    );
  }

  IconData _getIcon(String type) {
    switch (type) {
      case 'trip':
      case 'trip_accepted':
      case 'driver_arrived':
        return Icons.local_taxi;
      case 'trip_complete':
        return Icons.check_circle;
      case 'promo':
        return Icons.local_offer;
      case 'wallet':
      case 'payment':
        return Icons.account_balance_wallet;
      case 'chat':
        return Icons.chat_bubble;
      default:
        return Icons.campaign;
    }
  }

  Color _getColor(String type) {
    switch (type) {
      case 'trip':
      case 'trip_accepted':
        return Colors.blue;
      case 'trip_complete':
        return Colors.green;
      case 'promo':
        return Colors.orange;
      case 'wallet':
      case 'payment':
        return Colors.purple;
      case 'chat':
        return Colors.teal;
      case 'driver_arrived':
        return Colors.amber;
      default:
        return Colors.redAccent;
    }
  }

  void _handleTap(BuildContext context) {
    BackendAdapter.instance
        .collection('adminnotifications')
        .doc(notifId)
        .update({'isRead': true})
        .then((_) => onRead?.call())
        .catchError((e) {  false;});
  }
}
