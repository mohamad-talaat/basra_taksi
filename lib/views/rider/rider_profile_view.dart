import 'package:basra_taksi/routes/app_routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/widgets/onboarding_back_guard.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class RiderProfileView extends StatefulWidget {
  const RiderProfileView({super.key});

  @override
  State<RiderProfileView> createState() => _RiderProfileViewState();
}

class _RiderProfileViewState extends State<RiderProfileView> {
  final AuthController _authController = Get.find<AuthController>();
  final BackendService _backend = BackendService();

  final _formKey = GlobalKey<FormState>();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();

  bool _isLoading = false;

  /// First-time completion right after sign-in: nothing is saved yet, so back = sign out and re-pick.
  final bool _isFirstTime =
      Get.arguments is Map && (Get.arguments as Map)['isFirstTime'] == true;

  @override
  void initState() {
    super.initState();
    _initializeProfileData();
  }

  void _initializeProfileData() {
    final user = _authController.currentUser.value;
    if (user != null) {
      _nameController.text = user.name.trim();
      _phoneController.text = user.phone.trim();
      _emailController.text = user.email.trim();
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _saveProfile() async {
    if (!_formKey.currentState!.validate()) {
      Get.snackbar(
        'تحقق من البيانات',
        'يرجى ملء جميع الحقول المطلوبة بشكل صحيح',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.orange,
        colorText: Colors.white,
      );
      return;
    }

    final user = _authController.currentUser.value;
    if (user == null) {
      Get.snackbar(
        'خطأ',
        'لم يتم العثور على بيانات المستخدم',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      Get.snackbar(
        'جاري الحفظ',
        'يرجى الانتظار...',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.blue,
        colorText: Colors.white,
        duration: const Duration(seconds: 2),
      );

      final updates = {
        'uid': user.id,
        'name': _nameController.text.trim(),
        'phone': _phoneController.text.trim(),
        'updatedAt': DateTime.now(),
      };

      final success = await _backend.updateUser(user.id, updates);

      if (!success) {
        throw Exception('فشل تحديث البيانات على السيرفر');
      }

      final current = _authController.currentUser.value!;
      _authController.currentUser.value = current.copyWith(
        name: _nameController.text.trim(),
        phone: _phoneController.text.trim(),
      );

      final phoneText = _phoneController.text.trim();
      final isProfileNowComplete = _nameController.text.trim().length >= 3 &&
          phoneText.length == 11 &&
          phoneText.startsWith('07');

      Get.snackbar(
        'نجح',
        'تم حفظ البيانات بنجاح',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.green,
        colorText: Colors.white,
        duration: const Duration(seconds: 2),
      );

      Future.delayed(const Duration(seconds: 2), () {
        if (isProfileNowComplete) {
          Get.offAllNamed(AppRoutes.Rider_TYPE_SELECTION);
        }
      });
    } catch (e, st) {
      logger.e('Error saving profile: $e', error: e, stackTrace: st);
      Get.snackbar(
        'خطأ',
        'حدث خطأ أثناء حفظ البيانات، حاول مرة أخرى',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
        duration: const Duration(seconds: 5),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return OnboardingBackGuard(
      enabled: _isFirstTime,
      child: Scaffold(
      appBar: AppBar(
        leading: OnboardingBackGuard.leading(_isFirstTime),
        title: const Text('الملف الشخصي'),
      ),
      body: Obx(() {
        final user = _authController.currentUser.value;
        if (user == null) {
          return const Center(child: Text('لم يتم تسجيل الدخول'));
        }

        return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            16, 16, 16, 16 + MediaQuery.viewPaddingOf(context).bottom),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 50),
                if (!_isFirstTime) ...[
                Card(
                  color: context.tintOf(Colors.blue),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: context.edgeOf(Colors.blue)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.badge,
                                color: Colors.blue.shade700, size: 24),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'معرّف الراكب',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.blue.shade700,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  SelectableText(
                                    user.id,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                       color: Colors.blue,

                                      fontFamily: 'Courier',
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: user.id));
                                Get.snackbar('نسخ', 'تم نسخ معرّف الراكب بنجاح',
                                    backgroundColor: Colors.green,
                                    colorText: Colors.white);
                              },
                              icon:
                                  Icon(Icons.copy, color: Colors.blue.shade700),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'استخدم هذا الرقم عند التواصل مع الإدارة أو تقديم شكوى',
                          style: TextStyle(
                              fontSize: 11,
                              color: Colors.blue.shade600,
                              height: 1.4),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                ],
                const Text(
                  'البيانات الأساسية',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'الاسم الكامل',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.person),
                  ),
                  validator: (value) {
                    if (value?.isEmpty ?? true) return 'يرجى إدخال الاسم';
                    if (value!.trim().length < 3) {
                      return 'الاسم يجب أن يكون 3 أحرف على الأقل';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(11),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'رقم الهاتف',
                    hintText: '07xxxxxxxx',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.phone),
                  ),
                  validator: (value) {
                    final phone = value?.trim() ?? '';
                    if (phone.isEmpty) return 'يرجى إدخال رقم الهاتف';
                    if (phone.length != 11) {
                      return 'رقم الهاتف يجب أن يتكون من 11 رقم';
                    }
                    if (!phone.startsWith('07')) return 'يجب أن يبدأ بـ 07';
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _emailController,
                  readOnly: true,
                  decoration: const InputDecoration(
                    labelText: 'البريد الإلكتروني',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.email),
                  ),
                  style: TextStyle(color: context.palette.textSecondary),
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blue,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _isLoading ? null : _saveProfile,
                    child: _isLoading
                        ? const CircularProgressIndicator(color: Colors.white)
                        : const Text('حفظ التغييرات',
                            style: TextStyle(fontSize: 16)),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      }),
      ),
    );
  }
}
