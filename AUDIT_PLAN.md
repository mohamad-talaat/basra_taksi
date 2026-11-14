# AUDIT_PLAN.md — Basra Taksi (Flutter app + `backend/`)

> تاريخ التدقيق: 2026-11-15 · الطريقة: هيكل المشروع + grep/قراءات مستهدفة (بدون أي تعديل في كود التطبيق).
> الأرقام من heuristics (grep/analyzer) — تقريبية وليست حصراً شاملاً. القواعد: `~/.claude/CLAUDE.md` (الأعلى) + `CLAUDE.md` بالمشروع.
> التتبع: checkboxes في هذا الملف (لا يوجد `AUDIT_PROGRESS.md` في basra_taksi؛ الموجود تابع لمشروع الداشبورد).

## 0) Baseline (مُتحقَّق منه)
- ✅ كان **بلا `.git`** → اتحل في 0.1: repo محلي على `main`، baseline commit `7f268f4`، `.gitignore` الجذر محصّن.
- Flutter: 198 ملف dart (1.77MB)، 48 ملف >350 سطر (أكبرها `views/driver/driver_home_view.dart` ≈2589).
- `dart analyze lib` = 0 errors / 3 warnings / 1 info، **لكن** `analysis_options.yaml` يتجاهل `deprecated_member_use, empty_catches, use_build_context_synchronously, unused_element, unused_field…`. بدون التجاهل = **389** issue (201 deprecated، 34 empty_catches، 33 unused_field، 32 unused_element، 9 use_build_context_synchronously، 52 constant_identifier_names أغلبها `routes/app_routes.dart` → نتجاهلها).
- Logging: 0 `print()` خام في Flutter ✅ (12 `debugPrint` فقط). Backend: 458 `console.*` في 56 ملف.
- Backend: 77 ملف JS، 143 route، 14 empty catch + 17 `.catch(()=>{})`، **0 Mongo transactions**، لا Zod/Joi، 14 `.index()` مقابل 27 schema، `multer ^1.4.5-lts.1` (فرع 1.x).
- UI: لا ملف design tokens (فقط `fix_colors.dart`, `pin_colors.dart`)، 581 `fontSize:` ثابت في 91 ملف، 731 `SizedBox` بأرقام سحرية، 119 اتجاه فيزيائي (left/right) في 41 ملف، 0 shimmer/skeleton، 0 `keyboardDismissBehavior`، SafeArea في 18 ملف فقط.
- Android: target/compileSdk 36 ✅، AGP 8.9.1، Gradle 8.13، NDK r27، `allowBackup=false` ✅، `enableOnBackInvokedCallback=true` ✅، لا `READ_MEDIA_*` ✅، **R8 معطّل بالـ release** (`build.gradle:73`).
- iOS: **لا `PrivacyInfo.xcprivacy`**، ATS exception لـ IP خام، `NSContactsUsageDescription` بلا استخدام فعلي (grep=0)، deployment 16.0.
- Account Deletion موجود ✅ (`account_deletion_service.dart` + `lib/account_anonymizer.js` + `DELETE /api/users/:uid` بـ `requireRecentFirebaseAuth`).
- `backend/legacy/` (ملف واحد) متجاهَل إلا لو مستورد. لا `functions/` في basra_taksi.

