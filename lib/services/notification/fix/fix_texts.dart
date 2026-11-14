import 'package:basra_taksi/services/notification/fix/fix_step.dart';

/// All user-facing strings of the optimisation dialog.
class FixTexts {
  FixTexts._();

  static const title = 'تحسين الإشعارات';
  static const subtitle = 'لضمان وصول رحلاتك وإشعاراتك بشكل فوري';
  static const footerHint = 'ارجع للتطبيق بعد كل خطوة وسيتم تحديث الحالة تلقائياً.';
  static const activate = 'تفعيل';
  static const opening = 'جارٍ الفتح…';
  static const checking = 'جارٍ التحقق…';
  static const done = 'تم';
  static const allDone = '✅ تم تفعيل كل شيء';
  static const successTitle = '✅ تم بنجاح';
  static const successBody = 'ستعمل الإشعارات الآن بكفاءة كاملة';
  static const autostartUnverified =
      'تم فتح الإعدادات. تأكد بنفسك أن التطبيق مفعّل في القائمة.';
  static const couldNotRead = 'تعذّر التحقق الآن. اضغط للمحاولة مرة أخرى.';
  static const couldNotOpen = 'تعذّر فتح الشاشة تلقائياً. اضغط للمحاولة مرة أخرى.';
  static const couldNotOpenBattery =
      'تعذّر فتح نافذة التفعيل. اضغط مرة أخرى لفتح إعدادات البطارية.';

// static const overlayRestrictedHelp =
//     'إذا ظهرت رسالة «تم منع التطبيق من الوصول»: افتح معلومات التطبيق، اضغط النقاط الثلاث ⋮ في الأعلى، '
//     'واختر «السماح بالإعدادات المقيدة»، ثم ارجع هنا وفعّل الإذن. '
//     'تظهر هذه الخطوة في النسخة التجريبية المثبتة يدوياً فقط، وتختفي عند التحميل من Google Play.';
       
  static String actionLabel(FixStep step, {required bool batteryRetry}) {
    switch (step) {
      case FixStep.notifications:
        return 'السماح بالإشعارات';
            case FixStep.overlay: return 'السماح بالظهور فوق التطبيقات';

      case FixStep.fullScreenIntent:
        return 'تفعيل العرض على شاشة القفل';
      case FixStep.battery:
        return batteryRetry ? 'فتح إعدادات البطارية' : 'إيقاف توفير الطاقة';
      // case FixStep.autostart:
      //   return 'فتح إعدادات التشغيل التلقائي';
    }
  }

  static String hintAfterAttempt(FixStep step) {
    switch (step) {
      case FixStep.notifications:
        return 'لم يتم السماح بعد. اضغط للمحاولة مرة أخرى.';
         case FixStep.overlay:
          return 'لم يتم التفعيل بعد. فعّل الخيار ثم ارجع، وإذا مُنع الوصول اتبع الخطوات أسفل البطاقة.';
      case FixStep.fullScreenIntent:
        return 'لم يتم التفعيل بعد. فعّل الخيار ثم ارجع للتطبيق.';
      case FixStep.battery:
        return 'لم يتم التفعيل بعد. اضغط مرة أخرى لفتح إعدادات البطارية '
            'واختر "غير مقيّد".';
      // case FixStep.autostart:
      //   return couldNotOpen;
    }
  }
}
