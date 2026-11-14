# Permissions, Notifications & Auth Refactor

Scope: fast login, simplified notification-optimisation dialog, native incoming-trip
notification + rush-mode ("أنا مستعجل") sync, and store-compliant account deletion.

All new files respect the 200-line limit from `CLAUDE.md`.

---

## 1. Architecture changes

### 1.1 Fast login & splash
| File | Role |
|---|---|
| `lib/services/auth/auth_navigation_service.dart` | Routing decisions. `navigateHome` (after login), `initialRoute` (splash, local-only), `reconcileActiveTrip` (background correction). |
| `lib/services/auth/auth_storage_helper.dart` | Session cache / login markers (extracted from `AuthController`) + `wipeAllLocalData()`. |
| `lib/controllers/auth_controller.dart` | Now thin delegates; `_hydrateSession` runs JWT handshake, FCM token, login-state save and socket room join in **one `Future.wait`** after navigation. |
| `lib/views/common/splash_view.dart` | No more `await checkActiveTrip()` (was up to 7 s). Navigates from cached state immediately. |

Behaviour:
- **Login:** `getUser` (the only blocking call) → `navigateHome` immediately → everything else hydrates in the background.
- **Driver gate:** if the session payload says `isApproved && isProfileComplete` the Captain goes straight to `DRIVER_HOME`. Otherwise `isProfileComplete` and `isDriverApproved` run **in parallel** (was sequential).
- **Splash:** route chosen from cached ids (`lastActiveTripId`, `lastActiveRiderTripId`, `paymentLock`). `reconcileActiveTrip` then asks the server in the background and only changes the route if the user is still on the screen splash chose and the cached hint was stale.

### 1.2 Notification optimisation dialog (`lib/services/notification/`)
```
notification_fix_dialog.dart          SmartNotificationFix (entry) + dialog shell
fix/fix_step.dart                     FixStep / StepStatus / DeviceSnapshot
fix/fix_status_reader.dart            reads REAL status of each step
fix/permission_gateway.dart           all OS / MethodChannel access
fix/fix_storage.dart                  rate limit + autostart bookkeeping
fix/fix_texts.dart                    user-facing copy
fix/notification_fix_controller.dart  lifecycle-aware state machine (WidgetsBindingObserver)
widgets/permission_step_tile.dart     shared row UI
widgets/notification_permission_tile.dart
widgets/full_screen_intent_tile.dart
widgets/battery_optimization_tile.dart
widgets/autostart_tile.dart
widgets/fix_dialog_header.dart / fix_dialog_footer.dart / fix_colors.dart
```
Rules enforced:
- One tap = one system screen. No intent cascades.
- On `AppLifecycleState.resumed` the real status is re-read; the dialog updates itself and auto-closes when done.
- Every wait is bounded (3 s re-check timeout, 4 s "screen never opened" guard) — no endless spinner.
- **Autostart is never reported as granted** (`StepStatus.unverified`). The step only exists when `AutostartIntentResolver.kt` finds a real OEM screen (Xiaomi/Redmi/Poco, Huawei/Honor, Vivo). Pixel, Samsung, Oppo, Realme, OnePlus never see it.
- Battery uses `ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` first; a second tap falls back to the battery list.
- `SYSTEM_ALERT_WINDOW` is gone (see §2). `notification_debug_screen.dart` stays but is `kDebugMode`-only.

### 1.3 Rush mode
| File | Change |
|---|---|
| `backend/lib/trip_rush_routes.js` | Single atomic + idempotent handler behind `/api/trips/activate-rush` and `/:tripId/apply-rush`. Fee comes from server settings only (the old `apply-rush` trusted a client-supplied `extraFee`). |
| `backend/tripRoutes.js` | Both old inline routes replaced by one `require` of the module above. |
| `lib/controllers/trip_controller.dart` | `applyRushMode()` mirrors the server response into `currentTrip`. |
| `lib/views/rider/rider_searching_view.dart` | Calls `tripController.applyRushMode()` instead of talking to `BackendService` directly. |
| `lib/controllers/driver_controller.dart` | `applyRushUpdate()` used by both the socket event and the FCM backup path; updates `currentTrip` and `tripRequests`. |
| `lib/views/shared/widgets/rush_fare_indicator.dart` | Reusable `Obx` widget bound to the live trip. |
| `lib/views/shared/widgets/trip_detail_row.dart` | Extracted row used by the indicator. |
| `lib/models/trip_model.dart` | `copyWith` no longer drops `isPlusTrip`, `discountAmount`, `originalFare`, ratings and comments (a rush update used to wipe them). |

`trip_rush_updated` payload: `{ tripId, isRush, newFare, fare, originalFare, rushActivatedAt, trip: {id,status,isRush,fare,originalFare,discountAmount,rushActivatedAt} }`.
It is emitted to every nearby driver room and to the rider's `user:<id>` room. Only a minimal trip view is broadcast (no rider PII).

---

## 2. Incoming trip notification (native)

Files: `MyFirebaseMessagingService.kt`, `TripNotificationBuilder.kt`, `RingtoneStopReceiver.kt`, `NativeTripIntentHandler` (Dart).
FCM message is data-only, high priority (`notifications_master.js`), so the service runs even when the app is killed.

| Device state | What happens |
|---|---|
| **Screen OFF or locked** | Wake lock + looping ringtone + notification with `setFullScreenIntent(...)`, channel `critical_v2` (`IMPORTANCE_MAX`), category `CALL`. The screen turns on and `MainActivity` (`showWhenLocked`/`turnScreenOn`) opens the trip screen. |
| **Screen ON, app in background** | Same notification **without** a full-screen intent: a heads-up banner with "قبول" / "رفض" actions, looping ringtone (45 s cap). |
| **App in foreground** | Heads-up banner; the ringtone stops when `MainActivity.onResume` runs. |
| **Android 14+ without full-screen permission** | The OS downgrades the full-screen intent to a heads-up banner; the optimisation dialog asks for the permission. |

