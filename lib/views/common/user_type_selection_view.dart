import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/utils/app_upgrade_wrapper.dart';
import 'package:basra_taksi/views/rider_type/rider_type_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/models/user_model.dart';

class UserTypeSelectionView extends StatelessWidget {
  UserTypeSelectionView({super.key});

  final AuthController authController = Get.isRegistered<AuthController>()
      ? Get.find<AuthController>()
      : Get.put(AuthController(), permanent: true);

  final RxBool showWelcomeBanner = true.obs;

  @override
  Widget build(BuildContext context) {
    return AppUpgradeWrapper(
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Colors.amber, Colors.orange],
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
                  _buildHeader(),
                  const Spacer(),
                  _buildUserOptions(),
                  const Spacer(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      children: [
        SizedBox(
          width: 110,
          height: 110,
          child: Image.asset(
            "assets/images/t.png",
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) =>
                const Icon(Icons.local_taxi, size: 40, color: Colors.amber),
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'تكسي البصرة',
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w700,
            color: Colors.black87,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'مرحبا بك 👋\nاختر وسيلة الدخول للبدء',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 16,
            color: Colors.grey.shade600,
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
        color: Colors.blue.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.blue.shade200),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, color: Colors.blue.shade700, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'متاح الآن تسجيل الدخول عبر الجيميل فقط',
              style: TextStyle(
                color: Colors.blue.shade800,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          GestureDetector(
            onTap: () => showWelcomeBanner.value = false,
            child: Icon(Icons.close, color: Colors.blue.shade700, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _buildUserOptions() {
    return Column(
      children: [
        _buildSocialButton(
          label: 'تسجيل الدخول باستخدام Google',
          color: Colors.white,
          textColor: Colors.black87,
          icon: Icons.g_mobiledata,
          iconColor: Colors.red,
          isLoading: authController.isLoading.value,
          onTap: () => _showUserTypeDialog('google'),
        ),
        const SizedBox(height: 16),
        _buildSocialButton(
          label: 'تسجيل الدخول باستخدام Apple',
          color: Colors.black,
          textColor: Colors.white,
          icon: Icons.apple,
          iconColor: Colors.white,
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
            color: Colors.teal,
            textColor: Colors.white,
            icon: Icons.phone_android_outlined,
            iconColor: Colors.white,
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
                color: Colors.white.withValues(alpha: 0.75),
              ),
              const SizedBox(width: 4),
              Text(
                'قريبًا',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.9),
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
    bool isLoading = false,
    required VoidCallback onTap,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton(
        onPressed: isLoading ? null : onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: textColor,
          elevation: 3,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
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
      Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: AlignmentDirectional.topEnd,
              end: AlignmentDirectional.bottomStart,
              colors: [Colors.grey.shade300, Colors.grey.shade200],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'اختر نوع الحساب',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                  color: Colors.black,
                  letterSpacing: 1.1,
                ),
              ),
              const SizedBox(height: 20),
              _buildUserTypeOption(
                index: 0,
                title: 'راكب',
                subtitle: 'لحجز الرحلات',
                icon: Icons.person,
                background: Colors.teal.shade400,
                loginType: loginType,
                userType: UserType.rider,
              ),
              const SizedBox(height: 16),
              _buildUserTypeOption(
                index: 1,
                title: 'سائق',
                subtitle: 'للعمل وكسب المال',
                icon: Icons.directions_car,
                background: Colors.indigo.shade500,
                loginType: loginType,
                userType: UserType.driver,
              ),
              const SizedBox(height: 20),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Colors.black),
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
      ),
    );
  }

  Widget _buildUserTypeOption({
    required int index,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color background,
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
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: background.withValues(alpha: 0.5),
                blurRadius: 10,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: Colors.white.withValues(alpha: 0.15),
                child: Icon(icon, size: 28, color: Colors.white),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_ios,
                  color: Colors.white70, size: 16),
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
