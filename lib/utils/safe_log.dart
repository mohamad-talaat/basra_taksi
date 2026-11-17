import 'package:flutter/foundation.dart';

/// Records an intentionally-swallowed error (debug builds only, never in release).
/// Use instead of an empty catch {} so failures stay visible while developing
/// without changing runtime behaviour. Never pass tokens/PII as [error] context.
void logSwallowed(String where, Object error) {
  if (kDebugMode) debugPrint('[$where] swallowed: $error');
}
