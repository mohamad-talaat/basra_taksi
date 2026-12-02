import 'package:basra_taksi/utils/ui/image_error_handler.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/widgets/theme_mode_tile.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class DriverDrawer extends StatelessWidget {
  final AuthController authController = Get.find<AuthController>();
  final DriverController driverController = Get.find<DriverController>();

  DriverDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadiusDirectional.only(
        topStart: Radius.circular(20),
        bottomStart: Radius.circular(20),
      ),
      child: Drawer(
        elevation: 6,
        child: Column(
          children: [
            _buildHeader(context),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 8),
                children: [
                  _buildDrawerItem(context, Icons.person,
                    'الملف الشخصي',
                    AppRoutes.DRIVER_PROFILE,
                  ),
                  _buildDrawerItem(context, Icons.account_balance_wallet,
                    'المحفظة',
                    AppRoutes.DRIVER_WALLET,
                  ),
                  _buildDrawerItem(context, Icons.history,
                    'تاريخ الرحلات',
                    AppRoutes.DRIVER_TRIP_HISTORY,
                  ),
                  _buildDrawerItem(context, Icons.star_rounded,
                    'تقييماتي',
                    AppRoutes.DRIVER_RATINGS,
                  ),
                  _buildStickerItem(context),
                  const Divider(height: 24, thickness: 0.6),
                  _buildDrawerItem(context, Icons.notifications,
                    'الإشعارات',
                    AppRoutes.DRIVER_NOTIFICATIONS,
                  ),
                  _buildDrawerItem(context, Icons.settings,
                    'الإعدادات',
                    AppRoutes.DRIVER_SETTINGS,
                  ),
                  const ThemeModeTile(),
                  const Divider(height: 24, thickness: 0.6),
                  ListTile(
                      leading: const Icon(Icons.chat_bubble_outline,
                          color: AppColors.brandDark, size: 26),
                      title: const Text(
                        'الدعم الفني',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      trailing: Icon(Icons.arrow_forward_ios,
                          size: 16, color: context.palette.textSecondary),
                      onTap: () async {
                        Get.back();
                        final whatsappUrl =
                            Uri.parse("https://wa.me/9647712998898");
                        if (await canLaunchUrl(whatsappUrl)) {
                          await launchUrl(whatsappUrl,
                              mode: LaunchMode.externalApplication);
                        } else {
                          Get.snackbar("خطاء", "لا يمكن فتح WhatsApp");
                        }
                      }),
                  ListTile(
                    leading: const Icon(
                      Icons.share,
                      color: AppColors.brandDark,
                    ),
                    title: const Text(
                      'مشاركة التطبيق',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    trailing: const Icon(
                      Icons.arrow_forward_ios,
                      size: 16,
                      color: AppColors.brandDark,
                    ),
                    onTap: () async {
                      const appLink = 'https://taxi-albasra.com/';
                      await Share.share(
                        '🚖 جرّب تطبيق تكسي البصرة! حمّله من هنا:\n$appLink',
                        subject: 'تطبيق Basra Taksi',
                      );
                      Get.back();
                    },
                  ),
                  const Divider(height: 24, thickness: 0.6),
                  ListTile(
                    leading: const Icon(Icons.logout, color: Colors.red),
                    title: const Text(
                      'تسجيل الخروج',
                      style: TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    trailing: const Icon(Icons.arrow_forward_ios,
                        size: 16, color: Colors.red),
                    onTap: () {
                      Get.back();
                      Future.delayed(const Duration(milliseconds: 300), () {
                        _showLogoutDialog();
                      });
                    },
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    leading:
                        const Icon(Icons.delete_forever, color: Colors.red),
                    title: const Text(
                      'حذف الحساب',
                      style: TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    trailing: const Icon(Icons.arrow_forward_ios,
                        size: 16, color: Colors.red),
                    onTap: () {
                      Get.back();
                      Future.delayed(const Duration(milliseconds: 300), () {
                        authController.showDeleteAccountDialog(
                            userType: 'driver');
                      });
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, AppColors.primaryDark],
          begin: AlignmentDirectional.topEnd,
          end: AlignmentDirectional.bottomStart,
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 10,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          top: MediaQuery.of(context).padding.top + 5,
          bottom: 16,
          start: 16,
          end: 16,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Obx(() {
              return Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.brand, width: 2),
                ),
                child: ImageErrorHandler.buildUserImage(
                  imageUrl: authController.currentUser.value?.profileImage,
                  size: 72,
                  isDriver: true,
                ),
              );
            }),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Obx(() => Text(
                        authController.currentUser.value?.name ?? 'السائق',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )),
                  const SizedBox(height: 6),
                  Obx(() => Text(
                        authController.currentUser.value?.email ?? '',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 14,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )),
                  const SizedBox(height: 8),
                  Obx(() => _buildStatusChip(driverController.isOnline.value)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusChip(bool isOnline) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: (isOnline ? AppColors.success : AppColors.brand)
              .withValues(alpha: 0.7),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isOnline ? AppColors.success : AppColors.brand,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            isOnline ? 'متصل' : 'غير متصل',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStickerItem(BuildContext context) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: context.isDarkTheme
              ? context.tintOf(Colors.green)
              : Colors.green.shade100,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(Icons.sell, color: context.accentOf(Colors.green), size: 22),
      ),
      title: const Text('🎯 برنامج الملصق — صفر عمولة',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
      subtitle: const Text('ضع الملصق واحصل على إعفاء من العمولة',
          style: TextStyle(fontSize: 11, color: Colors.green)),
      trailing: Icon(Icons.arrow_forward_ios, size: 16, color: context.palette.textSecondary),
      onTap: () {
        Get.back();
        Get.toNamed(AppRoutes.DRIVER_STICKER);
      },
    );
  }

  Widget _buildDrawerItem(BuildContext context, IconData icon, String title, String? route,
      {bool todo = false, VoidCallback? onTap}) {
    return ListTile(
      leading: Icon(icon, color: AppColors.brandDark, size: 26),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
      ),
      trailing:
          Icon(Icons.arrow_forward_ios, size: 16, color: context.palette.textSecondary),
      onTap: onTap ??
          () {
            Get.back();
            if (route != null) {
              Get.toNamed(route);
            } else if (todo) {}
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
