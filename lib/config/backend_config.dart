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

  // Legacy raw-IP cleartext host (ports :3000 / :8090). Kept reachable on the
  // VPS for old app versions only; new builds must never talk to it (AUDIT 1.9,
  // final closure in 4.4).
  static const String _legacyHost = '5.9.160.113';

  static bool _isLegacyCleartext(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && uri.scheme == 'http' && uri.host == _legacyHost;
  }

  static String get backendUrl {
    final saved = _storage.read<String>('backend_url');
    // A previous app version may have persisted the raw-IP HTTP url; migrate
    // it transparently to the HTTPS default instead of keeping cleartext.
    if (saved != null && saved.isNotEmpty && !_isLegacyCleartext(saved)) {
      return saved;
    }

    return _defaultVpsUrl;
  }

  static String get socketUrl => backendUrl;

  /// REST base (`<backend>/api`) shared by chat and other services.
  static String get apiBaseUrl => '$backendUrl/api';

  /// Self-hosted OSM tile template, served by nginx at `/tile/` on the HTTPS
  /// domain (proxied to the tile server on 127.0.0.1:8090).
  /// Override at build time: `--dart-define=TILE_URL=https://host/tile/{z}/{x}/{y}.png`.
  static const String _tileUrlEnv =
      String.fromEnvironment('TILE_URL', defaultValue: '');

  static String get tileUrlTemplate =>
      _tileUrlEnv.isNotEmpty ? _tileUrlEnv : '$_defaultVpsUrl/tile/{z}/{x}/{y}.png';

  /// Old cleartext tile endpoint. Used only as an automatic runtime fallback if
  /// the HTTPS `/tile/` route is not live yet (removed in 4.4).
  static const String legacyTileUrlTemplate =
      'http://$_legacyHost:8090/tile/{z}/{x}/{y}.png';

  /// True for any raw-IP cleartext tile url (e.g. pushed by remote map config).
  static bool isLegacyTileUrl(String url) => url.contains('$_legacyHost:8090');

  static bool get isBackendEnabled => true;

  static bool get isSocketEnabled {
    return _storage.read<bool>('use_socket') ?? true;
  }

  static bool get useFirebaseAsFallback => false;

  static bool get isOptimizedSystemActive => true;

  /// `x-api-key` app identifier (NOT an auth factor — real auth = JWT). It is
  /// injected at build time only and has no literal in source (AUDIT 1.6):
  ///   flutter run   --dart-define-from-file=env/secrets.json   (scripts/run_dev.ps1)
  ///   release build -> scripts/build_release.ps1
  static const String _apiSecretEnv = String.fromEnvironment('API_SECRET');

  static bool get hasApiSecret => _apiSecretEnv.trim().isNotEmpty;

  static bool _warnedMissingSecret = false;

  static String get apiSecret {
    if (!hasApiSecret && kDebugMode && !_warnedMissingSecret) {
      _warnedMissingSecret = true;
      debugPrint(
          '⚠️ API_SECRET is empty: the server will answer 401. Run with '
          '--dart-define-from-file=env/secrets.json (scripts/run_dev.ps1).');
    }
    return _apiSecretEnv;
  }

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
