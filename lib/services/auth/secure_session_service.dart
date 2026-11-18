import 'package:flutter_secure_storage/flutter_secure_storage.dart';


class SecureSessionService {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  static const _kJwt = 'node_jwt';
  static const _kFcm = 'fcm_token_cached';

  // In-memory copy: every request reads the JWT, and an Android Keystore read costs tens of ms.
  static String? _jwtCache;
  static bool _jwtCached = false;

  static Future<void> saveJwt(String token) async {
    await _storage.write(key: _kJwt, value: token);
    _jwtCache = token;
    _jwtCached = true;
  }

  static Future<String?> getJwt() async {
    if (_jwtCached) return _jwtCache;
    _jwtCache = await _storage.read(key: _kJwt);
    _jwtCached = true;
    return _jwtCache;
  }

  static Future<void> deleteJwt() async {
    _jwtCache = null;
    _jwtCached = false;
    await _storage.delete(key: _kJwt);
  }

  static Future<void> saveFcmToken(String token) =>
      _storage.write(key: _kFcm, value: token);

  static Future<String?> getFcmToken() => _storage.read(key: _kFcm);

  static Future<void> clearAll() async {
    _jwtCache = null;
    _jwtCached = false;
    await _storage.deleteAll();
  }
}
