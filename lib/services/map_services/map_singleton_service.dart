import 'dart:async';
import 'dart:io';

import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/services/map_services/map_config_sync.dart';
import 'package:basra_taksi/services/map_services/map_key_cache.dart';
import 'package:basra_taksi/services/map_services/map_tile_preloader.dart';
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_tile_caching/flutter_map_tile_caching.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/retry.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../main.dart';

class MapTilerKeyManager {
  static List<String> _apiKeys = <String>[]; // keys arrive via remote config only - never hardcode
  static int _currentKeyIndex = 0;
  static bool _isInitialized = false;
  static final Map<String, int> _keyFailCount = {};
  static int _maxFailsBeforeSwitch = 3;
  static bool _autoSwitchEnabled = true;

  static String _mapTilerBaseUrl =
      'https://api.maptiler.com/maps/basic-v2/{z}/{x}/{y}.png';

  // Private self-hosted OSM tile server (VPS), served over HTTPS by nginx at
  // /tile/ (AUDIT 1.9). Cleartext :8090 fallback removed in 4.4.
  static String _osmUrl = BackendConfig.tileUrlTemplate;

  static Future<void> initialize() async {
    if (_isInitialized) return;

    final cachedKeyIndex = await MapKeyCache.getLastWorkingKey();
    if (cachedKeyIndex != null && cachedKeyIndex < _apiKeys.length) {
      _currentKeyIndex = cachedKeyIndex;
    }
    _isInitialized = true;
  }

  static void updateConfiguration({
    List<String>? apiKeys,
    String? mapTilerUrl,
    String? osmUrl,
    int? maxFails,
    bool? autoSwitch,
    int? activeIndex,
  }) {
    if (apiKeys != null && apiKeys.isNotEmpty) {
      _apiKeys = apiKeys.where((k) => k.isNotEmpty).toList();
    }
    if (mapTilerUrl != null) _mapTilerBaseUrl = mapTilerUrl;

    if (osmUrl != null) {
      // MapTiler urls and remote-config raw-IP cleartext urls are routed to the
      // private HTTPS tile endpoint.
      if (osmUrl.contains('api.maptiler.com') ||
          BackendConfig.isLegacyTileUrl(osmUrl) ||
          osmUrl.contains('tile.openstreetmap.org')) {
        _osmUrl = BackendConfig.tileUrlTemplate;
      } else {
        _osmUrl = osmUrl;
      }
    }

    if (maxFails != null) _maxFailsBeforeSwitch = maxFails;
    if (autoSwitch != null) _autoSwitchEnabled = autoSwitch;
    if (activeIndex != null && activeIndex < _apiKeys.length) {
      _currentKeyIndex = activeIndex;
    }
  }

  static String getCurrentKey() {
    if (_apiKeys.isEmpty) return '';
    return _apiKeys[_currentKeyIndex];
  }

  static String switchToNextKey() {
    if (_apiKeys.isEmpty || !_autoSwitchEnabled) return getCurrentKey();

    _currentKeyIndex = (_currentKeyIndex + 1) % _apiKeys.length;

    return getCurrentKey();
  }

  static void reportFailure(String error) {
    if (!_autoSwitchEnabled) return;

    final currentKey = getCurrentKey();
    final currentIndex = _currentKeyIndex;
    _keyFailCount[currentKey] = (_keyFailCount[currentKey] ?? 0) + 1;

    if (_keyFailCount[currentKey]! >= _maxFailsBeforeSwitch) {
      switchToNextKey();
      _keyFailCount[currentKey] = 0;
    }

    _reportToFirebase(currentIndex, false, error);
  }

  static void reportSuccess() {
    final currentKey = getCurrentKey();
    final currentIndex = _currentKeyIndex;
    _keyFailCount[currentKey] = 0;

    MapKeyCache.saveLastWorkingKey(currentIndex);

    _reportToFirebase(currentIndex, true, null);
  }

