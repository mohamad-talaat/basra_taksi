import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import '../../services/notification/notification_service.dart';
import '../../services/notification/notification_fix_dialog.dart';

class NotificationDebugScreen extends StatefulWidget {
  const NotificationDebugScreen({super.key});

  @override
  State<NotificationDebugScreen> createState() =>
      _NotificationDebugScreenState();
}

class _NotificationDebugScreenState extends State<NotificationDebugScreen> {
  Map<String, dynamic>? debugInfo;
  Map<String, bool>? launchDiagnostics;
  bool isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadDebugInfo();
    _loadLaunchDiagnostics();
  }

  Future<void> _loadLaunchDiagnostics() async {
    final result = await SmartNotificationFix.diagnose();
    if (mounted) setState(() => launchDiagnostics = result);
  }

  Future<void> _loadDebugInfo() async {
    setState(() => isLoading = true);
    try {
      final info = await NotificationService.to.debugNotificationStatus();
      setState(() {
        debugInfo = info;
        isLoading = false;
      });
    } catch (e) {
      setState(() => isLoading = false);
      Get.snackbar('خطأ', 'فشل تحميل معلومات Debug: $e');
    }
  }

  Future<void> _forceRefresh() async {
    Get.dialog(
      const Center(child: CircularProgressIndicator()),
      barrierDismissible: false,
    );

    final success = await NotificationService.to.forceRefreshToken();
    Get.back();

    if (success) {
      Get.snackbar(
        '✅ نجح',
        'تم تحديث FCM Token بنجاح',
        backgroundColor: Colors.green,
        colorText: Colors.white,
      );
      await _loadDebugInfo();
    } else {
      Get.snackbar(
        '❌ فشل',
        'فشل تحديث FCM Token',
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('🛠️ Notification Debug'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () { _loadDebugInfo(); _loadLaunchDiagnostics(); },
          ),
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : debugInfo == null
              ? const Center(child: Text('لا توجد بيانات'))
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildInfoCard(
                        'حالة FCM Token',
                        Icons.vpn_key,
                        [
                          _buildInfoRow(
                              'Token موجود', debugInfo!['hasToken'] ?? false),
                          _buildInfoRow(
                              'FCM Token', debugInfo!['fcmToken'] ?? 'NULL'),
                          _buildInfoRow('Token محفوظ محلياً',
                              debugInfo!['savedToken'] ?? 'NULL'),
                          _buildInfoRow('Token متطابق',
                              debugInfo!['tokenMatch'] ?? false),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _buildInfoCard(
                        'حالة Firestore',
                        Icons.cloud,
                        [
                          _buildInfoRow(
                              'User ID', debugInfo!['userId'] ?? 'NULL'),
                          _buildInfoRow('Token في Firestore',
                              debugInfo!['firestoreToken'] ?? 'NULL'),
                          _buildInfoRow('تطابق Firestore',
                              debugInfo!['firestoreTokenMatch'] ?? false),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _buildInfoCard(
                        'الأذونات',
                        Icons.notifications,
                        [
                          _buildInfoRow('الإشعارات مفعّلة',
                              debugInfo!['notificationsEnabled'] ?? false),
                          _buildInfoRow('حالة التصريح',
                              debugInfo!['authorizationStatus'] ?? 'unknown'),
                        ],
                      ),
                      const SizedBox(height: 16),
                      // Auto-launch has THREE independent requirements (notifications, full-screen-intent, battery) - shown separately so support can see exactly which one is missing.
                      _buildInfoCard(
                        'فتح التطبيق تلقائياً عند وصول رحلة',
                        Icons.launch,
                        launchDiagnostics == null
                            ? [
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 8),
                                  child: Center(
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2)),
                                ),
                              ]
                            : [
                                _buildInfoRow('صلاحية الإشعارات',
                                    launchDiagnostics!['notifications']!),
                                _buildInfoRow(
                                    'صلاحية الفتح التلقائي (Android 14+)',
                                    launchDiagnostics!['fullScreenIntent']!),
                                _buildInfoRow(
                                    'استثناء توفير الطاقة (Battery)',
                                    launchDiagnostics!['batteryUnrestricted']!),
                              ],
                      ),
                      if (launchDiagnostics != null &&
                          launchDiagnostics!.values.any((v) => !v))
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: () async {
                                await SmartNotificationFix.showIfNeeded(
                                    isDriver: true, force: true);
                                await _loadLaunchDiagnostics();
                              },
                              icon: const Icon(Icons.build_circle_outlined),
                              label: const Text('إصلاح الأذونات الناقصة الآن'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.deepPurple,
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(height: 24),
                      if (debugInfo!.containsKey('error'))
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.red.shade100,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.error, color: Colors.red),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  debugInfo!['error'],
                                  style: const TextStyle(color: Colors.red),
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _forceRefresh,
                          icon: const Icon(Icons.refresh),
                          label: const Text('🔄 تحديث Token إجباري'),
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final token = debugInfo!['fcmToken'];
                            if (token != null && token != 'NULL') {
                              await Clipboard.setData(
                                  ClipboardData(text: token));
                              Get.snackbar('✅ تم', 'تم نسخ Token');
                            }
                          },
                          icon: const Icon(Icons.copy),
                          label: const Text('📋 نسخ FCM Token'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      const Divider(),
                      const SizedBox(height: 16),
                      const Text(
                        '💡 نصائح لحل المشاكل:',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _buildTipCard(
                        '1. Token NULL',
                        'تأكد من الاتصال بالإنترنت وأعد تشغيل التطبيق',
                      ),
                      _buildTipCard(
                        '2. Token غير متطابق',
                        'اضغط على "تحديث Token إجباري"',
                      ),
                      _buildTipCard(
                        '3. الإشعارات معطلة',
                        'افتح إعدادات التطبيق وفعّل الإشعارات',
                      ),
                      _buildTipCard(
                        '4. أجهزة Honor/Realme',
                        'فعّل AutoStart وعطّل Battery Optimization',
                      ),
                      _buildTipCard(
                        '5. الإشعار وصل لكن التطبيق ما اتفتحش لوحده',
                        'لو الشاشة كانت مفتوحة (مش مقفولة) وقت وصول الطلب، '
                        'أندرويد بيوريك إشعار عادي فوق بس من غير ما يفتح '
                        'التطبيق تلقائي — ده سلوك طبيعي من النظام نفسه، مش '
                        'مشكلة في التطبيق. الفتح التلقائي بيحصل بس لما الشاشة '
                        'تكون مقفولة أو التطبيق في الخلفية.',
                      ),
                    ],
                  ),
                ),
    );
  }

  Widget _buildInfoCard(String title, IconData icon, List<Widget> children) {
    return Card(
      elevation: 2,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: Theme.of(context).primaryColor),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const Divider(),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, dynamic value) {
    Color valueColor = Colors.black87;
    IconData? icon;

    if (value is bool) {
      valueColor = value ? Colors.green : Colors.red;
      icon = value ? Icons.check_circle : Icons.cancel;
    } else if (value == 'NULL' || value == null) {
      valueColor = Colors.orange;
      icon = Icons.warning;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: 8),
          if (icon != null) Icon(icon, size: 16, color: valueColor),
          if (icon != null) const SizedBox(width: 4),
          Expanded(
            flex: 3,
            child: Text(
              value.toString(),
              style: TextStyle(color: valueColor),
              overflow: TextOverflow.ellipsis,
              maxLines: 2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTipCard(String title, String description) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: const Icon(Icons.lightbulb_outline, color: Colors.amber),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(description),
        dense: true,
      ),
    );
  }
}
