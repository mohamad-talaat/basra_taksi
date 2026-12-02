import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/services/notification/notification_service.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class RiderSettingsView extends StatefulWidget {
  const RiderSettingsView({super.key});

  @override
  State<RiderSettingsView> createState() => _RiderSettingsViewState();
}

class _RiderSettingsViewState extends State<RiderSettingsView> {
  final notificationService = NotificationService.to;
  final authController = Get.find<AuthController>();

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
                        color: Colors.blue[700]),
                    title: const Text('تفعيل الإشعارات'),
                    subtitle: const Text('استقبال جميع الإشعارات'),
                    value: notificationService.notifEnabled.value,
                    onChanged: (v) =>
                        notificationService.updateSettings(notif: v),
                  )),
              Obx(() => SwitchListTile(
                    secondary: Icon(Icons.volume_up, color: Colors.blue[700]),
                    title: const Text('الصوت'),
                    subtitle: const Text('تشغيل صوت الإشعارات'),
                    value: notificationService.soundEnabled.value,
                    onChanged: notificationService.notifEnabled.value
                        ? (v) => notificationService.updateSettings(sound: v)
                        : null,
                  )),
              Obx(() => SwitchListTile(
                    secondary: Icon(Icons.vibration, color: Colors.blue[700]),
                    title: const Text('الاهتزاز'),
                    subtitle: const Text('اهتزاز عند وصول إشعار'),
                    value: notificationService.vibEnabled.value,
                    onChanged: notificationService.notifEnabled.value
                        ? (v) => notificationService.updateSettings(vib: v)
                        : null,
                  )),
            ],
          ),
          _buildSection(
            'الدعم والمساعدة',
            [
              ListTile(
                leading: Icon(Icons.help_outline, color: Colors.blue[700]),
                title: const Text('مركز المساعدة'),
                subtitle: const Text('الأسئلة الشائعة والدعم'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Get.toNamed('/rider-help'),
              ),
            ],
          ),
          _buildSection(
            'معلومات التطبيق',
            [
              ListTile(
                leading: Icon(Icons.info_outline, color: Colors.blue[700]),
                title: const Text('عن التطبيق'),
                trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                onTap: () => Get.toNamed('/rider-about'),
              ),
              ListTile(
                leading: Icon(Icons.verified, color: context.palette.textSecondary),
                title: const Text('الإصدار'),
                subtitle: const Text('1.0.0'),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton.icon(
              onPressed: () =>
                  authController.showDeleteAccountDialog(userType: 'rider'),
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
}
