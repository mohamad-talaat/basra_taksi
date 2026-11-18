import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/utils/app_upgrade_wrapper.dart';
import 'package:basra_taksi/views/rider_type/rider_type_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class UserTypeSelectionView extends StatelessWidget {
  UserTypeSelectionView({super.key});

  final AuthController authController = Get.isRegistered<AuthController>()
      ? Get.find<AuthController>()
      : Get.put(AuthController(), permanent: true);

  final RxBool showWelcomeBanner = true.obs;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AppUpgradeWrapper(
      child: Scaffold(
        backgroundColor: p.background,
        body: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isDark
                  ? [p.background, p.surface]
                  : [const Color(0xFFFFF3D1), AppColors.canvasLight, AppColors.canvasLight],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: Column(
                children: [
                  const SizedBox(height: 20),
                  Obx(() => showWelcomeBanner.value
                      ? _buildWelcomeBanner()
                      : const SizedBox.shrink()),
                  const SizedBox(height: 20),
                  _buildHeader(context),
                  const Spacer(),
                  _buildUserOptions(context),
                  const Spacer(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final p = context.palette;
    return Column(
      children: [
        Container(
          width: 124,
          height: 124,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.surface,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.brand, width: 2),
            boxShadow: [
              BoxShadow(
                color: AppColors.brand.withValues(alpha: 0.3),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Image.asset(
            "assets/images/t.png",
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const Icon(
                Icons.local_taxi,
                size: 48,
                color: AppColors.brand),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'تكسي البصرة',
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            color: p.textPrimary,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'مرحبا بك 👋\nاختر وسيلة الدخول للبدء',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 16,
            color: p.textSecondary,
            fontWeight: FontWeight.w500,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  Widget _buildWelcomeBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.brandSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.brand.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: AppColors.brandDark, size: 24),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'متاح الآن تسجيل الدخول عبر الجيميل فقط',
              style: TextStyle(
                color: AppColors.primary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => showWelcomeBanner.value = false,
            child: const SizedBox(
              width: 40,
              height: 40,
              child: Icon(Icons.close, color: AppColors.brandDark, size: 20),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUserOptions(BuildContext context) {
    final p = context.palette;
    return Column(
      children: [
        _buildSocialButton(
          label: 'تسجيل الدخول باستخدام Google',
          color: p.surface,
          textColor: p.textPrimary,
          borderColor: p.border,
          icon: Icons.g_mobiledata,
          iconColor: Colors.red,
          isLoading: authController.isLoading.value,
          onTap: () => _showUserTypeDialog('google'),
        ),
        const SizedBox(height: 16),
        _buildSocialButton(
          label: 'تسجيل الدخول باستخدام Apple',
          color: p.surface,
          textColor: p.textPrimary,
          borderColor: p.border,
          icon: Icons.apple,
          iconColor: p.textPrimary,
          onTap: () => _showUserTypeDialog('apple'),
        ),
        const SizedBox(height: 16),
        _buildPhoneButton(),
      ],
    );
  }

  Widget _buildPhoneButton() {
    return Stack(
      children: [
        Opacity(
          opacity: 0.90,
          child: _buildSocialButton(
            label: 'تسجيل الدخول باستخدام الهاتف',
            color: AppColors.brand,
            textColor: AppColors.primary,
            icon: Icons.phone_android_outlined,
            iconColor: AppColors.primary,
            onTap: () {
              authController.selectUserType();
            },
          ),
        ),
        PositionedDirectional(
          top: 1,
          end: 10,
          child: Row(
            children: [
              Icon(
                Icons.lock_outline,
                size: 14,
                color: AppColors.primary.withValues(alpha: 0.75),
              ),
              const SizedBox(width: 4),
              Text(
                'قريبًا',
                style: TextStyle(
                  color: AppColors.primary.withValues(alpha: 0.9),
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSocialButton({
    required String label,
    required Color color,
    required Color textColor,
    required IconData icon,
    required Color iconColor,
    Color borderColor = Colors.transparent,
    bool isLoading = false,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton(
        onPressed: isLoading ? null : onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: textColor,
          elevation: 3,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: BorderSide(color: borderColor),
          ),
        ),
        child: isLoading
            ? const CircularProgressIndicator(strokeWidth: 2)
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: iconColor, size: 24),
                  const SizedBox(width: 10),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  void _showUserTypeDialog(String loginType) {
    Get.dialog(
      Builder(builder: (ctx) {
        final palette = ctx.palette;
        return Dialog(
          backgroundColor: palette.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: palette.border),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'اختر نوع الحساب',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                    color: palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 20),
                _buildUserTypeOption(
                  index: 0,
                  title: 'راكب',
                  subtitle: 'لحجز الرحلات',
                  icon: Icons.person,
                  background: AppColors.successDark,
                  loginType: loginType,
                  userType: UserType.rider,
                ),
                const SizedBox(height: 16),
                _buildUserTypeOption(
                  index: 1,
                  title: 'سائق',
                  subtitle: 'للعمل وكسب المال',
                  icon: Icons.directions_car,
                  background: AppColors.brand,
                  foreground: AppColors.inkOnAccent,
                  loginType: loginType,
                  userType: UserType.driver,
                ),
                const SizedBox(height: 12),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: palette.textSecondary,
                    minimumSize: const Size(48, 48),
                  ),
                  onPressed: () {
                    if (Get.isDialogOpen == true) {
                      Navigator.of(Get.overlayContext!).pop();
                    }
                  },
                  child: const Text(
                    'إلغاء',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Widget _buildUserTypeOption({
    required int index,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color background,
    Color foreground = Colors.white,
    required UserType userType,
    required String loginType,
  }) {
    return TweenAnimationBuilder(
      tween: Tween<Offset>(begin: const Offset(0, 0.3), end: Offset.zero),
      duration: Duration(milliseconds: 500 + (index * 200)),
      curve: Curves.easeOut,
      builder: (context, Offset offset, child) {
        return Transform.translate(
          offset: Offset(0, offset.dy * 30),
          child: Opacity(opacity: 1 - offset.dy, child: child),
        );
      },
      child: GestureDetector(
        onTap: () async {
          if (Get.isDialogOpen == true) {
            Navigator.of(Get.overlayContext!).pop();
          }

          final bool canProceed =
              await authController.selectUserTypeForSocialLogin(userType);
          if (!canProceed) return;

          try {
            if (loginType == 'google') {
              await authController.signInWithGoogle();
            } else if (loginType == 'apple') {
              await authController.signInWithApple();
            }
          } catch (e) {
            logger.w('❌ خطأ في تسجيل الدخول: $e');
          }
        },
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.brand.withValues(alpha: 0.6)),
            boxShadow: [
              BoxShadow(
                color: background.withValues(alpha: 0.4),
                blurRadius: 10,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: foreground.withValues(alpha: 0.16),
                child: Icon(icon, size: 28, color: foreground),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: foreground,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 14,
                        color: foreground.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios,
                  color: foreground.withValues(alpha: 0.8), size: 16),
            ],
          ),
        ),
      ),
    );
  }

  void _precacheImagesInBackground() {
    Future.delayed(const Duration(seconds: 1), () async {
      try {
        final configs = await RiderTypeService.fetchConfigs();
        final context = Get.context;
        if (context == null) return;

        await Future.wait(
          configs.map((config) async {
            try {
              if (config.imageUrl.startsWith('http')) {
                await precacheImage(
                  CachedNetworkImageProvider(config.imageUrl),
                  context,
                );
              } else {
                await precacheImage(AssetImage(config.imageUrl), context);
              }
            } catch (e) {
              logger.w('⚠️ فشل تحميل صورة: ${config.imageUrl}');
            }
          }),
        );
        logger.w('✅ تم تحميل ${configs.length} صورة بنجاح');
      } catch (e) {
        logger.w('⚠️ خطأ في تحميل الصور: $e');
      }
    });
  }
}
