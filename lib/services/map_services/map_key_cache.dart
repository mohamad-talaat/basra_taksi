import 'package:shared_preferences/shared_preferences.dart';
import 'package:basra_taksi/utils/safe_log.dart';

class MapKeyCache {
  static const String _lastWorkingKeyIndexKey = 'last_working_map_key_index';
  static const String _lastValidationTimeKey = 'last_key_validation_time';
  static const int _cacheValidityMinutes = 30;

  static Future<void> saveLastWorkingKey(int keyIndex) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_lastWorkingKeyIndexKey, keyIndex);
      await prefs.setInt(
          _lastValidationTimeKey, DateTime.now().millisecondsSinceEpoch);
    } catch (e) { logSwallowed('map_key_cache:14', e); }
  }

  static Future<int?> getLastWorkingKey() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keyIndex = prefs.getInt(_lastWorkingKeyIndexKey);
      final lastValidation = prefs.getInt(_lastValidationTimeKey);

      if (keyIndex == null || lastValidation == null) return null;

      final cacheAge = DateTime.now().millisecondsSinceEpoch - lastValidation;
      final isValid = cacheAge < (_cacheValidityMinutes * 60 * 1000);

      return isValid ? keyIndex : null;
    } catch (e) {
      return null;
    }
  }

  static Future<void> clearCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_lastWorkingKeyIndexKey);
      await prefs.remove(_lastValidationTimeKey);
    } catch (e) { logSwallowed('map_key_cache:39', e); }
  }
}
