# (اختياري — يُطبَّق لاحقاً) إرسال Admin JWT من لوحة التحكم بدون تغيير أي استدعاء

لم يُطبَّق أي تعديل على Dart (حسب الشرط). هذا الباتش جاهز لحظة تريد إغلاق «الوضع الانتقالي» للأدمن
(`ADMIN_LEGACY_MODE=origin` → `off`). **ملف واحد جديد + تعديل 4 أسطر في main.dart، بلا لمس أي استدعاء `http.get/post`.**

## 1) ملف جديد: `transpor_admin_dashboard/lib/core/services/authed_http_client.dart`

```dart
import 'package:http/http.dart' as http;

/// يحقن  Authorization: Bearer <admin jwt>  في كل طلب موجّه لسيرفرنا.
/// الاستدعاءات القديمة http.get/post/patch/delete(...) تستعمله تلقائياً عبر http.runWithClient.
class AuthedHttpClient extends http.BaseClient {
  AuthedHttpClient(this._inner, {required this.tokenProvider, required this.hostContains});
  final http.Client _inner;
  final String? Function() tokenProvider;   // مثال:  () => Get.find<AuthService>().token
  final String hostContains;                // مثال:  'nip.io'  أو IP السيرفر

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final t = tokenProvider();
    if (t != null && t.isNotEmpty &&
        request.url.host.contains(hostContains) &&
        !request.headers.containsKey('Authorization')) {
      request.headers['Authorization'] = 'Bearer $t';
    }
    return _inner.send(request);
  }
}
```

## 2) `main.dart` — غلّف التشغيل (الجسم الحالي لـ main ينتقل كما هو إلى `_realMain`)

```dart
import 'package:http/http.dart' as http;
import 'core/services/authed_http_client.dart';

void main() {
  http.runWithClient(
    _realMain,
    () => AuthedHttpClient(http.Client(),
        tokenProvider: () => Get.isRegistered<AuthService>() ? Get.find<AuthService>().token : null,
        hostContains: 'nip.io'),
  );
}

Future<void> _realMain() async {
  // ← الجسم القديم لدالة main() بالكامل (WidgetsFlutterBinding.ensureInitialized ... runApp)
}
```

> تأكد من اسم الخاصية الفعلي للتوكن في `AuthService` (في الكود الحالي يظهر كـ `token`).
> يتطلب `http: ^1.0.0` في pubspec (إن كانت أقدم: `flutter pub upgrade http`).

## 3) بعد نشر اللوحة الجديدة
1. سجّل خروج/دخول مرة واحدة (التوكنات القديمة صارت بلا صلاحيات أدمن).
2. راقب سجل السيرفر: يجب ألا يظهر أي سطر `[ADMIN-LEGACY]` أثناء الاستعمال الطبيعي.
3. ضع في `.env`:  `ADMIN_LEGACY_MODE=off`  ثم `pm2 restart all --update-env`.
   من هذه اللحظة أي طلب أدمن بدون Bearer JWT صالح يُرفض 401 — حتى لو كان معه x-api-key و Origin مزوّر.