Actions:
- Both actions are `PendingIntent.getActivity` (no trampoline, required on Android 12+) and bring `MainActivity` to the foreground with `trip_action = accept | decline` plus the original FCM extras.
- `MainActivity` forwards the extras (`onTripIntentReceived` warm / `getInitialTripIntent` cold). `NativeTripIntentHandler` opens `DRIVER_HOME`, refreshes pending requests, then calls `acceptTrip(tripId)` or `declineTrip(tripId)`.
- Swiping the notification away triggers `RingtoneStopReceiver` (stops the ringtone).
- `SYSTEM_ALERT_WINDOW` is not used or requested anywhere; the old direct-launch branch was deleted.

---

## 3. Account deletion

Client (`AccountDeletionService`, called from `AuthController._deleteAccountWithReauth`):
1. Require a fresh sign-in (`auth_time` < 4 min); otherwise re-authenticate (Google account chooser / Apple).
2. `DELETE /api/users/:uid` with a **fresh Firebase ID token**. The old call sent only `x-api-key`, which `requireStrongSelfOrAdmin` rejects with 401, so the backend delete never succeeded while the app reported success. If this step fails, nothing else is touched and the user can retry.
3. `FirebaseAuth.currentUser.delete()` (re-authenticates once on `requires-recent-login`).
4. `AuthStorageHelper.wipeAllLocalData()`: `GetStorage().erase()`, `SharedPreferences.clear()`, secure storage. The `app_installed` flag is re-set after the clear so the next account is not signed out by the fresh-install guard.
5. `_resetSessionState()` cancels subscriptions, disconnects the socket, signs out, resets Rx state, then routes to `USER_TYPE_SELECTION`.

Backend:
- `requireRecentFirebaseAuth(600)` (new, `auth_middleware.js`): self-deletion needs a Firebase token whose `auth_time` is within 10 minutes (admins exempt).
- `lib/account_anonymizer.js`: after the soft delete, irreversibly removes PII from the user document (`email`, `phone`, `profileImage`, `fcmToken`, location, documents, vehicle and plate fields, `additionalData`), sets `name` to a placeholder, scrubs `riderName/riderPhone/driverName/driverPhone/notes` on the user's trips, and deletes the referenced files under `uploads/`.
- Kept for bookkeeping: `uid`, `userType`, `balance`, counters, trips and transactions (without contact details).
- Failure of anonymisation returns 500 so the client can retry. Admin deletions only anonymise with `?anonymize=true`.
- User-state cache is invalidated (`invalidateUserStateCache`) so the deleted account is blocked immediately.

---

## 4. Verification checklist

### Fast login
- [ ] Cold start, signed in, no trip: home appears without waiting for the network (airplane mode on works too).
- [ ] Approved driver login goes straight to `DRIVER_HOME`; unapproved driver lands on profile completion.
- [ ] Rider with an active trip: opens tracking immediately; if the trip finished meanwhile, ends up on the rider home flow after the background check.
- [ ] Rider with a pending trip: reaches `RIDER_SEARCHING` after the background check.

### Notification dialog
- [ ] Pixel / Samsung / Realme / Oppo: no "التشغيل التلقائي" row.
- [ ] Xiaomi / Huawei / Vivo: row opens the real OEM screen and shows an info icon (never a green check) afterwards.
- [ ] Tap "إيقاف توفير الطاقة": the system dialog appears; on return the row turns green and the dialog closes by itself.
- [ ] Deny the prompt: the spinner stops and a hint appears; the next tap opens the battery list.

### Incoming trip
- [ ] Screen locked: screen wakes and the trip screen shows over the lock screen.
- [ ] Screen on in another app: heads-up with قبول / رفض and ringing; both bring the app to the foreground.
- [ ] Killed app: same as above (cold start path).
- [ ] Swipe the notification: ringtone stops.

### Rush mode
- [ ] Rider taps "أنا مستعجل": fare changes once even on double tap.
- [ ] An open driver request card and the driver's active-trip details show the rush row immediately, without restart.
- [ ] Discount/original fare survive the update.

### Account deletion
- [ ] Delete from the Captain and the Rider settings: after Google re-login the account is gone from Firebase Auth console.
- [ ] Mongo user document: `email`, `phone`, `profileImage`, documents are gone; `name` is the placeholder; uploaded files removed.
- [ ] Trips of that user no longer contain names / phones.
- [ ] Reinstall and log in with the same Google account: a brand-new account is created (no old data).
- [ ] Airplane mode during deletion: error message, account untouched, retry works.

---

## 5. Not verified yet
- `flutter build apk` could not be run on the development machine (Gradle daemon connection problem unrelated to the code), so the Kotlin changes (`TripNotificationBuilder.kt`, `RingtoneStopReceiver.kt`, `AutostartIntentResolver.kt`, `MainActivity.kt`, `MyFirebaseMessagingService.kt`) and the manifest merge are untested. `dart analyze lib`: 0 errors, 0 warnings; `node --check`: all touched backend files pass.
- Behaviour on real devices (full-screen intent on Android 14, OEM autostart screens) must be tested manually with the checklist above.
- The backend must be deployed with `lib/account_anonymizer.js`, `lib/trip_rush_routes.js`, `lib/trip_notification_text.js` and the updated `middleware/auth_middleware.js`, `lib/deps.js`, `routes/user_routes.js`, `tripRoutes.js`, `notifications_master.js`.
