import 'package:flutter_secure_storage/flutter_secure_storage.dart';


class SecureSessionService {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  static const _kJwt = 'node_jwt';
  static const _kFcm = 'fcm_token_cached';

  static Future<void> saveJwt(String token) =>
      _storage.write(key: _kJwt, value: token);

  static Future<String?> getJwt() => _storage.read(key: _kJwt);

  static Future<void> deleteJwt() => _storage.delete(key: _kJwt);

  static Future<void> saveFcmToken(String token) =>
      _storage.write(key: _kFcm, value: token);

  static Future<String?> getFcmToken() => _storage.read(key: _kFcm);

  static Future<void> clearAll() => _storage.deleteAll();
}