  static void _reportToFirebase(int keyIndex, bool success, String? error) {
    Future.microtask(() async {
      try {} catch (e) { logSwallowed('map_singleton_service:126', e); }
    });
  }

  static String getMapTilerUrl() {
    final key = getCurrentKey();

    if (_mapTilerBaseUrl.contains('{key}')) {
      return _mapTilerBaseUrl.replaceAll('{key}', key);
    }

    if (_mapTilerBaseUrl.contains('openstreetmap.org')) {
      return _mapTilerBaseUrl;
    }

    final separator = _mapTilerBaseUrl.contains('?') ? '&' : '?';
    return '$_mapTilerBaseUrl${separator}key=$key';
  }

  static String getOsmUrl() => _osmUrl;

  static void resetToOSM() {
    _osmUrl = BackendConfig.tileUrlTemplate;
  }

  static Map<String, dynamic> getStatus() => {
        'currentKeyIndex': _currentKeyIndex + 1,
        'totalKeys': _apiKeys.length,
        'activeKeys': _apiKeys.where((k) => k.isNotEmpty).length,
        'autoSwitchEnabled': _autoSwitchEnabled,
        'failThreshold': _maxFailsBeforeSwitch,
      };
}

/// Night-mode filter for the light OSM tiles: invert + hue-rotate(180°) keeps
/// hues (water stays bluish, parks greenish, labels stay legible), then the
/// result is scaled into a dark-slate range matching `AppPalette.dark.surface`
/// so the map never goes pure black / pure white.
const ColorFilter _darkTilesFilter = ColorFilter.matrix(<double>[
  0.471, -1.173, -0.118, 0, 229, //
  -0.349, -0.353, -0.118, 0, 236, //
  -0.349, -1.173, 0.702, 0, 247, //
  0, 0, 0, 1, 0, //
]);

/// Applied ONCE around the whole TileLayer (not per tile) so low-end devices
/// pay for a single filter pass per frame instead of one per visible tile.
Widget _themedTiles(bool isDark, Widget layer) => isDark
    ? ColorFiltered(colorFilter: _darkTilesFilter, child: layer)
    : layer;

class MapService extends GetxService {
  static MapService get to => Get.find();

  static const FMTCStore _cacheStore = FMTCStore('mapCache');
  final RxBool _cacheReady = false.obs;
  bool get _isInitialized => _cacheReady.value;
  bool _disposed = false;

  /// One persistent keep-alive HTTP client for every tile request. Creating a
  /// provider/client per widget build (the old behaviour) opened a new
  /// connection each time and made flutter_map reload every visible tile on
  /// each marker/camera update.
  ///
  /// Wrapped in [RetryClient]: a tile that fails once (timeout / 5xx / reset on
  /// a weak link) is retried with a short back-off instead of staying grey until
  /// the user pans away (flutter_map never re-requests a failed tile by itself).
  late final http.Client _tileHttpClient = RetryClient(
    IOClient(HttpClient()
      ..userAgent = null
      ..connectionTimeout = const Duration(seconds: 10)
      ..idleTimeout = const Duration(seconds: 60)
      ..maxConnectionsPerHost = 12),
    retries: 3,
    when: (r) => r.statusCode >= 500 || r.statusCode == 429,
    whenError: (e, _) => true,
    delay: (i) => Duration(milliseconds: 350 * (i + 1)),
  );

  // Built once: identity/hash must stay stable across rebuilds (see FMTC docs).
  late final FMTCTileProvider _cachedTiles = FMTCTileProvider(
    stores: const {'mapCache': BrowseStoreStrategy.readUpdateCreate},
    loadingStrategy: BrowseLoadingStrategy.cacheFirst,
    recordHitsAndMisses: false,
    cachedValidDuration: const Duration(days: 90),
    urlTransformer: tileCacheKey,
    httpClient: _tileHttpClient,
  );
  late final NetworkTileProvider _networkTiles =
      NetworkTileProvider(httpClient: _tileHttpClient);


