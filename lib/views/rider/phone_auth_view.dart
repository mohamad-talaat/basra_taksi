import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/models/user_model.dart';

class PhoneAuthView extends StatelessWidget {
  final AuthController authController = Get.find();

  PhoneAuthView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.palette.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Get.back(),
          icon: Icon(
            Icons.arrow_back_ios,
            color: context.palette.textPrimary,
          ),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(24.0),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight:
                    constraints.maxHeight > 48 ? constraints.maxHeight - 48 : 0.0,
              ),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 20),
                    _buildHeader(context),
                    const SizedBox(height: 32),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: context.palette.surface,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: context.palette.border),
                        boxShadow: [
                          BoxShadow(
                            color: context.palette.shadow,
                            blurRadius: 24,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: _buildPhoneForm(context),
                    ),
                    const Spacer(),
                    _buildContinueButton(context),
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: AppColors.brand,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: AppColors.brand.withValues(alpha: 0.35),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Icon(
            authController.selectedUserType.value == UserType.rider
                ? Icons.person
                : Icons.drive_eta,
            color: AppColors.inkOnAccent,
            size: 30,
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'ادخل رقم الهاتف',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: context.palette.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'سنرسل لك رمز التحقق عبر الرسائل القصيرة',
          style: TextStyle(
            fontSize: 16,
            color: context.palette.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildPhoneForm(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'رقم الهاتف',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: context.palette.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: context.palette.surfaceVariant,
            border: Border.all(color: context.palette.border, width: 1.5),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                decoration: BoxDecoration(
                  color: context.palette.surface,
                  borderRadius: const BorderRadiusDirectional.only(
                    topStart: Radius.circular(14),
                    bottomStart: Radius.circular(14),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      '🇮🇶',
                      style: TextStyle(fontSize: 20),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '+964',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: context.palette.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 1,
                height: 50,
                color: context.palette.border,
              ),
              Expanded(
                child: TextField(
                  controller: authController.phoneController,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.0,
                    color: context.palette.textPrimary,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                    _IraqPhoneFormatter(),
                  ],
                  decoration: InputDecoration(
                    hintText: '7XX XXX XXXX',
                    hintStyle: TextStyle(
                      color: context.palette.textDisabled,
                      fontSize: 18,
                      letterSpacing: 1.0,
                    ),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 18,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: const BoxDecoration(
            color: AppColors.brandSoft,
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
          child: const Row(
            children: [
              Icon(
                Icons.info_outline,
                color: AppColors.brandDark,
                size: 18,
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'سيتم إرسال رمز التحقق المكون من 6 أرقام إلى هذا الرقم',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildContinueButton(BuildContext context) {
    return Obx(() => Column(
          children: [
            SizedBox(
              width: double.infinity,
              height: 56,
              child: ElevatedButton(
                onPressed: authController.isLoading.value
                    ? null
                    : () => _validateAndSendOTP(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.brand,
                  foregroundColor: AppColors.inkOnAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(28),
                  ),
                  elevation: 2,
                ),
                child: authController.isLoading.value
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          color: AppColors.primary,
                          strokeWidth: 2,
                        ),
                      )
                    : const Text(
                        'متابعة',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 16),
            Text.rich(
              TextSpan(
                text: 'بالمتابعة، أنت توافق على ',
                style: TextStyle(
                  fontSize: 13,
                  color: context.palette.textSecondary,
                ),
                children: [
                  TextSpan(
                    text: 'الشروط والأحكام',
                    style: TextStyle(
                      color: context.palette.textPrimary,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                  const TextSpan(text: ' و '),
                  TextSpan(
                    text: 'سياسة الخصوصية',
                    style: TextStyle(
                      color: context.palette.textPrimary,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ],
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ));
  }

  void _validateAndSendOTP() {
    String phone = authController.phoneController.text.trim();

    if (phone.isEmpty) {
      Get.snackbar(
        'خطأ',
        'يرجى إدخال رقم الهاتف',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
      return;
    }

    if (phone.length < 10) {
      Get.snackbar(
        'خطأ',
        'رقم الهاتف غير مكتمل',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
      return;
    }

    authController.phoneController.text = _formatIraqiPhone(phone);
    authController.sendOTP();
  }

  String _formatIraqiPhone(String phone) {
    phone = phone.replaceAll(RegExp(r'[^\d]'), '');

    if (!phone.startsWith('+964')) {
      if (phone.startsWith('964')) {
        phone = '+$phone';
      } else if (phone.startsWith('0')) {
        phone = '+964${phone.substring(1)}';
      } else {
        phone = '+964$phone';
      }
    }

    return phone;
  }

}

class _IraqPhoneFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    String text = newValue.text.replaceAll(' ', '');

    if (text.length <= 3) {
      return newValue.copyWith(text: text);
    } else if (text.length <= 6) {
      return newValue.copyWith(
        text: '${text.substring(0, 3)} ${text.substring(3)}',
        selection: TextSelection.collapsed(
          offset: text.length + 1,
        ),
      );
    } else {
      return newValue.copyWith(
        text:
            '${text.substring(0, 3)} ${text.substring(3, 6)} ${text.substring(6)}',
        selection: TextSelection.collapsed(
          offset: text.length + 2,
        ),
      );
    }
  }
}
