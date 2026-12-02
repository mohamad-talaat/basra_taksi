import 'dart:async';
import 'dart:convert';

import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/main.dart' show logger;
import 'package:basra_taksi/services/auth/secure_session_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';
import 'package:basra_taksi/services/shared_http_client.dart';
import 'package:basra_taksi/utils/safe_log.dart';

/// Outcome of a silent session renewal.
enum SessionRenewal {
  /// A usable JWT already existed.
  fresh,

  /// A new JWT was issued and stored.
  renewed,

  /// No Firebase session (or no signed-in account yet): nothing to renew from.
  noSession,

  /// The server refused the Firebase identity (revoked/disabled): the session is invalid.
  rejected,

  /// The account is banned/deleted (403): keep the app state and do not retry.
  blocked,

  /// Network/server hiccup: keep the session and try again later.
  unavailable;

  bool get sessionLost => this == noSession || this == rejected;
}

typedef _Claims = ({int? exp, String? uid});

/// Single owner of the Node.js JWT lifecycle: secure storage (with a one-time migration of
/// legacy GetStorage copies), silent renewal and the headers every backend call must send.
///
/// - `x-api-key` is always sent (old backends and the legacy guard still depend on it);
///   `Authorization: Bearer <jwt>` is added whenever a usable JWT exists.
/// - An expired or foreign JWT is never sent: it would turn a legacy request into a 401.
/// - Silent minting only happens for an account that is already signed in (`is_logged_in`),
///   so a brand-new sign-up never gets a server-side user created behind the app's back.
class SessionAuth {
  SessionAuth._();

  static const _renewWindow = Duration(days: 7);
  static const _expirySkew = Duration(minutes: 2);
  static const _waitForRenewal = Duration(seconds: 5);
  static const _failureCooldown = Duration(minutes: 1);
  static const _forcedCooldown = Duration(seconds: 20);
  static const _requestTimeout = Duration(seconds: 10);
  static const _legacyJwtKeys = ['node_jwt', 'jwt', 'auth_token', 'jwt_token'];

  static Future<SessionRenewal>? _inFlight;
  static bool _legacyChecked = false;
  static DateTime _cooldownUntil = DateTime.fromMillisecondsSinceEpoch(0);
  static DateTime _lastRenewedAt = DateTime.fromMillisecondsSinceEpoch(0);
  static SessionRenewal _lastFailure = SessionRenewal.unavailable;
  static final _tokenChanges = StreamController<String>.broadcast();

  /// Emits every JWT that was just issued/renewed (long-lived clients such as sockets listen
  /// to re-authenticate without polling).
  static Stream<String> get tokenChanges => _tokenChanges.stream;

  /// The Firebase uid a JWT was issued for (null when it cannot be parsed).
  static String? uidOf(String jwt) => _claims(jwt)?.uid;

  static bool get _silentAllowed =>
      GetStorage().read<bool>('is_logged_in') == true;

  /// Headers for any backend call. Pass `json: false` for GET/DELETE/multipart requests.
  static Future<Map<String, String>> headers({bool json = true}) async {
    // No usable Node JWT yet (first sign-in: lookup/save of the user happens BEFORE the JWT
    // handshake, which must not run earlier or firebase-login would upsert a `rider` record):
    // the backend's identifyToken() also accepts the Firebase ID token, so AUTH_MODE=enforce
    // never rejects those first calls.
    final jwt = await validJwt() ?? await _firebaseBearer();
    return {
      if (json) 'Content-Type': 'application/json',
      'x-api-key': BackendConfig.apiSecret.trim(),
      if (jwt != null) 'Authorization': 'Bearer $jwt',
    };
  }