  static const LatLng _basraCenter = LatLng(30.5085, 47.7835);
  static const double _basraRadius = 50.0;

  static final LatLngBounds _basraBounds = LatLngBounds(
    const LatLng(29.9, 47.4),
    const LatLng(30.9, 48.2),
  );

  int _consecutiveFailures = 0;
  static const int _maxConsecutiveFailures = 3;

  @override
  Future<void> onInit() async {
    super.onInit();

    await MapTilerKeyManager.initialize();

    MapTilerKeyManager.resetToOSM();

    await _initCache();

    await smartCleanup();

    // Remote config is best-effort: nothing on screen waits for the network.
    unawaited(MapConfigSync.initialize());

    _scheduleBackgroundPreload();
  }

  @override
  void onClose() {
    _disposed = true;
    MapConfigSync.dispose();
    super.onClose();
  }

  final RxString _currentSource = 'osm'.obs;

  void forceMapUpdate() {
    if (_currentSource.value == 'maptiler') {
      _currentSource.refresh();
    }
  }

  Future<Map<String, dynamic>> getCacheStats() async {
    if (!_isInitialized) {
      return {
        'size': '0 MB',
        'tiles': 0,
        'initialized': false,
      };
    }

    try {
      final size = await _cacheStore.stats.size;
      final tileCount = await _cacheStore.stats.length;

      return {
        'size': '${(size / (1024 * 1024)).toStringAsFixed(2)} MB',
        'tiles': tileCount,
        'initialized': true,
        'storeName': _cacheStore.storeName,
      };
    } catch (e) {
      return {
        'size': '0 MB',
        'tiles': 0,
        'initialized': false,
        'error': e.toString(),
      };
    }
  }

  static bool isLocationAllowed(LatLng location) {
    if (location.latitude < _basraBounds.south ||
        location.latitude > _basraBounds.north ||
        location.longitude < _basraBounds.west ||
        location.longitude > _basraBounds.east) {
      return false;
    }

    final distance = Geolocator.distanceBetween(
          _basraCenter.latitude,
          _basraCenter.longitude,
          location.latitude,
          location.longitude,
        ) /
        1000;

    return distance <= _basraRadius;
  }

