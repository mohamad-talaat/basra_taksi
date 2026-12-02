import 'dart:async';

import 'package:basra_taksi/main.dart' show logger;
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_tile_caching/flutter_map_tile_caching.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reduces a tile URL to its `/tile/{z}/{x}/{y}.png` path so a host or scheme
/// change (remote config, domain move) never invalidates the local cache.
/// Top-level on purpose: the bulk-download isolate needs a state-free callback.
String tileCacheKey(String url) {
  final i = url.indexOf('/tile/');
  return i < 0 ? url : url.substring(i);
}

class _Zone {
  const _Zone(
      this.south, this.west, this.north, this.east, this.minZoom, this.maxZoom);
  final double south;
  final double west;
  final double north;
  final double east;
  final int minZoom;
  final int maxZoom;
}

/// Quietly warms the local tile cache for Basra after the app has settled.
///
/// Budget: ~9,300 tiles (~65-75 MB: ~13-40 KB/tile at low zoom, ~6 KB at z17, ~4 KB at z18).
/// The z18 block covers only the city heart and is a quiet background top-up;
/// the previous plan was the whole-governorate zoom 12-16 rectangle (tens of
/// thousands of tiles).
/// The download runs in FMTC's own isolate with 2 workers and an ~8 tiles/s
/// cap, skips tiles already cached, pauses while offline and backs off for a
/// while when the connection starts failing, so it never competes with the
/// requests the rider/driver is actually waiting for.
class MapTilePreloader {
  MapTilePreloader._();

  /// Bump the suffix whenever [_plan] changes so existing installs re-run it
  /// (already cached tiles are skipped).
  static const String doneKey = 'map_basra_preload_v4_done';

  static const List<_Zone> _plan = [
    // Whole Basra metro overview (Zubair, Hartha, Abu Al-Khaseeb): ~650 tiles.
    _Zone(30.30, 47.55, 30.70, 48.00, 12, 14),
    // Urban core (Ashar, Maqil, Jumhuriya, Zubair road): ~550 tiles.
    _Zone(30.40, 47.68, 30.62, 47.92, 15, 15),
    // City heart street level: ~780 tiles.
    _Zone(30.46, 47.72, 30.58, 47.88, 16, 16),
    // Street level for the busiest core: ~1,200 tiles.
    _Zone(30.48, 47.76, 30.56, 47.85, 17, 17),
    // Building level for the city heart (Ashar, Maqil, Jumhuriya; tile server
    // renders up to z19): ~6,200 tiles x ~4 KB = ~25 MB. Keep in sync with
    // scripts/warm_tiles.mjs.
    _Zone(30.47, 47.75, 30.565, 47.855, 18, 18),
  ];

  static const int _parallelThreads = 2;
  static const int _tilesPerSecond = 8;
  static const int _failuresBeforeBackoff = 6;
  static const Duration _backoff = Duration(seconds: 90);

  static bool _running = false;

  static bool _isOffline(List<ConnectivityResult> r) =>
      r.isEmpty || r.every((c) => c == ConnectivityResult.none);

  static Future<bool> isDone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(doneKey) ?? false;
  }

  static Future<void> run({
    required FMTCStore store,
    required String urlTemplate,
  }) async {
    if (_running) return;
    _running = true;

    StreamSubscription<List<ConnectivityResult>>? connSub;
    Timer? backoffTimer;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(doneKey) ?? false) return;

      final connectivity = Connectivity();
      var offline = _isOffline(await connectivity.checkConnectivity());
      // Nothing to do without a network; the next app start retries.
      if (offline) return;

      var paused = false;

      void resumeIfAllowed() {
        if (!paused || offline || backoffTimer != null) return;
        paused = false;
        store.download.resume();
      }

      Future<void> pauseNow() async {
        if (paused) return;
        paused = true;
        await store.download.pause();
      }

      connSub = connectivity.onConnectivityChanged.listen((r) {
        offline = _isOffline(r);
        if (offline) {
          unawaited(pauseNow());
        } else {
          resumeIfAllowed();
        }
      });

      var incomplete = false;
      for (final zone in _plan) {
        final region = RectangleRegion(
          LatLngBounds(
            LatLng(zone.south, zone.west),
            LatLng(zone.north, zone.east),
          ),
        ).toDownloadable(
          minZoom: zone.minZoom,
          maxZoom: zone.maxZoom,
          options: TileLayer(
            urlTemplate: urlTemplate,
            userAgentPackageName: 'com.ns21arb',
          ),
        );

        if (kDebugMode) {
          final n = await store.download.countTiles(region);
          logger.d('🗺️ preload z${zone.minZoom}-${zone.maxZoom}: $n tiles');
        }

        final stream = store.download.startForeground(
          region: region,
          parallelThreads: _parallelThreads,
          maxBufferLength: 40,
          skipExistingTiles: true,
          skipSeaTiles: false,
          rateLimit: _tilesPerSecond,
          disableRecovery: true,
          maxReportInterval: const Duration(seconds: 2),
          urlTransformer: tileCacheKey,
        );

        var lastFailed = 0;
        var failedRequests = 0;
        await for (final p in stream.downloadProgress) {
          failedRequests = p.failedRequestTilesCount;
          final newFailures = failedRequests - lastFailed;
          lastFailed = failedRequests;
          if (newFailures >= _failuresBeforeBackoff &&
              !paused &&
              backoffTimer == null) {
            // Flaky/weak connection: step aside for a while.
            backoffTimer = Timer(_backoff, () {
              backoffTimer = null;
              resumeIfAllowed();
            });
            await pauseNow();
          }
        }
        if (failedRequests > 0) incomplete = true;
      }

      if (!incomplete) {
        await prefs.setBool(doneKey, true);
        if (kDebugMode) logger.d('✅ Basra tile preload finished');
      }
    } catch (e) {
      logSwallowed('map_tile_preloader:run', e);
    } finally {
      backoffTimer?.cancel();
      await connSub?.cancel();
      _running = false;
    }
  }
}