## 1) أهم النتائج (للتحقق/الإصلاح داخل الـ batches)
1. **AUTH_MODE الافتراضي `monitor`** (`backend/middleware/auth_middleware.js:47`) و`.env` المحلي بلا `AUTH_MODE`/`CORS_STRICT` → كل guards الـ JWT/الملكية (`socket_guard.js`, `trip_security_guard.js`) *تسجّل فقط* لو الـ VPS مثله. (`socket_guard.js:10`: التطبيقات القديمة لا ترسل توكن.)
2. **`x-api-key` ليس عامل مصادقة**: قيمته الافتراضية مكتوبة في الـ APK (`lib/config/backend_config.dart:38-39`, `lib/core/network/smart_sync_engine.dart:20`) ويفرضها `api_guards.js:39`/`http_hardening.js:151`/`image_upload.js:14`؛ و`POST /api/users` معفى (`api_guards.js:34`).
3. **HTTP خام على IP**: `chat_service/communication_service.dart:16-17` و`notification/websocket_notification_service.dart:17` (منفذ 3000 يتجاوز nginx/TLS) + تايلز `map_singleton_service.dart:27,54,129` (منفذ 8090)؛ مسموح عبر `network_security_config.xml` (يُشحن في release) وATS على iOS؛ والـ backend يسمع `0.0.0.0` (`lib/start_server.js`, `BIND_HOST`).
4. `android/app/jks__debugging` (بايتات `30 82` = PKCS#12/DER) داخل مجلد التطبيق ولا يطابقه `android/.gitignore` (`**/*.jks` لا يلتقطه). `backend/serviceAccountKey.json` نسخة مكررة غير محمّلة (الكود يحمّل `firebase-service-account.json` فقط: `lib/deps.js:18`, `notifications_master.js:7`).
5. **سلامة الفلوس** — الأساس قوي (قبول ذري `tripRoutes.js:350`، rush ذري `lib/trip_rush_routes.js:54`، redeem ذري `voucher_redeem_routes.js:17`، إعادة حساب الأجرة عند الإنشاء `tripRoutes.js:657-688`) **لكن للتحقق**: (أ) خصم/إضافة الرصيد بـ `$inc` منفصلين بلا transaction ولا حد أدنى (`tripRoutes.js:206-219`)؛ (ب) `estimatedFare` من العميل في `update-destination` (`:454-456`) و`driver-approve-changes` (`:384`)؛ (ج) `receivedAmount` من الـ body (`:56`)؛ (د) مساران للقبول (`trip_locking.js` + REST)؛ (هـ) replay/idempotency لـ `zaincash /webhook` (`zaincash_routes.js:172-185`)؛ (و) `balance`/`fare` من نوع `Number` (`models.js:16,109`) — IQD أعداد صحيحة فنفرضها.
6. Routes بلا guard inline (للتحقق من guard على مستوى الـ mount): `auth_routes.js:96,115` (`/refresh`, `/fcm`)، `routes/ratings_detail_routes.js:8,95`، `rider_types_routes.js`، `collections_routes.js` (7 requireUser / 0 requireAdmin)، `additional_endpoints.js:196,231`. (`dashboard_endpoints.js:24-26` محمي بـ `requireAdmin` ✅.)
7. Flutter: `.listen/Timer` بلا `cancel()` في `main.dart` و`notification_service.dart`؛ `my_map_controller.dart` (20 كائن lifecycle مقابل 15 تنظيف)؛ 9 `use_build_context_synchronously`؛ 7 `WillPopScope`؛ JWT: `FlutterSecureStorage` مستخدم مرة واحدة فقط مقابل 44 `GetStorage` → تحقق من مكان تخزين التوكن في `auth_storage_helper.dart`.
8. Observability/PII: `middleware/base_stack.js` يسجّل كل request (IP + `originalUrl` بالـ query) في production ما لم `LOG_REQUESTS=0`؛ `lib/start_server.js` يطبع كل الـ routes؛ `lib/db_connect.js:16` يطبع طول الـ API key.

## 2) Compat Contract (غير قابل للتفاوض)
1. لا تغيير في أشكال الـ responses ولا أسماء/payloads أحداث الـ socket ولا الـ schemas — **إضافات فقط** (حقول/فهارس/ملفات جديدة).
2. أي تشديد قد يكسر عملاء قدام (enforce، إغلاق :3000، إزالة cleartext، تدوير API_SECRET) يتم بـ **env flag + قياس من logs أولاً + `min_supported_version`**، والـ rollback = تغيير env.
3. قبل لمس أي endpoint/event: grep عن callers في `basra_taksi/lib` و`transpor_admin_dashboard/lib` (قراءة فقط للداشبورد).
4. لا طباعة/نسخ لقيم أسرار؛ `.env` يُقرأ أسماء مفاتيح فقط.
5. تعارض الـ CLAUDE.md: Phase 1 = fix-on-sight؛ Phase 2–3 = داخل نطاق الـ batch فقط؛ لا تقسيم لملف قديم بسبب طوله إلا لو نلمس الجزء نفسه.

## 3) بروتوكول التنفيذ
- كل batch: اقرأ الملفات المذكورة فقط (+ grep للـ callers) → تعديل diff-only → `node --check` / `dart analyze` **مرة واحدة** آخر الـ batch → حدّث الـ checkbox → تقرير عربي بروابط `path:line` → **توقف وانتظر أمرك**.
- Batch يتخطى 4 ملفات يتقسّم. ملف 2000+ سطر: `grep -n` ثم قراءة نطاقات فقط.

## 3.1) قواعد صارمة من Mo لكل الـ batches (Phase 1–4 بلا استثناء)
1. الالتزام حرفياً بـ `CLAUDE.md` في الأمان وجودة الكود والشكل (Design Tokens، Shimmer، الـ4 States، RTL).
2. ممنوع كسر أي Link أو Route Name أو Navigation Argument أو API Endpoint أو Socket Event شغال حالياً.
3. نهاية كل Batch: `flutter analyze` (ملفات Dart المعدلة) + `node -c` (ملفات JS المعدلة) → تحديث هذا الملف → تقرير عربي بروابط `path:line` ينتهي بـ **خطوات اختبار محددة للـ batch**.
4. (مقترح، بانتظار موافقتك) قبل كل batch `git status` نظيف، وبعد اختبارك commit مستقل `audit(<batch>): ...` ⇒ rollback = `git revert`.
5. **معلّق**: Mo هيراجع الـ VPS ويرد على الأسئلة الأربعة قبل 1.1؛ لو Mongo طلع standalone ⇒ آلية آمنة متوافقة (conditional atomic updates + ledger/compensation) بدل transactions.

## Phase 0 — شرط مسبق (بدون كود تطبيق)
- [x] **0.1** ✅ 2026-11-15 — `git init -b main` + `.gitignore` الجذر (أسرار/keystores/service accounts/artifacts؛ تم التحقق بـ `git check-ignore` لـ 9 ملفات حساسة) + baseline commit `7f268f4` (559 ملف، لا أسرار في الـ tree بحسب الاسم). ⚠️ **لا push لأي remote** قبل 1.6/1.8 + تدوير الأسرار: التاريخ يحوي قيمة `API_SECRET` الـ hardcoded (في `backend_config.dart` و3 سكربتات) + merchant ID/MSISDN الخاصين بـ ZainCash داخل `zaincash_service_cloud.dart` (كلها أصلاً داخل الـ APK/الكود). `google-services.json` و`GoogleService-Info.plist` متجاهَلين عمداً ⇒ لا `git clean -fdx` ولا تعتمد على الـ repo لاستعادتهم.

## Phase 1 — Critical (Security / Crashes / Money & State)
- [ ] **1.1 مسار الدفع** — `tripRoutes.js` (≈50–300: `processTripPayment`, `paymentLock`, `$inc`)، `middleware/trip_security_guard.js` (`paymentAmountGuard`)، `models.js`. فحص topology الـ Mongo (replica set؟) ثم transaction أو سجل تعويض؛ شرط رصيد عند الخصم حيث تسمح السياسة؛ مراجعة كل فروع `paymentStatus`؛ فرض أعداد صحيحة. ✔ سيناريو دفع مزدوج متزامن لا يخصم مرتين.
- [ ] **1.2 تلاعب الأجرة بعد الإنشاء** — `tripRoutes.js` (`/update-destination`, `/driver-approve-changes`)، `destination_change_backend.js`، `lib/trip_rush_routes.js`. إعادة حساب/تحقق `estimatedFare` على السيرفر كما في الإنشاء؛ `urgentFee` من إعدادات السيرفر فقط. ✔ قيم عميل مزوّرة تُرفض/تُصحَّح بنفس شكل الـ response.
- [ ] **1.3 Double-accept** — `trip_locking.js`، `tripRoutes.js:341-376`، `socket_master.js`، `routes/active_trip_routes.js`. كل مسار قبول (REST + socket) شرطي ذري + حارس "سائق مشغول" ذري. ✔ طلبان متزامنان → واحد فقط ينجح.
- [ ] **1.4 محفظة/Webhook/سحب** — `zaincash_routes.js` (replay + مطابقة المبلغ)، `discount_codes_routes.js` (سباق single-use)، `dashboard_endpoints.js` (approve/reject: انتقال حالة ذري)، `routes/voucher_redeem_routes.js`.
- [ ] **1.5 BOLA sweep** — `auth_routes.js` (`/refresh`, `/fcm`)، `routes/ratings_detail_routes.js`، `collections_routes.js`، `additional_endpoints.js`. تأكد من guard الـ mount؛ أضف `requireSelfOrAdmin/requireUser/requireAdmin` الناقص بدون تغيير الـ envelope.
- [ ] **1.6 نموذج API_SECRET + JWT** — `lib/config/backend_config.dart`, `core/network/smart_sync_engine.dart`, `middleware/api_guards.js`, `middleware/http_hardening.js`. اعتبار `x-api-key` معرّف تطبيق فقط؛ نقل القيمة لـ `--dart-define` بدل literal؛ التدوير بعد `min_supported_version`. فحص طول `JWT_SECRET` (بدون طباعته) وعمر التوكن 30d.
- [ ] **1.7 تفعيل enforce (يحتاج بيانات VPS)** — `middleware/auth_middleware.js`, `socket_guard.js`, `trip_security_guard.js`, `http_hardening.js`. قراءة env الـ VPS وlogs `[SOCKET-SHADOW]`/legacy لتحديد العملاء بلا توكن؛ ثم قلب `AUTH_MODE=enforce` (و`CORS_STRICT`) تدريجياً بعد `min_supported_version`. Rollback = env.
- [ ] **1.8 أسرار/تخزين** — `backend/serviceAccountKey.json` (تأكيد عدم الاستخدام ثم إزالة/تدوير لو سبق تسريبه)، `lib/services/auth/auth_storage_helper.dart` (نقل JWT لـ `flutter_secure_storage` مع ترحيل شفاف من `GetStorage`)، `lib/services/zien_cash/zaincash_service_cloud.dart` (merchant ID/MSISDN مكتوبين في كود العميل ⇒ نقل للسيرفر مع الحفاظ على الـ API الحالي). حماية `jks__debugging` تمت في 0.1؛ المتبقي: هل هو keystore الـ release؟ ثم نقله خارج المشروع.
- [ ] **1.9 هجرة HTTP→HTTPS (كود فقط)** — `communication_service.dart`, `websocket_notification_service.dart`, `map_singleton_service.dart`, `network_security_config.xml`. توجيه chat/ws/tiles عبر `https://5-9-160-113.nip.io` (الافتراضي بالفعل في `BackendConfig`) مع إبقاء :3000/:8090 شغالة للنسخ القديمة. الإغلاق النهائي في 4.4.
- [ ] **1.10 Crash/Leak (Flutter)** — `main.dart`, `services/notification/notification_service.dart`, `controllers/my_map_controller.dart` + مواضع الـ 9 `use_build_context_synchronously` (يحددها analyzer). `cancel()/dispose()` + `if (!mounted)`/`context.mounted`.

## Phase 2 — Architecture / Performance / Hygiene
- [ ] **2.1 Logger خلفي** — جديد `lib/logger.js` (بدون dependency)، `middleware/base_stack.js` (إسقاط الـ query، الافتراضي مغلق في production)، `lib/start_server.js` (dump الـ routes debug فقط)، `lib/db_connect.js:16`. حافظ على سطور `[SOCKET-SHADOW]`/`[AUTH-*]`.
- [ ] **2.2 console.* الساخنة** — `driver_cleanup_cron.js` (40)، `tripRoutes.js` (31)، `socket_master.js` (26)، `zaincash_routes.js` (20). بلا PII (هواتف/توكنات).
- [ ] **2.3 console.* الباقي** — `trip_locking.js` (18)، `notifications_master.js`، `websocket_notification_pure.js`، `lib/socket_inline.js` ثم الذيل في batches لاحقة؛ نقل `test_production.js`/`test_rider_edit_trip.js` (يضربان prod عبر HTTP) إلى `scripts/` وإزالة `API_SECRET` الـ hardcoded منهما ومن `scripts/verify_syntax.js` (قراءة من env).
- [ ] **2.4 Catches خلفية** — `routes/user_routes.js` (4)، `routes/active_trip_routes.js` (2)، `tripRoutes.js` (2 فارغ + 8 `.catch(()=>{})`)، `driver_cleanup_cron.js` (2): log بمستوى مناسب بدون تغيير السلوك.
- [ ] **2.5 فهارس/N+1** — `models.js` (14 index/27 schema)، `dashboard_endpoints.js`, `collections_routes.js`, `driver_cleanup_cron.js`. `explain()` على Trip (status+riderId/driverId+createdAt)، User (role+isOnline+geo)، Notification/Chat؛ فهارس additive بـ background build.
- [ ] **2.6 Validation + deps** — `middleware/field_guards.js`, `middleware/upload_guard.js`, `image_upload.js`, `package.json`: `npm audit --omit=dev` (+ `package-lock.json` متجاهَل في `backend/.gitignore` ⇒ تثبيتات غير قابلة لإعادة الإنتاج)، multer 1.x→2.x (بعد قراءة الـ advisory)، schema validation (zod) على bodies الفلوس/auth فقط.
- [ ] **2.7 Catches Flutter** — `controllers/auth_controller.dart` (10+6)، `services/auth/auth_storage_helper.dart` (8+9)، `notification_service.dart` (7)، `controllers/app_controller.dart` (6): `if (kDebugMode) debugPrint` + معالجة محددة.
- [ ] **2.8 Analyzer** — (أ) 3 unused_import (`fix_status_reader.dart`, `fix_step_launcher.dart`, `notification_fix_dialog.dart`) + info `verify_otp_view.dart:13` ⇒ صفر؛ (ب) رفع التجاهل تدريجياً في `analysis_options.yaml` قاعدة قاعدة (empty_catches → unused_field/element). `deprecated_member_use` (201) تُعالج داخل batches الـ UI (لمسة واحدة لكل ملف).
- [ ] **2.9 مرونة الـ Socket** — `trip_socket_service.dart`, `socket_location_service.dart`, `communication_service.dart`, `websocket_notification_service.dart` (4 اتصالات مستقلة): backoff + إعادة الاشتراك بالـ rooms، `emitWithAck` للأحداث الحرجة (accept/rush/payment)، `clientMessageId` للشات. بدون دمج الخدمات ولا تغيير أسماء الأحداث.
- [ ] **2.10 نظافة** — `bt_smoke.tgz`، `.wget-hsts`، `ss/` (21 ملف) بعد التأكد أنها غير مرجعية؛ `unused_field/element` في الملفات الملموسة فقط.

## Phase 3 — UI/UX Craft (بدون كسر flows)
- [ ] **3.1 Tokens (additive، صفر تغيير بصري)** — جديد `lib/core/theme/app_colors.dart`, `app_spacing.dart` (شبكة 4/8), `app_text.dart` + ربط `lib/app.dart` (فيه dark refs). القيم = الأكثر استخداماً حالياً.
- [ ] **3.2 محفظة/دفع** — `views/driver/driver_wallet_view.dart` (30 fontSize/38 SizedBox/23 analyzer)، `utils/wallet/base_wallet_helper.dart`، `views/driver/driver_payment_confirmation_view.dart` (12 اتجاه فيزيائي): tokens + RTL + deprecated + الـ4 حالات.
- [ ] **3.3 شاشات التتبع** — `views/shared/trip_tracking_shared_widgets.dart` (1624 سطر)، `driver_trip_tracking_view.dart`, `rider_trip_tracking_view.dart`.
- [ ] **3.4 الرئيسية** — `views/driver/driver_home_view.dart` (2589 سطر؛ استخراج widgets فرعية داخل الأجزاء الملموسة فقط)، `driver_card_request_widgets.dart`, `views/rider/rider_home.dart`.
- [ ] **3.5 RTL sweep** (ميكانيكي، batches من 3–4 ملفات) — `EdgeInsets.only(left|right)`→`EdgeInsetsDirectional`، `Alignment.*Left/Right`، `Positioned(left|right)`، `TextAlign.left/right`. تبدأ بـ `trip_history_widgets.dart`, `report_trip_dialog.dart`.
- [ ] **3.6 حالات Loading/Empty/Error/Populated** — جديد `lib/widgets/state_views.dart` (skeleton مخصص بدون package، `AppEmptyState`، `AppErrorState(retry)`) ثم `rider_trip_history_view.dart`, `rider_ratings_screen.dart`, `common/trip_history_widgets.dart`.
- [ ] **3.7 كيبورد/لمس** — `keyboardDismissBehavior` + SafeArea + أهداف ≥48dp في `phone_auth_view.dart`, `verify_otp_view.dart`, `top_search_bar.dart`, `widgets/smart_balance_widget.dart`.
- [ ] **3.8 Polish** — `rush_confirm_sheet.dart`, `fare_display_section.dart`: انتقالات/haptics/optimistic UI. نصوص عربية ثابتة (مشروع أحادي اللغة) → لا طبقة l10n جديدة.

## Phase 4 — Store & Launch Readiness
- [ ] **4.1 Android build** — `android/app/build.gradle`, `proguard-rules.pro`, `gradle.properties`: فحص 16KB بـ `zipalign -c -P 16 -v 4` على release (FMTC/ObjectBox وغيره)؛ NDK r28+ فقط لو في كود native خاص بنا؛ تفعيل R8 + keep rules (Firebase, socket.io, flutter_local_notifications) واختبار release APK؛ `--obfuscate --split-debug-info` + رفع symbols لـ Crashlytics.
- [ ] **4.2 Edge-to-Edge/Back** — 4 ملفات `values*/styles.xml` (كلها `windowDrawsSystemBarBackgrounds=false`)، `MainActivity.kt`, `lib/app.dart`: تحقق على API 35/36؛ استبدال 7 `WillPopScope` بـ `PopScope`.
- [ ] **4.3 صلاحيات/Play** — `AndroidManifest.xml`: حذف `SYSTEM_ALERT_WINDOW` (`:30`، مخطط في `DOCS_PERMISSIONS_AND_AUTH_REFACTOR.md`)، تصريح Play لـ `USE_FULL_SCREEN_INTENT` (`:12`، Android 14+) و`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` (`:17`)، تأكيد Photo Picker في `image_picker`.
- [ ] **4.4 إغلاق Cleartext (بعد 1.9 + force-update)** — `network_security_config.xml` (cleartext للـ debug فقط عبر `src/debug/res/xml`)، `ios/Runner/Info.plist` (حذف ATS exception + `NSContactsUsageDescription`)، `deploy/nginx_hardened.conf`, `lib/start_server.js` (`BIND_HOST=127.0.0.1`، إغلاق :3000/:8090 خارجياً).
- [ ] **4.5 iOS Privacy** — جديد `ios/Runner/PrivacyInfo.xcprivacy` (required-reason APIs: UserDefaults/file timestamp… + data types: location, phone, device id) + تسجيله في `project.pbxproj`. ⚠️ لا يمكن التحقق من Xcode 26 على Windows.
- [ ] **4.6 حذف الحساب (تحقق شامل)** — `account_deletion_service.dart`, `backend/routes/user_routes.js:100`, `lib/account_anonymizer.js`, الـ drawers/settings: rider + driver، رصيد/رحلات معلّقة، حذف Firebase Auth user وFCM token؛ صفحة ويب لطلب الحذف لـ Play Data Safety.
- [ ] **4.7 جاهزية الـ backend** — `routes/system_routes.js:6` (`/health` يفحص Mongo/Redis بـ timeout ويرجع 503)، `middleware/terminal_handlers.js:15` (إضافة SIGINT + `io.close` + إغلاق mongoose + إيقاف cron + مؤقت خروج قسري)، `pm2.config.js` (`kill_timeout`)، `lib/start_server.js`.
- [ ] **4.8 Release checklist** (بدون كود) — `flutter build appbundle --release`، Play pre-launch report، `node --check` + `npm audit`، اختبار API 36 + جهاز ضعيف.

## أسئلة مطلوبة منك (لا تمنع Batch 1.1)
1. على الـ VPS: `grep -E '^(AUTH_MODE|CORS_STRICT|ADMIN_LEGACY_MODE|LOG_REQUESTS|BIND_HOST)=' backend/.env` (للـ 1.7).
2. Mongo standalone أم replica set؟ (`rs.status()`) — يحدد transaction أو سجل تعويض في 1.1.
3. أقدم نسخة تطبيق لسه شغالة + قيمة `min_supported_version` الحالية؟ (تحدد توقيت 1.6/1.7/4.4).
4. هل `android/app/jks__debugging` هو keystore الـ release؟ وبيبني iOS على أي جهاز (Mac/CI)؟