  static Future<bool> checkCurrentLocation() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );
      final userLocation = LatLng(position.latitude, position.longitude);
      return isLocationAllowed(userLocation);
    } catch (e) {
      return false;
    }
  }

  Future<void> _initCache() async {
    if (_cacheReady.value) return;

    // main.dart already initialises the FMTC backend. A second initialise()
    // throws RootAlreadyInitialised, which used to flip this whole service to
    // "cache disabled" so every tile came straight from the network.
    try {
      await FMTCObjectBoxBackend().initialise();
    } catch (e) {
      logSwallowed('map_singleton_service:initCache(backend)', e);
    }

    try {
      await _cacheStore.manage.create();
      _cacheReady.value = true;
    } catch (e) {
      logSwallowed('map_singleton_service:initCache(store)', e);
    }
  }

  void _switchToOSM() {
    _currentSource.value = 'osm';
    _consecutiveFailures = 0;
    logger.i('✅ تم التحويل لـ OSM - URL: ${MapTilerKeyManager.getOsmUrl()}');
  }

  Widget buildOptimizedMap({
    required MapController controller,
    required LatLng initialCenter,
    required List<Marker> markers,
    List<Polyline> polylines = const [],
    List<CircleMarker> circles = const [],
    double initialZoom = 15.0,
    double minZoom = 4.0,
    double maxZoom = 20.0,
    Function(MapCamera camera, bool gesture)? onPositionChanged,
    VoidCallback? onUserGesture,
  }) {
    return Obx(() {
      final bool useMapTiler = _currentSource.value == 'maptiler';
      final String urlTemplate = useMapTiler
          ? MapTilerKeyManager.getMapTilerUrl()
          : MapTilerKeyManager.getOsmUrl();
      final TileProvider tileProvider =
          _cacheReady.value ? _cachedTiles : _networkTiles;

      return Builder(builder: (context) {
      final bool isDark = Theme.of(context).brightness == Brightness.dark;
      return FlutterMap(
        mapController: controller,
        options: MapOptions(
          backgroundColor:
              isDark ? const Color(0xFF141B26) : const Color(0xFFE0E0E0),
          initialCenter: initialCenter,
          initialZoom: initialZoom,
          minZoom: minZoom,
          maxZoom: maxZoom,
          interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
          ),
          onMapEvent: (event) {
            if (_isUserGestureSource(event.source)) onUserGesture?.call();
            if (event is MapEventMoveEnd) {
              final isGesture = event.source == MapEventSource.onDrag ||
                  event.source == MapEventSource.doubleTap ||
                  event.source ==
                      MapEventSource.doubleTapZoomAnimationController ||
                  event.source == MapEventSource.flingAnimationController ||
                  event.source == MapEventSource.interactiveFlagsChanged;
              onPositionChanged?.call(event.camera, isGesture);
            }
          },
        ),
        children: [
          _themedTiles(isDark, TileLayer(
            urlTemplate: urlTemplate,
            userAgentPackageName: 'com.ns21arb',
            keepBuffer: 2,
            panBuffer: 1,
            maxNativeZoom: 19, // server renders z19; z20 only stretches the z19 tile (never grey offline)
            evictErrorTileStrategy: EvictErrorTileStrategy.notVisibleRespectMargin,
            tileProvider: tileProvider,
            errorTileCallback: (tile, error, stackTrace) {
              if (useMapTiler &&
                  error.toString().contains(RegExp(r'403|429|401'))) {
                _consecutiveFailures++;

                if (_consecutiveFailures >= _maxConsecutiveFailures) {
                  if (_currentSource.value != 'osm') {
                    _switchToOSM();
                    Get.snackbar(
                      '⚠️ تنبيه',
                      'تم التحويل لخرائط OSM المجانية',
                      snackPosition: SnackPosition.BOTTOM,
                      duration: const Duration(seconds: 2),
                      backgroundColor: Colors.orange.withOpacity(0.8),
                      colorText: Colors.white,
                    );
                  }
                } else {
                  MapTilerKeyManager.reportFailure(error.toString());
                  Future.delayed(
                      const Duration(milliseconds: 200), forceMapUpdate);
                }
              } else if (!useMapTiler) {
                // Private VPS tile server failure — log the real reason
                // (connection refused/TLS/404/etc.) instead of a blank map.
                logger.e(
                  '❌ فشل تحميل بلاطة من السيرفر الخاص | z=${tile.coordinates.z} '
                  'x=${tile.coordinates.x} y=${tile.coordinates.y} | URL: $urlTemplate | error: $error',
                );
              }
            },
          )),
          if (circles.isNotEmpty) CircleLayer(circles: circles),
          if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
          if (markers.isNotEmpty) MarkerLayer(markers: markers, rotate: false),
          // Collapsed to a small (i) icon; tapping it shows the OSM credit
          // required by the ODbL licence. The package's own "flutter_map"
          // label is switched off.
          RichAttributionWidget(
            showFlutterMapAttribution: false,
            alignment: AttributionAlignment.bottomRight,
            attributions: [
              TextSourceAttribution(
                '© OpenStreetMap contributors',
                onTap: () => launchUrl(
                  Uri.parse('https://www.openstreetmap.org/copyright'),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            ],
          ),
        ],
      );
      });
    });
  }

  Future<void> smartCleanup() async {
    if (!_isInitialized) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final lastCleanup = prefs.getInt('last_cache_cleanup') ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;

      final daysSinceCleanup = (now - lastCleanup) / (1000 * 60 * 60 * 24);
      if (daysSinceCleanup < 7) return;

      final stats = _cacheStore.stats;
      final tileCount = await stats.length;
      final sizeMB = (await stats.size) / (1024 * 1024);

      if (sizeMB > 400 || tileCount > 30000) {
        await _cacheStore.manage.reset();
        await prefs.setInt('last_cache_cleanup', now);
        // The reset also wiped the preloaded Basra tiles: allow a re-run.
        await prefs.remove(MapTilePreloader.doneKey);
      }
    } catch (e) { logSwallowed('map_singleton_service:412', e); }
  }

  Future<void> clearCache() async {
    if (_isInitialized) {
      await _cacheStore.manage.delete();
      await _cacheStore.manage.create();
    }
  }

  /// Starts the quiet Basra cache warm-up (idempotent, see [MapTilePreloader]).
  void startBackgroundPreload() {
    if (_disposed || !_cacheReady.value) return;
    unawaited(MapTilePreloader.run(
      store: _cacheStore,
      urlTemplate: MapTilerKeyManager.getOsmUrl(),
    ));
  }

  /// Waits until the home screen has settled before touching the network.
  void _scheduleBackgroundPreload() {
    Future.delayed(const Duration(seconds: 25), startBackgroundPreload);
  }

  Future<String> getCacheSize() async {
    if (!_isInitialized) return '0 MB';
    final stats = await _cacheStore.stats.size;
    final sizeMB = (stats / (1024 * 1024)).toStringAsFixed(2);
    return '$sizeMB MB';
  }
}

