import 'dart:async';

import 'package:basra_taksi/services/auth/session_auth.dart';
import 'package:socket_io_client/socket_io_client.dart' as IO;

/// Keeps one socket.io client authenticated with the live session JWT.
///
/// Create the socket with `disableAutoConnect()` and call [attach]: it loads the current JWT
/// into `socket.auth` and connects. After that it keeps the handshake fresh:
/// - every disconnect re-reads the JWT, so each automatic reconnect carries a valid token;
/// - a handshake rejected as `unauthorized` (socket.io never retries those) triggers a silent
///   session renewal and one reconnect with the new token;
/// - a token issued later (late sign-in, renewal) is used for the next handshake, and the
///   socket reconnects right away when it was connected anonymously or for another account.
///
/// Only a usable JWT is ever sent (`SessionAuth.validJwt`), so a legacy/anonymous session
/// still connects exactly as before (`AUTH_MODE=monitor`).
class SocketSessionAuth {
  SocketSessionAuth._(this._socket);

  static const _recoveryGap = Duration(seconds: 15);
  static const _stalledRetry = Duration(seconds: 60);

  final IO.Socket _socket;
  StreamSubscription<String>? _tokenSub;
  Timer? _retryTimer;
  String? _authToken;
  String? _connectedToken;
  bool _stalled = false;
  bool _recovering = false;
  bool _disposed = false;
  DateTime _lastRecovery = DateTime.fromMillisecondsSinceEpoch(0);

  static SocketSessionAuth attach(IO.Socket socket) {
    final binder = SocketSessionAuth._(socket);
    unawaited(binder._start());
    return binder;
  }

  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    unawaited(_tokenSub?.cancel());
    _tokenSub = null;
  }

  Future<void> _start() async {
    _socket.on('connect', (_) {
      _connectedToken = _authToken;
      _stalled = false;
      _retryTimer?.cancel();
    });
    _socket.on('disconnect', (_) => unawaited(_applyCurrentToken()));
    _socket.on('connect_error', (e) => unawaited(_onConnectError(e)));
    _tokenSub = SessionAuth.tokenChanges.listen(_onNewToken);

    await _applyCurrentToken();
    if (!_disposed) _socket.connect();
  }

  Future<void> _applyCurrentToken() async {
    final jwt = await SessionAuth.validJwt();
    if (!_disposed) _setAuth(jwt);
  }

  void _setAuth(String? jwt) {
    _authToken = jwt;
    _socket.auth = <String, dynamic>{if (jwt != null) 'token': jwt};
  }

  void _onNewToken(String token) {
    if (_disposed) return;
    final connectedWith = _connectedToken;
    _setAuth(token);

    final identityChanged = connectedWith == null ||
        SessionAuth.uidOf(connectedWith) != SessionAuth.uidOf(token);
    if (_stalled || (_socket.connected && identityChanged)) _reconnect();
  }

  Future<void> _onConnectError(dynamic error) async {
    if (_disposed || !error.toString().toLowerCase().contains('unauthorized')) {
      return;
    }
    _stalled = true;

    final now = DateTime.now();
    if (_recovering || now.difference(_lastRecovery) < _recoveryGap) return;
    _recovering = true;
    _lastRecovery = now;
    try {
      final rejected = _authToken;
      await SessionAuth.renewedAfterUnauthorized();
      final jwt = await SessionAuth.validJwt();
      if (_disposed) return;
      if (jwt != null && jwt != rejected) {
        _setAuth(jwt);
        _reconnect();
      } else {
        _scheduleRetry();
      }
    } finally {
      _recovering = false;
    }
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    _retryTimer = Timer(_stalledRetry, () {
      if (!_disposed && _stalled) unawaited(_onConnectError('unauthorized'));
    });
  }

  void _reconnect() {
    _stalled = false;
    _socket.disconnect();
    _socket.connect();
  }
}