  static Future<String?> _firebaseBearer() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    try {
      return await _idToken(user, false);
    } catch (e) {
      if (kDebugMode) logger.w('Firebase bearer unavailable: $e');
      return null;
    }
  }

  /// A JWT that is safe to send right now, or null (the request then goes out as a legacy one).
  static Future<String?> validJwt() async {
    final jwt = await _readJwt();
    final claims = jwt == null ? null : _claims(jwt);
    if (jwt != null && claims != null && _isUsable(claims)) {
      if (_needsRefresh(claims)) unawaited(ensureSession());
      return jwt;
    }

    if (!_silentAllowed) return null;
    final outcome = await ensureSession().timeout(
      _waitForRenewal,
      onTimeout: () => SessionRenewal.unavailable,
    );
    final usable =
        outcome == SessionRenewal.renewed || outcome == SessionRenewal.fresh;
    return usable ? _readJwt() : null;
  }

  /// Makes sure a usable JWT exists, renewing it silently (`/refresh`, then `firebase-login`
  /// from the persisted Firebase session). Concurrent callers share one network attempt.
  /// [force] = the server just answered 401, so renew even if the token looks valid.
  static Future<SessionRenewal> ensureSession({bool force = false}) async {
    final running = _inFlight;
    if (running != null) {
      final shared = await running;
      if (!force || shared != SessionRenewal.fresh) return shared;
    }

    final now = DateTime.now();
    if (force && now.difference(_lastRenewedAt) < _forcedCooldown) {
      return SessionRenewal.renewed;
    }
    if (now.isBefore(_cooldownUntil)) return _lastFailure;

    final run = _renew(force: force);
    _inFlight = run;
    try {
      final result = await run;
      _remember(result);
      return result;
    } finally {
      if (identical(_inFlight, run)) _inFlight = null;
    }
  }

  /// True when the JWT was renewed, i.e. replaying the 401 request once is worthwhile.
  static Future<bool> renewedAfterUnauthorized() async =>
      await ensureSession(force: true) == SessionRenewal.renewed;

  /// Interactive handshake right after a successful sign-in: always trades a fresh Firebase
  /// ID token for a JWT, whatever `is_logged_in` says.
  static Future<bool> establish(User user, {String? fcmToken}) async {
    final result =
        await _firebaseLogin(user, forceIdToken: true, fcmToken: fcmToken);
    if (result != SessionRenewal.renewed) return false;

    _lastRenewedAt = DateTime.now();
    if (fcmToken != null) await SecureSessionService.saveFcmToken(fcmToken);
    return true;
  }

  // -- renewal -----------------------------------------------------------------------------

  static Future<SessionRenewal> _renew({required bool force}) async {
    try {
      // Cold start from a trip push: Firebase may not have restored the persisted user yet.
      final user = FirebaseAuth.instance.currentUser ??
          await FirebaseAuth.instance
              .authStateChanges()
              .first
              .timeout(const Duration(seconds: 3), onTimeout: () => null);
      if (user == null || !_silentAllowed) return SessionRenewal.noSession;

      final jwt = await _readJwt();
      final claims = jwt == null ? null : _claims(jwt);
      if (jwt != null && claims != null && _isUsable(claims)) {
        if (!force && !_needsRefresh(claims)) return SessionRenewal.fresh;

        final refreshed = await _post('/api/auth/refresh', jwt: jwt);
        final token = refreshed?.body['token'];
        if (refreshed?.status == 200 && token is String && token.isNotEmpty) {
          await _store(token);
          return SessionRenewal.renewed;
        }
        final status = refreshed?.status ?? 0;
        if (status == 0 || status == 429 || status >= 500) {
          // Network/server hiccup: a still-valid token keeps working until it really expires.
          return SessionRenewal.unavailable;
        }
        // 401/403: the token is no longer accepted -> prove the identity with Firebase below.
      }
      return await _firebaseLogin(user);
    } catch (e) {
      if (kDebugMode) logger.w('SessionAuth renewal failed: $e');
      return SessionRenewal.unavailable;
    }
  }

  static Future<SessionRenewal> _firebaseLogin(
    User user, {
    bool forceIdToken = false,
    String? fcmToken,
  }) async {
    final fcm = fcmToken ?? await _cachedFcmToken();

    Future<({int status, Map<String, dynamic> body})?> login(
        String idToken) =>
        _post('/api/auth/firebase-login',
            body: {'idToken': idToken, 'fcmToken': fcm});

    var idToken = await _idToken(user, forceIdToken);
    if (idToken == null) return SessionRenewal.unavailable;

    var response = await login(idToken);
    if (response?.status == 401 && !forceIdToken) {
      // The cached ID token was stale or revoked: one more try with a fresh one.
      idToken = await _idToken(user, true);
      if (idToken == null) return SessionRenewal.unavailable;
      response = await login(idToken);
    }
    if (response == null) return SessionRenewal.unavailable;

    final token = response.body['token'];
    if (response.status == 200 && token is String && token.isNotEmpty) {
      await _store(token);
      return SessionRenewal.renewed;
    }
    return switch (response.status) {
      401 => SessionRenewal.rejected,
      403 => SessionRenewal.blocked,
      _ => SessionRenewal.unavailable,
    };
  }

  static void _remember(SessionRenewal result) {
    switch (result) {
      case SessionRenewal.renewed:
        _lastRenewedAt = DateTime.now();
        _cooldownUntil = DateTime.fromMillisecondsSinceEpoch(0);
      case SessionRenewal.fresh:
      case SessionRenewal.noSession:
        break;
      case SessionRenewal.rejected:
      case SessionRenewal.blocked:
      case SessionRenewal.unavailable:
        _lastFailure = result;
        _cooldownUntil = DateTime.now().add(_failureCooldown);
    }
  }

  // -- storage -----------------------------------------------------------------------------

  static Future<String?> _readJwt() async {
    try {
      final stored = await SecureSessionService.getJwt();
      if (_legacyChecked) return stored;
      _legacyChecked = true;
      return stored ?? await _migrateLegacyJwt();
    } catch (_) {
      return null;
    }
  }

  /// One-time move of a plaintext JWT left in GetStorage by older builds into secure storage.
  /// Only values that really parse as a JWT are touched; the plaintext copy never survives.
  static Future<String?> _migrateLegacyJwt() async {
    final box = GetStorage();
    String? migrated;
    for (final key in _legacyJwtKeys) {
      final value = box.read(key);
      if (value is! String) continue;
      final claims = _claims(value);
      if (claims == null) continue;
      if (migrated == null && _isUsable(claims)) migrated = value;
      await box.remove(key);
    }
    if (migrated != null) await SecureSessionService.saveJwt(migrated);
    return migrated;
  }

  static Future<void> _store(String token) async {
    await SecureSessionService.saveJwt(token);
    _tokenChanges.add(token);
  }

  static Future<String?> _cachedFcmToken() async {
    try {
      return await SecureSessionService.getFcmToken();
    } catch (_) {
      return null;
    }
  }

  // -- helpers -----------------------------------------------------------------------------

  static Future<String?> _idToken(User user, bool forceRefresh) async {
    try {
      return await user.getIdToken(forceRefresh);
    } catch (_) {
      return null;
    }
  }

  static Future<({int status, Map<String, dynamic> body})?> _post(
    String path, {
    String? jwt,
    Map<String, dynamic>? body,
  }) async {
    try {
      final response = await sharedHttp
          .post(
            Uri.parse('${BackendConfig.backendUrl}$path'),
            headers: {
              'Content-Type': 'application/json',
              'x-api-key': BackendConfig.apiSecret.trim(),
              if (jwt != null) 'Authorization': 'Bearer $jwt',
            },
            body: jsonEncode(body ?? const <String, dynamic>{}),
          )
          .timeout(_requestTimeout);

      Map<String, dynamic> decoded = const {};
      try {
        final parsed = jsonDecode(response.body);
        if (parsed is Map<String, dynamic>) decoded = parsed;
      } catch (err) { logSwallowed('session_auth._idToken', err); }
      return (status: response.statusCode, body: decoded);
    } catch (e) {
      if (kDebugMode) logger.w('SessionAuth $path failed: $e');
      return null;
    }
  }

  static _Claims? _claims(String jwt) {
    final parts = jwt.split('.');
    if (parts.length != 3) return null;
    try {
      final payload = jsonDecode(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      if (payload is! Map) return null;
      return (
        exp: (payload['exp'] as num?)?.toInt(),
        uid: payload['uid']?.toString(),
      );
    } catch (_) {
      return null;
    }
  }

  static bool _isUsable(_Claims claims) {
    final exp = claims.exp;
    if (exp != null) {
      final expiresAt = DateTime.fromMillisecondsSinceEpoch(exp * 1000);
      if (!expiresAt.isAfter(DateTime.now().add(_expirySkew))) return false;
    }
    final firebaseUid = FirebaseAuth.instance.currentUser?.uid;
    return firebaseUid == null ||
        claims.uid == null ||
        claims.uid == firebaseUid;
  }

  static bool _needsRefresh(_Claims claims) {
    final exp = claims.exp;
    if (exp == null) return false;
    final left = DateTime.fromMillisecondsSinceEpoch(exp * 1000)
        .difference(DateTime.now());
    return left < _renewWindow;
  }
}
