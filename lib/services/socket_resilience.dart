import 'dart:async';

import 'package:basra_taksi/utils/safe_log.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

/// Shared reconnect policy for every socket in the app (audit 2.9):
/// exponential-ish backoff 1s -> 15s with jitter and effectively unlimited attempts
/// (the old 5/10 attempts left the app permanently offline after a long network drop).
extension ResilientSocketOptions on io.OptionBuilder {
  io.OptionBuilder resilient() => enableReconnection()
      .setReconnectionAttempts(1000000)
      .setReconnectionDelay(1000)
      .setReconnectionDelayMax(15000)
      .setRandomizationFactor(0.5);
}

/// Emits [event] and waits for the server's `{ok: bool}` ack, retrying (same payload) on timeout.
/// Only use with idempotent events (register / join). Returns true when the server confirmed.
/// An older server that sends no ack just times out: the event was still delivered, we return false.
Future<bool> emitWithAckRetry(
  io.Socket socket,
  String event,
  dynamic data, {
  Duration timeout = const Duration(seconds: 5),
  int retries = 2,
}) async {
  for (var attempt = 0; attempt <= retries; attempt++) {
    if (!socket.connected) return false;
    final done = Completer<bool?>();
    socket.emitWithAck(event, data, ack: (dynamic res) {
      if (done.isCompleted) return;
      done.complete(res is Map ? res['ok'] != false : true);
    });
    final result = await done.future.timeout(timeout, onTimeout: () => null);
    if (result != null) return result; // explicit ok / explicit denial: never retry a denial
    logSwallowed('socket.$event', 'no ack (attempt ${attempt + 1}/${retries + 1})');
    if (attempt < retries) {
      await Future.delayed(Duration(milliseconds: 500 * (1 << attempt)));
    }
  }
  return false;
}
