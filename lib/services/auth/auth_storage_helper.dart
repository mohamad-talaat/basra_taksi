import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/services/auth/secure_session_service.dart';
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:get_storage/get_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Local persistence of the signed-in session (GetStorage cache + SharedPreferences flags).
class AuthStorageHelper {
  AuthStorageHelper._();

  static const _cachedUserKey = 'cached_user_data';
  static const _installedFlagKey = 'app_installed';

  static const _sessionKeys = [
    'is_logged_in',
    'user_id',
    'user_type',
    'user_name',
    'user_phone',
    'user_email',
    'user_profile_image',
    'selected_rider_type',
    'rider_opened_destination_once',
    _cachedUserKey,
  ];

  static void cacheUserData(Map<String, dynamic> data) {
    try {
      GetStorage().write(_cachedUserKey, sanitizeForStorage(data));
    } catch (e) { logSwallowed('storage.cacheUserData', e); }
  }

  static Map<String, dynamic>? loadCachedUserData(String uid) {
    try {
      final cached = GetStorage().read<Map>(_cachedUserKey);
      if (cached == null) return null;

      final map = Map<String, dynamic>.from(cached);
      final cachedUid = map['uid'] ?? map['_id'] ?? map['id'];
      return cachedUid.toString() == uid ? map : null;
    } catch (_) {
      return null;
    }
  }

  /// Persists the lightweight session markers; a null user clears them instead.
  static Future<void> saveLoginState(UserModel? user) async {
    if (user == null) return clearLoginState();

    try {
      final box = GetStorage();
      box.write('is_logged_in', true);
      box.write('user_id', user.id);
      box.write('current_user_id', user.id);
      box.write('user_type', user.userType.toString());
      box.write('user_name', user.name);
      box.write('user_phone', user.phone);
      if (user.email.isNotEmpty) box.write('user_email', user.email);
      if (user.profileImage != null) box.write('user_profile_image', user.profileImage!);
    } catch (e) { logSwallowed('storage.saveUserBasics', e); }
  }

  static Future<void> clearLoginState() async {
    try {
      final box = GetStorage();
      for (final key in _sessionKeys) {
        await box.remove(key);
      }
    } catch (e) { logSwallowed('storage.clearSession', e); }
  }

  /// Account deletion / hard reset: nothing about the user may survive on the device.
  static Future<void> wipeAllLocalData() async {
    try {
      await GetStorage().erase();
    } catch (e) { logSwallowed('storage.wipe.getStorage', e); }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      // Without this flag the next launch would treat the device as a fresh install and
      // sign out whoever logs in next.
      await prefs.setBool(_installedFlagKey, true);
    } catch (e) { logSwallowed('storage.wipe.prefs', e); }
    try {
      await SecureSessionService.clearAll();
    } catch (e) { logSwallowed('storage.wipe.secure', e); }
  }

  /// Converts Firestore/backend values (Timestamps, DateTimes, ...) into JSON-safe data.
  static dynamic sanitizeForStorage(dynamic value) {
    if (value == null) return null;
    if (value is String || value is num || value is bool) return value;
    if (value is DateTime) return value.toIso8601String();

    // Containers first: probing them with dynamic `.toDate` / `.toIso8601String()` throws and
    // floods the log with [storage.sanitize.*] swallowed for every nested map/list.
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), sanitizeForStorage(v)));
    }
    if (value is List) return value.map(sanitizeForStorage).toList();

    try {
      final dynamic v = value;
      if (v.toDate != null) return (v.toDate() as DateTime).toIso8601String();
    } catch (e) { logSwallowed('storage.sanitize.toDate', e); }

    try {
      final dynamic v = value;
      return v.toIso8601String() as String;
    } catch (e) { logSwallowed('storage.sanitize.toIso', e); }

    return value.toString();
  }
}
