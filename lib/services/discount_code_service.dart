import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/models/discount_code_model.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/unified_api_service.dart';





class DiscountCodeService extends GetxService {
  static DiscountCodeService get to => Get.find();

  final _api = UnifiedApiService.to;
  final AuthController _authController = AuthController.to;

  
  Future<({DiscountCodeModel? code, bool isValid, dynamic message})>
      validateDiscountCode(String codeText, double tripAmount) async {
    try {
      final user = _authController.currentUser.value;
      if (user == null) {
        return (isValid: false, message: 'يجب تسجيل الدخول أولاً', code: null);
      }

      
      final result = await _api.validateDiscountCode(codeText, tripAmount, user.id);

      if (result['isValid'] != true) {
        return (
          isValid: false,
          message: result['message'] ?? 'كود غير صحيح',
          code: null
        );
      }

      final codeData = result['code'];
      if (codeData == null) {
        return (isValid: false, message: 'خطأ في البيانات', code: null);
      }

      final discountCode = DiscountCodeModel.fromMap(
        codeData,
        (codeData['_id'] ?? codeData['id'] ?? '').toString(),
      );

      return (isValid: true, message: null, code: discountCode);
    } catch (e, stack) {
      logger.e('❌ خطأ في التحقق من كود الخصم: $e\n$stack');
      return (isValid: false, message: 'خطأ: ${e.toString()}', code: null);
    }
  }

  
  
  
  Future<({dynamic message, double newAmount, bool success})> applyDiscountCode(
      String codeText, double originalAmount, String tripId) async {
    try {
      final user = _authController.currentUser.value;
      if (user == null) {
        return (success: false, newAmount: originalAmount, message: 'يجب تسجيل الدخول');
      }

      final validation = await validateDiscountCode(codeText, originalAmount);
      if (!validation.isValid || validation.code == null) {
        return (
          success: false,
          newAmount: originalAmount,
          message: validation.message
        );
      }

      final discountCode = validation.code!;
      final discountAmount = discountCode.calculateDiscount(originalAmount);
      final newAmount = originalAmount - discountAmount;

      
      final result = await _api.applyDiscountCode(
        code: codeText,
        userId: user.id,
        tripId: tripId,
        discountAmount: discountAmount,
      );

      if (result['success'] != true) {
        throw Exception(result['message'] ?? 'فشل التطبيق');
      }

      logger.i('✅ تم تطبيق كود الخصم ${discountCode.code}: خصم ${discountAmount.toInt()} د.ع');

      return (
        success: true,
        newAmount: newAmount,
        message: 'تم تطبيق خصم ${discountAmount.toInt()} د.ع'
      );
    } catch (e) {
      logger.e('خطأ في تطبيق كود الخصم: $e');
      return (success: false, newAmount: originalAmount, message: 'حدث خطأ في تطبيق الكود');
    }
  }

  
  
  
  Future<void> finalizeDiscountUsage({
    required String promoCode,
    required String userId,
    required String tripId,
    required double discountAmount,
  }) async {
    
    
    logger.i('ℹ️ finalizeDiscountUsage: skipped (VPS /apply already recorded usage for $promoCode)');
  }
}
