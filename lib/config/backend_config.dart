import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';

class BackendConfig {
  static final _storage = GetStorage();

  static const String _env =
      String.fromEnvironment('ENV', defaultValue: 'prod');
  static bool get isDev => _env == 'dev';
  static bool get isProd => _env == 'prod';

  static const String _defaultVpsUrl = String.fromEnvironment(
    'VPS_URL',
    // تم تحديثه ليطابق دومين nip.io الجديد بدل البورت 3000 القديم
    defaultValue: 'https://5-9-160-113.nip.io',
  );

  static String get backendUrl {
    final saved = _storage.read<String>('backend_url');
    if (saved != null && saved.isNotEmpty) return saved;

    return _defaultVpsUrl;
  }

  static String get socketUrl => backendUrl;

  static bool get isBackendEnabled => true;

  static bool get isSocketEnabled {
    return _storage.read<bool>('use_socket') ?? true;
  }

  static bool get useFirebaseAsFallback => false;

  static bool get isOptimizedSystemActive => true;

  static const String _apiSecretEnv = String.fromEnvironment(
    'API_SECRET',
    defaultValue: 'BasraTaxi2025SecureKey32Chars',
  );

  static String get apiSecret => _apiSecretEnv;

  static const int requestTimeout = 10;
  static const int maxRetries = 2;

  static void enableVPS({String? customUrl}) {
    final url = customUrl ?? _defaultVpsUrl;
    _storage.write('backend_url', url);
    _storage.write('socket_url', url);
    _storage.write('use_backend', true);
    _storage.write('use_socket', true);

    if (kDebugMode) {
      debugPrint('✅ VPS Mode enabled: $url');
    }
  }

  static void setCustomUrl(String url) {
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      throw ArgumentError('URL must start with http:// or https://');
    }

    _storage.write('backend_url', url);
    _storage.write('socket_url', url);

    if (kDebugMode) {
      debugPrint('✅ Custom URL set: $url');
    }
  }

  static Map<String, dynamic> getStatus() {
    return {
      'environment': _env,
      'backend_url': backendUrl,
      'socket_url': socketUrl,
      'backend_enabled': isBackendEnabled,
      'socket_enabled': isSocketEnabled,
      'optimized_active': isOptimizedSystemActive,
    };
  }

  static void printStatus() {
    if (!kDebugMode) return;

    final status = getStatus();
    debugPrint('═══════════════════════════════════════');
    debugPrint('⚙️  Backend Configuration');
    debugPrint('═══════════════════════════════════════');
    debugPrint('Backend URL: ${status['backend_url']}');
    debugPrint('Backend: ✅ ALWAYS ON');
    debugPrint('Socket: ${status['socket_enabled'] ? '✅' : '❌'}');
    debugPrint('═══════════════════════════════════════');
  }
}
