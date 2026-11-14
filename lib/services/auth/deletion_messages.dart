import 'package:basra_taksi/services/auth/account_deletion_service.dart';

/// User-facing copy for the account deletion flow.
class DeletionMessages {
  DeletionMessages._();

  static const successTitle = 'وداعاً';
  static const successBody = 'تم حذف حسابك وجميع بياناتك بنجاح';
  static const errorTitle = 'خطأ';

  static String forFailure(AccountDeletionResult result) {
    switch (result) {
      case AccountDeletionResult.notSignedIn:
        return 'لم يتم العثور على بيانات المستخدم، يرجى إعادة تسجيل الدخول';
      case AccountDeletionResult.reauthFailed:
        return 'لم نتمكن من تأكيد هويتك. سجّل الدخول من جديد ثم حاول مرة أخرى.';
      case AccountDeletionResult.backendFailed:
        return 'تعذّر حذف بياناتك من الخادم. تأكد من اتصالك بالإنترنت ثم حاول مرة أخرى.';
      case AccountDeletionResult.firebaseFailed:
        return 'تم حذف بياناتك لكن تعذّر إنهاء تسجيل الدخول. حاول مرة أخرى.';
      case AccountDeletionResult.success:
        return '';
    }
  }

  static const unexpected = 'حدث خطأ أثناء محاولة حذف الحساب. يرجى المحاولة لاحقاً.';
}
