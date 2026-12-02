import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/notification/notification_debug_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/services/notification/notification_service.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class DriverSettingsView extends StatefulWidget {
  const DriverSettingsView({super.key});

  @override
  State<DriverSettingsView> createState() => _DriverSettingsViewState();
}

class _DriverSettingsViewState extends State<DriverSettingsView> {
  final notificationService = NotificationService.to;
  final authController = Get.find<AuthController>();
  final driverController = Get.find<DriverController>();

  bool navigationVoice = true;
  String navigationApp = 'خرائط جوجل';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الإعدادات'),
      ),
      body: ListView(
        padding: EdgeInsets.only(
            bottom: MediaQuery.viewPaddingOf(context).bottom + 16),
        children: [
          _buildSection(
            'الإشعارات',
            [
              Obx(() => SwitchListTile(
                    secondary: Icon(Icons.notifications_active,
                        color: Colors.orange[700]),
                    title: const Text('تفعيل الإشعارات'),
                    subtitle: const Text('استقبال طلبات الرحلات'),
                    value: notificationService.notifEnabled.value,
                    onChanged: (v) =>
                        notificationService.updateSettings(notif: v),
                  )),
              Obx(() => SwitchListTile(
                    secondary: Icon(Icons.volume_up, color: Colors.orange[700]),
                    title: const Text('الصوت'),
                    subtitle: const Text('تشغيل صوت الإشعارات'),
                    value: notificationService.soundEnabled.value,
                    onChanged: notificationService.notifEnabled.value
                        ? (v) => notificationService.updateSettings(sound: v)
                        : null,
                  )),
              Obx(() => SwitchListTile(
                    secondary: Icon(Icons.vibration, color: Colors.orange[700]),
                    title: const Text('الاهتزاز'),
                    subtitle: const Text('اهتزاز عند طلب جديد'),
                    value: notificationService.vibEnabled.value,
                    onChanged: notificationService.notifEnabled.value
                        ? (v) => notificationService.updateSettings(vib: v)
                        : null,
                  )),
            ],
          ),
          _buildSection(
            'الحساب والمركبة',
            [
              ListTile(
                leading: Icon(Icons.person, color: Colors.orange[700]),
                title: const Text('الملف الشخصي'),
                subtitle: Text(authController.currentUser.value?.name ?? ''),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Get.toNamed('/driver-profile'),
              ),
            ],
          ),
          _buildSection(
            'الدعم والمساعدة',
            [
              ListTile(
                leading: Icon(Icons.help_outline, color: Colors.orange[700]),
                title: const Text('مركز المساعدة'),
                subtitle: const Text('الأسئلة الشائعة والدعم'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Get.toNamed('/driver-help'),
              ),
              ListTile(
                leading:
                    Icon(Icons.chat_bubble_outline, color: Colors.orange[700]),
                title: const Text('الدعم الفني'),
                subtitle: const Text('تواصل مع فريق الدعم'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () async {
                  Get.back();
                  final whatsappUrl = Uri.parse("https://wa.me/9647712998898");
                  if (await canLaunchUrl(whatsappUrl)) {
                    await launchUrl(whatsappUrl,
                        mode: LaunchMode.externalApplication);
                  } else {
                    Get.snackbar("خطأ", "لا يمكن فتح WhatsApp");
                  }
                },
              ),
            ],
          ),
          _buildSection(
            'معلومات التطبيق',
            [
              ListTile(
                leading: Icon(Icons.info_outline, color: Colors.orange[700]),
                title: const Text('عن التطبيق'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Get.toNamed('/driver-about'),
              ),
              ListTile(
                leading: Icon(Icons.verified, color: context.palette.textSecondary),
                title: const Text('الإصدار'),
                subtitle: const Text('1.0.0 - نسخة السائقين'),
              ),
            ],
          ),
          if (kDebugMode)
            ElevatedButton(
              onPressed: () async {
                final status =
                    await NotificationService.to.debugNotificationStatus();
                Get.snackbar(
                  'حالة الإشعارات',
                  status.toString(),
                  duration: const Duration(seconds: 10),
                );
                logger.d('📊 Status: $status');
              },
              child: const Text('فحص الإشعارات'),
            ),
          const SizedBox(height: 24),
          if (kDebugMode)
            ListTile(
              leading: const Icon(Icons.bug_report),
              title: const Text('🛠️ Notification Debug'),
              onTap: () => Get.to(const NotificationDebugScreen()),
            ),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              onPressed: () =>
                  authController.showDeleteAccountDialog(userType: 'driver'),
              icon: const Icon(Icons.delete_forever, color: Colors.red),
              label: const Text('حذف الحساب',
                  style: TextStyle(
                      color: Colors.red, fontWeight: FontWeight.bold)),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Colors.red),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          const SizedBox(height: 32),
          if (kDebugMode)
            _buildSection(
              '🧰 Developer Tools',
              [
                ListTile(
                  leading: const Icon(Icons.bug_report, color: Colors.purple),
                  title: const Text('📡 Notification Debug'),
                  subtitle: const Text('اختبار الإشعارات'),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () {
                    Get.to(() => const NotificationDebugScreen());
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.science, color: Colors.deepPurple),
                  title: const Text('🧪 اختبار الرحلات'),
                  subtitle: const Text('اختبار كامل للرحلات'),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () {
                    Get.toNamed('/dev/trip-test-runner');
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.settings_input_antenna,
                      color: Colors.orange),
                  title: const Text('⚙️ Backend Control'),
                  subtitle: const Text('إدارة VPS + Socket'),
                  trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  onTap: () {
                    Get.toNamed('/dev/backend-control');
                  },
                ),
              ],
            ),
          const SizedBox(height: 32),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildSection(String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: context.palette.textSecondary,
            ),
          ),
        ),
        ...children,
        const Divider(height: 24, thickness: 6),
      ],
    );
  }

  Widget _buildDisabledTile(String title, IconData icon) {
    return ListTile(
      leading: Icon(icon, color: context.palette.textDisabled),
      title: Text(title, style: TextStyle(color: context.palette.textDisabled)),
      trailing: Chip(
        label: const Text('قريباً', style: TextStyle(fontSize: 10)),
        backgroundColor: context.palette.border,
        padding: EdgeInsets.zero,
      ),
      enabled: false,
    );
  }

  void _showNavigationAppDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('اختر تطبيق الملاحة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RadioListTile<String>(
              title: const Text('خرائط جوجل'),
              value: 'خرائط جوجل',
              groupValue: navigationApp,
              onChanged: (v) {
                setState(() => navigationApp = v!);
                Navigator.pop(context);
              },
            ),
            RadioListTile<String>(
              title: const Text('Waze'),
              value: 'Waze',
              groupValue: navigationApp,
              onChanged: (v) {
                setState(() => navigationApp = v!);
                Navigator.pop(context);
              },
            ),
          ],
        ),
      ),
    );
  }
}
