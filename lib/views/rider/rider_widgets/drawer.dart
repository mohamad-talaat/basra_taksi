import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/widgets/theme_mode_tile.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class _DrawerHeader extends StatelessWidget {
  final AuthController authController;

  const _DrawerHeader({required this.authController});

  @override
  Widget build(BuildContext context) {
    final user = authController.currentUser.value;
    return Container(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                user?.name ?? 'مستخدم',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                user?.phone ?? '',
                style: TextStyle(color: context.palette.textSecondary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class RiderDrawer extends StatelessWidget {
  final AuthController authController;
  const RiderDrawer({super.key, required this.authController});

  void _closeDrawer(BuildContext context) {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            _DrawerHeader(authController: authController),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  _buildDrawerItem(
                    context: context,
                    icon: Icons.person_outline,
                    title: 'الملف الشخصي',
                    onTap: () {
                      _closeDrawer(context);
                      Get.toNamed(AppRoutes.RIDER_PROFILE);
                    },
                  ),
                  _buildDrawerItem(
                    context: context,
                    icon: Icons.history,
                    title: 'تاريخ الرحلات',
                    onTap: () {
                      _closeDrawer(context);
                      Get.toNamed(AppRoutes.RIDER_TRIP_HISTORY);
                    },
                  ),
                  _buildDrawerItem(
                    context: context,
                    icon: Icons.account_balance_wallet_outlined,
                    title: 'المحفظة',
                    onTap: () {
                      _closeDrawer(context);
                      Get.toNamed(AppRoutes.RIDER_WALLET);
                    },
                  ),
                  _buildDrawerItem(
                    context: context,
                    icon: Icons.star_outline_rounded,
                    title: 'تقييماتي',
                    onTap: () {
                      _closeDrawer(context);
                      Get.toNamed(AppRoutes.RIDER_RATINGS);
                    },
                  ),
                  _buildDrawerItem(
                    context: context,
                    icon: Icons.notifications_outlined,
                    title: 'الإشعارات',
                    onTap: () {
                      _closeDrawer(context);
                      Get.toNamed(AppRoutes.RIDER_NOTIFICATIONS);
                    },
                  ),
                  const Divider(height: 32),
                  const ThemeModeTile(),
                  const SizedBox(height: 4),
                  _buildDrawerItem(
                    context: context,
                    icon: Icons.settings_outlined,
                    title: 'الإعدادات',
                    onTap: () {
                      _closeDrawer(context);
                      Get.toNamed(AppRoutes.RIDER_SETTINGS);
                    },
                  ),
                  _buildDrawerItem(
                    context: context,
                    icon: Icons.chat_bubble_outline,
                    title: 'الدعم الفني',
                    onTap: () async {
                      _closeDrawer(context);
                      final whatsappUrl =
                          Uri.parse("https://wa.me/9647712998898");
                      if (await canLaunchUrl(whatsappUrl)) {
                        await launchUrl(whatsappUrl,
                            mode: LaunchMode.externalApplication);
                      } else {
                        Get.snackbar("خطأ", "لا يمكن فتح WhatsApp");
                      }
                    },
                  ),
                  _buildDrawerItem(
                    context: context,
                    icon: Icons.info_outline,
                    title: 'عن التطبيق',
                    onTap: () {
                      _closeDrawer(context);
                      Get.toNamed(AppRoutes.RIDER_ABOUT);
                    },
                  ),
                ],
              ),
            ),
            const Divider(height: 24, thickness: 0.6),
            ListTile(
              leading: Icon(
                Icons.share,
                color: context.palette.textSecondary,
              ),
              title: const Text(
                'مشاركة التطبيق',
                style: TextStyle(
                  fontWeight: FontWeight.w500,
                  fontSize: 15,
                ),
              ),
              trailing: Icon(
                Icons.arrow_forward_ios,
                size: 16,
                color: context.palette.textSecondary,
              ),
              onTap: () async {
                _closeDrawer(context);
                const appLink = 'https://taxi-albasra.com/';
                await Share.share(
                  '🚖 جرّب تطبيق تكسي البصرة! حمّله من هنا:\n$appLink',
                  subject: 'تطبيق Basra Taksi',
                );
              },
            ),
            _LogoutTile(authController: authController),
            const SizedBox(height: 8),
            _DeleteAccountTile(authController: authController),
          ],
        ),
      ),
    );
  }
}

class _LogoutTile extends StatelessWidget {
  final AuthController authController;

  const _LogoutTile({required this.authController});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.logout, color: Colors.red),
      title: const Text(
        'تسجيل الخروج',
        style: TextStyle(
          fontWeight: FontWeight.w500,
          fontSize: 15,
          color: Colors.red,
        ),
      ),
      onTap: () {
        Navigator.of(context).pop();
        Future.delayed(const Duration(milliseconds: 300), () {
          _showLogoutDialog();
        });
      },
    );
  }

  void _showLogoutDialog() {
    Get.dialog(
      AlertDialog(
        title: const Text('تسجيل الخروج'),
        content: const Text('هل أنت متأكد من تسجيل الخروج؟'),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () {
              Get.back();
              authController.signOut();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('تسجيل الخروج'),
          ),
        ],
      ),
    );
  }
}

class _DeleteAccountTile extends StatelessWidget {
  final AuthController authController;

  const _DeleteAccountTile({required this.authController});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.delete_forever, color: Colors.red),
      title: const Text(
        'حذف الحساب',
        style: TextStyle(
          fontWeight: FontWeight.w500,
          fontSize: 15,
          color: Colors.red,
        ),
      ),
      onTap: () {
        Navigator.of(context).pop();
        Future.delayed(const Duration(milliseconds: 300), () {
          authController.showDeleteAccountDialog(userType: 'rider');
        });
      },
    );
  }
}

class _buildDrawerItem extends StatelessWidget {
  final BuildContext context;
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  const _buildDrawerItem({
    required this.context,
    required this.icon,
    required this.title,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: context.palette.textSecondary),
      title: Text(
        title,
        style: const TextStyle(
          fontWeight: FontWeight.w500,
          fontSize: 15,
        ),
      ),
      onTap: onTap,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
      ),
    );
  }
}
