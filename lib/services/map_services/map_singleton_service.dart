import 'dart:async';

import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/services/map_services/map_config_sync.dart';
import 'package:basra_taksi/services/map_services/map_key_cache.dart';
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_tile_caching/flutter_map_tile_caching.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../main.dart';

class MapTilerKeyManager {
  static List<String> _apiKeys = ['93xnqwSvFL5bjYVx8oL2'];
  static int _currentKeyIndex = 0;
  static bool _isInitialized = false;
  static final Map<String, int> _keyFailCount = {};
  static int _maxFailsBeforeSwitch = 3;
  static bool _autoSwitchEnabled = true;

  static String _mapTilerBaseUrl =
      'https://api.maptiler.com/maps/basic-v2/{z}/{x}/{y}.png';

  // Private self-hosted OSM tile server (VPS), served over HTTPS by nginx at
  // /tile/ (AUDIT 1.9). The raw-IP :8090 url is only a runtime fallback.
  static String _osmUrl = BackendConfig.tileUrlTemplate;
  static bool _legacyTileFallbackActive = false;

  /// Switches to the old cleartext tile endpoint once (until next resetToOSM).
  /// Returns true only if the switch actually happened.
  static bool tryLegacyTileFallback() {
    if (_legacyTileFallbackActive) return false;
    _legacyTileFallbackActive = true;
    _osmUrl = BackendConfig.legacyTileUrlTemplate;
    return true;
  }

  static String get _privateTileUrl => _legacyTileFallbackActive
      ? BackendConfig.legacyTileUrlTemplate
      : BackendConfig.tileUrlTemplate;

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
          BackendConfig.isLegacyTileUrl(osmUrl)) {
        _osmUrl = _privateTileUrl;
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
    _legacyTileFallbackActive = false;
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

const String apiKey = '93xnqwSvFL5bjYVx8oL2';

class MapService extends GetxService {
  static MapService get to => Get.find();

  late final FMTCStore _cacheStore;
  bool _isInitialized = false;

  StreamSubscription? _configSubscription;

  static const LatLng _basraCenter = LatLng(30.5085, 47.7835);
  static const double _basraRadius = 50.0;

  static final LatLngBounds _basraBounds = LatLngBounds(
    const LatLng(29.9, 47.4),
    const LatLng(30.9, 48.2),
  );

  int _consecutiveFailures = 0;
  static const int _maxConsecutiveFailures = 3;
  int _privateTileFailures = 0;
  static const int _maxPrivateTileFailures = 8;

  @override
  Future<void> onInit() async {
    super.onInit();

    await MapTilerKeyManager.initialize();

    MapTilerKeyManager.resetToOSM();

    await _initCache();

    smartCleanup();

    await MapConfigSync.initialize();
  }

  @override
  void onClose() {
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
    if (_isInitialized) return;

    try {
      await FMTCObjectBoxBackend().initialise();

      _cacheStore = const FMTCStore('mapCache');
      await _cacheStore.manage.create();

      _isInitialized = true;
    } catch (e) {
      _isInitialized = false;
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
    double maxZoom = 18.0,
    Function(MapCamera camera, bool gesture)? onPositionChanged,
    VoidCallback? onUserGesture,
  }) {
    return Obx(() {
      final bool useMapTiler = _currentSource.value == 'maptiler';
      final String urlTemplate = useMapTiler
          ? MapTilerKeyManager.getMapTilerUrl()
          : MapTilerKeyManager.getOsmUrl();

      return FlutterMap(
        mapController: controller,
        options: MapOptions(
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
          TileLayer(
            urlTemplate: urlTemplate,
            userAgentPackageName: 'com.ns21arb',
            tileProvider: _isInitialized
                ? const FMTCStore('mapCache').getTileProvider(
                    cachedValidDuration: const Duration(days: 90),
                  )
                : NetworkTileProvider(),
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
                // Safety net until nginx /tile/ is confirmed live: after repeated
                // failures fall back once to the legacy cleartext endpoint.
                _privateTileFailures++;
                if (_privateTileFailures >= _maxPrivateTileFailures &&
                    MapTilerKeyManager.tryLegacyTileFallback()) {
                  _privateTileFailures = 0;
                  logger.w('⚠️ HTTPS tiles failing — using legacy tile URL');
                  Future.microtask(_currentSource.refresh);
                }
              }
            },
          ),
          if (circles.isNotEmpty) CircleLayer(circles: circles),
          if (polylines.isNotEmpty) PolylineLayer(polylines: polylines),
          if (markers.isNotEmpty) MarkerLayer(markers: markers, rotate: false),
        ],
      );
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

      if (sizeMB > 400 || tileCount > 12000) {
        await _cacheStore.manage.reset();
        await prefs.setInt('last_cache_cleanup', now);
      }
    } catch (e) { logSwallowed('map_singleton_service:412', e); }
  }

  Future<void> clearCache() async {
    if (_isInitialized) {
      await _cacheStore.manage.delete();
      await _cacheStore.manage.create();
    }
  }

  Future<void> preloadBasraArea({
    Function(int progress, int total)? onProgress,
    bool useMapTiler = false,
  }) async {
    if (!_isInitialized) {
      return;
    }

    final String tileUrl = MapTilerKeyManager.getOsmUrl();

    final region = RectangleRegion(_basraBounds).toDownloadable(
      minZoom: 12,
      maxZoom: 16,
      options: TileLayer(
        urlTemplate: tileUrl,
        userAgentPackageName: 'com.ns21arb',
      ),
    );

    try {
      final download = _cacheStore.download;

      final stream = download.startForeground(
        region: region,
        parallelThreads: 3,
        skipExistingTiles: true,
        skipSeaTiles: true,
        maxBufferLength: 300,
        rateLimit: 50,
      );

      int lastPercent = 0;
      await for (final progress in stream.downloadProgress) {
        final percent =
            ((progress.successfulTilesCount / progress.maxTilesCount) * 100)
                .toInt();

        if (percent != lastPercent) {
          onProgress?.call(
              progress.successfulTilesCount, progress.maxTilesCount);
          lastPercent = percent;
        }
      }

      Get.snackbar(
        '✅ نجاح',
        'تم تحميل الخريطة بنجاح',
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 3),
      );
    } catch (e) {
      Get.snackbar(
        '❌ خطأ',
        'فشل تحميل الخريطة: $e',
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 5),
      );
    }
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
      maxZoom: 18.0,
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
      maxZoom: 18.0,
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
      maxZoom: 18.0,
      onPositionChanged: onPositionChanged,
    );
  }
}
