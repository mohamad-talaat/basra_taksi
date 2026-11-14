import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/main.dart';

class ErrorHandler {
  static void handle(dynamic error, [StackTrace? stackTrace]) {
    logger.e(
      '❌ خطأ: $error',
    );

    final errorType = _classifyError(error);
    final userMessage = _getUserMessage(errorType);

    _showErrorSnackbar(userMessage);

    _reportToCrashlytics(error, stackTrace);
  }

  static ErrorType _classifyError(dynamic error) {
    final errorStr = error.toString().toLowerCase();

    if (errorStr.contains('network') || errorStr.contains('connection')) {
      return ErrorType.network;
    } else if (errorStr.contains('permission')) {
      return ErrorType.permission;
    } else if (errorStr.contains('timeout')) {
      return ErrorType.timeout;
    } else if (errorStr.contains('firebase') ||
        errorStr.contains('firestore')) {
      return ErrorType.firebase;
    } else {
      return ErrorType.unknown;
    }
  }

  static String _getUserMessage(ErrorType type) {
    switch (type) {
      case ErrorType.network:
        return 'خطأ في الاتصال - تحقق من الإنترنت';
      case ErrorType.permission:
        return 'يرجى منح الأذونات المطلوبة';
      case ErrorType.timeout:
        return 'انتهت مهلة الاتصال - حاول مرة أخرى';
      case ErrorType.firebase:
        return 'خطأ في الخادم - حاول لاحقاً';
      case ErrorType.unknown:
        return 'حدث خطأ غير متوقع';
    }
  }

  static void _showErrorSnackbar(String message) {
    if (Get.isSnackbarOpen) return;

    Get.snackbar(
      'خطأ',
      message,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.red.shade600,
      colorText: Colors.white,
      icon: const Icon(Icons.error_outline, color: Colors.white),
      duration: const Duration(seconds: 3),
      margin: const EdgeInsets.all(16),
      borderRadius: 12,
    );
  }

  static void handleFirebaseError(dynamic error) {
    if (error.toString().contains('permission-denied')) {
      _showErrorSnackbar('ليس لديك صلاحية للوصول');
    } else if (error.toString().contains('unavailable')) {
      _showErrorSnackbar('الخدمة غير متاحة حالياً');
    } else {
      handle(error);
    }
  }

  static void handlePaymentError(dynamic error) {
    logger.e('💳 خطأ في الدفع: $error');
    _showErrorSnackbar('فشلت عملية الدفع - حاول مرة أخرى');
  }

  static void _reportToCrashlytics(dynamic error, StackTrace? stackTrace) {
    try {
      logger.d('📊 [Crashlytics] تم تسجيل الخطأ (معطل حالياً)');
    } catch (e) {
      logger.e('❌ فشل إرسال الخطأ للـ Crashlytics: $e');
    }
  }

  static void logMessage(String message) {
    try {
      logger.d('📝 [Crashlytics Log] $message');
    } catch (e) {
      logger.e('❌ فشل تسجيل Log: $e');
    }
  }

  static void setUserIdentifier(String userId) {
    try {
      logger.d('👤 [Crashlytics] تم تعيين معرف المستخدم: $userId');
    } catch (e) {
      logger.e('❌ فشل تعيين معرف المستخدم: $e');
    }
  }

  static void setCustomKey(String key, dynamic value) {
    try {
      logger.d('🔑 [Crashlytics] Custom Key: $key = $value');
    } catch (e) {
      logger.e('❌ فشل إضافة Custom Key: $e');
    }
  }
}

enum ErrorType {
  network,
  permission,
  timeout,
  firebase,
  unknown,
}