/// Map event sources that come from the person touching the map (pan, pinch, fling,
/// double-tap zoom, wheel) — as opposed to code moving the camera.
/// Note: a drag/pinch *ends* with `dragEnd` / `multiFingerEnd`, which the
/// `hasGesture` flag of `onPositionChanged` does not cover.
const Set<MapEventSource> _userGestureSources = {
  MapEventSource.dragStart,
  MapEventSource.onDrag,
  MapEventSource.dragEnd,
  MapEventSource.multiFingerGestureStart,
  MapEventSource.onMultiFinger,
  MapEventSource.multiFingerEnd,
  MapEventSource.doubleTap,
  MapEventSource.doubleTapHold,
  MapEventSource.flingAnimationController,
  MapEventSource.doubleTapZoomAnimationController,
  MapEventSource.scrollWheel,
};

bool _isUserGestureSource(MapEventSource source) =>
    _userGestureSources.contains(source);

class QuickMap {
  static Widget forHome(
    MapController controller,
    LatLng center,
    int zoom,
    List<Marker> markers, {
    List<CircleMarker> circles = const [],
    Function(MapCamera camera, bool gesture)? onPositionChanged,
    VoidCallback? onUserGesture,
  }) {
    return MapService.to.buildOptimizedMap(
      controller: controller,
      initialCenter: center,
      markers: markers,
      circles: circles,
      initialZoom: zoom.toDouble(),
      minZoom: 4.0,
      maxZoom: 20.0,
      onPositionChanged: onPositionChanged,
      onUserGesture: onUserGesture,
    );
  }

  static Widget forTracking(
    MapController controller,
    LatLng center,
    List<Marker> markers, {
    List<Polyline> polylines = const [],
    Function(MapCamera camera, bool gesture)? onPositionChanged,
  }) {
    return MapService.to.buildOptimizedMap(
      controller: controller,
      initialCenter: center,
      markers: markers,
      polylines: polylines,
      initialZoom: 15.0,
      minZoom: 4.0,
      maxZoom: 20.0,
      onPositionChanged: onPositionChanged,
    );
  }

  static Widget forEditing(
    MapController controller,
    LatLng center,
    List<Marker> markers,
    dynamic Function(MapCamera, bool)? onPositionChanged,
  ) {
    return MapService.to.buildOptimizedMap(
      controller: controller,
      initialCenter: center,
      markers: markers,
      initialZoom: 16.0,
      minZoom: 4.0,
      maxZoom: 20.0,
      onPositionChanged: onPositionChanged,
    );
  }
}
