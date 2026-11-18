import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// One keep-alive client for every backend call. The top-level `http.get/post` helpers open a
/// brand-new socket (TCP + TLS handshake, ~1s on a mobile link) per request; this reuses it.
final http.Client sharedHttp = IOClient(
  HttpClient()
    ..idleTimeout = const Duration(seconds: 30)
    ..connectionTimeout = const Duration(seconds: 10),
);
