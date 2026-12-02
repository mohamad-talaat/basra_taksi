import 'dart:async';
import 'dart:convert';
import 'package:basra_taksi/services/map_services/geocoding/basra_bounds.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart' as ph;

import '../main.dart';
import 'map_services/geocoding/smart_address_service.dart';

void _logDebug(String message) {
  if (kDebugMode) logger.i(message);
}

void _logWarning(String message) {
  if (kDebugMode) logger.w(message);
}

class LocationService extends GetxService {
  static LocationService get to => Get.find();

  static const LatLng defaultLocation = LatLng(30.5090422, 47.7875914);

  final Rx<LatLng?> currentLocation = Rx<LatLng?>(null);
  final RxString currentAddress = RxString('');

  StreamSubscription<LatLng>? _locationSubscription;
  final RxBool isTrackingLocation = false.obs;

  DateTime? _lastLocationUpdate;
  LatLng? _lastLocationValue;
  static const _locationUpdateThreshold = Duration(seconds: 3);

  final RxBool hasLocationPermission = false.obs;

  double? lastRouteDistanceKm;
  int? lastRouteDurationSeconds;
  DateTime? lastRouteCalculatedAt;

  LocationSettings get _platformLocationSettings {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      // iOS: keep updates alive in background (UIBackgroundModes=location) while a trip is tracked.
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.automotiveNavigation,
        distanceFilter: 3,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
        allowBackgroundLocationUpdates: true,
      );
    }
    return AndroidSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 3,
      intervalDuration: const Duration(seconds: 5),
      forceLocationManager: true,
    );
  }

  Stream<LatLng> get locationStream {
    return Geolocator.getPositionStream(
      locationSettings: _platformLocationSettings,
    )
        .map((position) => LatLng(position.latitude, position.longitude))
        .distinct((prev, next) {
      final distance = Geolocator.distanceBetween(
        prev.latitude,
        prev.longitude,
        next.latitude,
        next.longitude,
      );
      return distance < 2.0;
    });
  }

  Future<Map<String, dynamic>?> getAccurateRouteData({
    required LatLng pickup,
    required LatLng destination,
    List<LatLng>? additionalStops,
  }) async {
    try {
      final points = [
        '${pickup.longitude},${pickup.latitude}',
        if (additionalStops != null)
          ...additionalStops.map((w) => '${w.longitude},${w.latitude}'),
        '${destination.longitude},${destination.latitude}',
      ].join(';');

      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/$points'
        '?overview=false&steps=false',
      );

      final response = await http.get(url).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['routes'] != null && (data['routes'] as List).isNotEmpty) {
          final route = data['routes'][0];
          final double distanceMeters = (route['distance'] ?? 0).toDouble();
          final double durationSeconds = (route['duration'] ?? 0).toDouble();

          
          if (distanceMeters <= 0) {
            _logWarning('⚠️ OSRM returned 0 distance — treating as null');
            return null;
          }

          return {
            'distance_m': distanceMeters,
            'duration_s': durationSeconds,
          };
        }
      }
      return null;
    } catch (e) {
      _logWarning('خطأ في الحصول على المسار الدقيق من OSRM: $e');
      return null;
    }
  }

  
  Future<List<double>> calculateSegmentDistances({
    required LatLng pickup,
    required LatLng destination,
    List<LatLng>? additionalStops,
  }) async {
    final waypoints = <LatLng>[pickup, ...?additionalStops, destination];
    if (waypoints.length < 2) return [0.0];

    final segments = <double>[];
    for (int i = 0; i < waypoints.length - 1; i++) {
      try {
        final routeData = await getAccurateRouteData(
          pickup: waypoints[i],
          destination: waypoints[i + 1],
        );
        if (routeData != null) {
          final osrmKm = (routeData['distance_m'] as double) / 1000.0;
          final straightKm = calculateDistance(waypoints[i], waypoints[i + 1]);
          final suspicious =
              osrmKm <= 0 || (straightKm > 0.2 && osrmKm < straightKm * 0.5);
          final segKm = suspicious ? straightKm * 1.35 : osrmKm;
          if (suspicious) {
            _logWarning('⚠️ OSRM segment suspicious ($osrmKm km vs straight $straightKm km) — using ${segKm.toStringAsFixed(3)} km');
          }
          segments.add(segKm);
        } else {
          
          final straightKm = calculateDistance(waypoints[i], waypoints[i + 1]);
          segments.add(straightKm * 1.35);
          _logWarning('⚠️ OSRM failed for segment $i — using straight×1.35: ${(straightKm * 1.35).toStringAsFixed(3)} km');
        }
      } catch (_) {
        final straightKm = calculateDistance(waypoints[i], waypoints[i + 1]);
        segments.add(straightKm * 1.35);
      }
    }
    return segments;
  }

  Future<double> calculateTotalDistanceWithStops({
    required LatLng pickup,
    required LatLng destination,
    List<LatLng>? additionalStops,
  }) async {
    try {
      final routeData = await getAccurateRouteData(
        pickup: pickup,
        destination: destination,
        additionalStops: additionalStops,
      );

      if (routeData != null && routeData.containsKey('distance_m')) {
        final double osrmKm = (routeData['distance_m'] as double) / 1000.0;
        final double straightLineKm = calculateDistance(pickup, destination);
        final bool osrmSuspicious = osrmKm <= 0 ||
            (straightLineKm > 0.2 && osrmKm < straightLineKm * 0.5);
        final double distanceKm =
            osrmSuspicious ? (straightLineKm * 1.35) : osrmKm;

        if (osrmSuspicious) {
          _logWarning(
            '⚠️ OSRM suspicious ($osrmKm km vs straight $straightLineKm km)'
            ' — using fallback ${distanceKm.toStringAsFixed(3)} km',
          );
        } else {
          _logDebug(
            '✅ OSRM OK: $osrmKm km (straight=$straightLineKm km)',
          );
        }

        lastRouteDistanceKm = distanceKm;
        lastRouteDurationSeconds = (routeData['duration_s'] as num).toInt();
        lastRouteCalculatedAt = DateTime.now();
        return distanceKm;
      }
    } catch (e) {
      _logWarning('OSRM failed: $e');
    }

    
    if (additionalStops == null || additionalStops.isEmpty) {
      final straight = calculateDistance(pickup, destination);
      final withFactor = straight * 1.35;
      _logWarning('⚠️ OSRM fallback: straight=$straight km → with road factor=$withFactor km');
      return withFactor;
    }

    double totalDistance = 0.0;
    LatLng currentPoint = pickup;
    for (final stop in additionalStops) {
      totalDistance += calculateDistance(currentPoint, stop) * 1.35;
      currentPoint = stop;
    }
    totalDistance += calculateDistance(currentPoint, destination) * 1.35;
    return totalDistance;
  }

  Future<LocationService> init() async {
    await _requestLocationPermission();
    if (hasLocationPermission.value) {
      await getCurrentLocation();
    }
    return this;
  }

  Future<List<LatLng>> getRouteWithMultipleWaypoints(
    LatLng from,
    List<LatLng> waypoints,
    LatLng to,
  ) async {
    try {
      final allPoints = [
        '${from.longitude},${from.latitude}',
        ...waypoints.map((w) => '${w.longitude},${w.latitude}'),
        '${to.longitude},${to.latitude}',
      ].join(';');

      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/$allPoints'
        '?overview=full&geometries=geojson&steps=false',
      );

      final response = await http.get(url).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['routes'] != null && data['routes'].isNotEmpty) {
          final route = data['routes'][0];
          final coordinates = route['geometry']['coordinates'] as List;

          return coordinates
              .map((coord) => LatLng(coord[1].toDouble(), coord[0].toDouble()))
              .toList();
        }
      }

      return [from, ...waypoints, to];
    } catch (e) {
      _logWarning('خطأ في الحصول على المسار مع عدة نقاط وسطى: $e');
      return [from, ...waypoints, to];
    }
  }

  Future<bool> _requestLocationPermission() async {
    try {
      LocationPermission permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.deniedForever) {
        Get.snackbar(
          'إذن الموقع مطلوب',
          'يرجى تفعيل إذن الموقع من الإعدادات',
          snackPosition: SnackPosition.BOTTOM,
        );
        return false;
      }

      hasLocationPermission.value =
          permission == LocationPermission.whileInUse ||
              permission == LocationPermission.always;

      return hasLocationPermission.value;
    } catch (e) {
      _logWarning('خطأ في طلب إذن الموقع: $e');
      return false;
    }
  }

  /// ✅ For the DRIVER/CAPTAIN flow ONLY.
  /// Checks whether ACCESS_BACKGROUND_LOCATION ("Allow all the time") is
  /// already granted, WITHOUT prompting the user.
  Future<bool> hasBackgroundLocationPermission() async {
    try {
      final status = await ph.Permission.locationAlways.status;
      return status.isGranted;
    } catch (e) {
      _logWarning('خطأ في فحص إذن الموقع بالخلفية: $e');
      return false;
    }
  }

  /// ✅ For the DRIVER/CAPTAIN flow ONLY — never call this from the
  /// passenger/rider flow, which must stay limited to foreground
  /// (ACCESS_FINE_LOCATION) permission only.
  ///
  /// The caller (DriverController.toggleOnlineStatus) MUST show the
  /// prominent-disclosure dialog (BackgroundLocationDisclosureScreen) and
  /// get an explicit "Agree" from the user BEFORE calling this method — this
  /// method only performs the actual native permission request and never
  /// shows its own explanatory UI, to avoid Google Play's "missing
  /// prominent disclosure" rejection.
  Future<bool> requestBackgroundLocationPermission() async {
    try {
      
      final fineStatus = await ph.Permission.locationWhenInUse.status;
      if (!fineStatus.isGranted) {
        final requested = await ph.Permission.locationWhenInUse.request();
        if (!requested.isGranted) {
          _logWarning('⚠️ تم رفض إذن الموقع الأساسي (foreground) — لا يمكن طلب صلاحية الخلفية');
          return false;
        }
      }

      final alreadyGranted = await ph.Permission.locationAlways.status;
      if (alreadyGranted.isGranted) return true;

      final result = await ph.Permission.locationAlways.request();
      _logDebug('📍 نتيجة طلب صلاحية الموقع بالخلفية: $result');
      return result.isGranted;
    } catch (e) {
      _logWarning('خطأ في طلب إذن الموقع بالخلفية: $e');
      return false;
    }
  }

  /// ✅ PERFORMANCE FIX: this used to always block on a fresh
  /// LocationAccuracy.high GPS fix with a 30-second timeLimit before the
  /// map/UI could show anything — on a cold GPS start (indoors, just
  /// opened the app, etc.) this is exactly what caused the long spinner
  /// freeze on launch. Now we return the last-known (cached) position
  /// immediately when available (near-instant), and refresh to an
  /// accurate fix silently in the background without blocking the caller.
  Future<LatLng?> getCurrentLocation() async {
    try {
      if (!hasLocationPermission.value) {
        await _requestLocationPermission();
      }

      if (!hasLocationPermission.value) {
        currentLocation.value = defaultLocation;
        return defaultLocation;
      }

      // ⚡ FAST PATH — use the cached last-known position if we have one,
      // so the map/UI can render immediately instead of waiting on a fresh
      // GPS fix. We still kick off a background refresh for accuracy.
      Position? lastKnown;
      try {
        lastKnown = await Geolocator.getLastKnownPosition();
      } catch (_) {
        lastKnown = null;
      }

      if (lastKnown != null) {
        final cachedLocation = LatLng(lastKnown.latitude, lastKnown.longitude);
        currentLocation.value = cachedLocation;
        // Don't await — fill in the address text without blocking the caller.
        _updateAddressFromLocation(cachedLocation);
        _refreshAccurateLocationInBackground();
        return cachedLocation;
      }

      // No cached fix at all (e.g. very first launch) — do a real fetch,
      // but capped much lower than before and at medium accuracy so the
      // fused location provider can return quickly using network/Wi-Fi
      // signals instead of waiting for a full GPS lock.
      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
        timeLimit: const Duration(seconds: 8),
      );

      LatLng location = LatLng(position.latitude, position.longitude);
      currentLocation.value = location;

      // Don't block on reverse-geocoding either.
      _updateAddressFromLocation(location);
      _refreshAccurateLocationInBackground();

      return location;
    } catch (e) {
      final lastKnownPosition = await Geolocator.getLastKnownPosition();
      if (lastKnownPosition != null) {
        return LatLng(lastKnownPosition.latitude, lastKnownPosition.longitude);
      }

      _logWarning('خطأ في الحصول على الموقع: $e');

      currentLocation.value = defaultLocation;
      currentAddress.value = 'ساحة سعد، البصرة، العراق';

      return defaultLocation;
    }
  }

  /// Fetches a high-accuracy fix in the background (fire-and-forget) and
  /// silently upgrades [currentLocation] once it resolves, without ever
  /// blocking the UI thread or any caller waiting on [getCurrentLocation].
  void _refreshAccurateLocationInBackground() {
    Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
      timeLimit: const Duration(seconds: 15),
    ).then((position) {
      final location = LatLng(position.latitude, position.longitude);
      currentLocation.value = location;
      _updateAddressFromLocation(location);
    }).catchError((e) {
      _logWarning('تعذر تحديث الموقع بدقة عالية في الخلفية: $e');
    });
  }

  void startLocationTracking({
    Function(LatLng)? onLocationUpdate,
    int intervalSeconds = 5,
    double distanceMeters = 3,
  }) {
    _locationSubscription?.cancel();

    if (isTrackingLocation.value) {
      _logDebug('⚠️ Location tracking already active - restarting');
    }

    isTrackingLocation.value = true;

    _locationSubscription = locationStream.listen(
      (LatLng location) {
        currentLocation.value = location;

        if (onLocationUpdate != null) {
          onLocationUpdate(location);
        }
      },
      onError: (error) {
        _logWarning('❌ خطأ في تتبع الموقع: $error');
        isTrackingLocation.value = false;
      },
      cancelOnError: false,
    );

    _logDebug('✅ بدء تتبع الموقع');
  }

  void stopLocationTracking() {
    _locationSubscription?.cancel();
    _locationSubscription = null;
    isTrackingLocation.value = false;
    _logDebug('🛑 تم إيقاف تتبع الموقع');
  }

  Future<List<LocationSearchResult>> searchLocation(String query) async {
    try {
      if (query.trim().isEmpty) return [];

      final smartResults = await SmartAddressService.smartSearch(query);
      if (smartResults.isNotEmpty) {
        return smartResults
            .map((result) => LocationSearchResult(
                  latLng: result.location,
                  address: result.fullAddress,
                  name: result.displayName,
                  locality: 'البصرة',
                  country: 'العراق',
                  startsFarther: result.startsFarther,
                ))
            .toList();
      }

      List<LocationSearchResult> results = [];

      results.addAll(await _searchWithNominatim(query));

      if (results.isEmpty) {
        results.addAll(await _searchWithGeocoding(query));
      }

      results = results
          .where((r) => BasraBounds.containsPoint(r.latLng))
          .where((r) =>
              !r.address.contains('+') ||
              !r.address.contains(RegExp(r'[A-Z0-9]{4}\+[A-Z0-9]{2,}')))
          .toList();

      results.sort((a, b) {
        double distA = calculateDistance(defaultLocation, a.latLng);
        double distB = calculateDistance(defaultLocation, b.latLng);
        return distA.compareTo(distB);
      });

      if (results.length > 10) {
        results = results.sublist(0, 10);
      }

      return results;
    } catch (e) {
      _logWarning('خطأ في البحث: $e');
      return [];
    }
  }

  Future<List<LocationSearchResult>> _searchWithNominatim(String query) async {
    try {
      String searchQuery = query;

      if (!query.toLowerCase().contains('البصرة') &&
          !query.toLowerCase().contains('basra')) {
        searchQuery = '$query البصرة';
      }

      if (!query.toLowerCase().contains('العراق') &&
          !query.toLowerCase().contains('iraq')) {
        searchQuery = '$searchQuery العراق';
      }

      final url = Uri.parse('https://nominatim.openstreetmap.org/search?'
          'q=${Uri.encodeComponent(searchQuery)}&'
          'format=json&'
          'addressdetails=1&'
          'limit=10&'
          'countrycodes=iq&'
          'viewbox=46.95,31.15,48.65,29.95&'
          'bounded=1&'
          'accept-language=ar');

      final response = await http.get(
        url,
        headers: {'User-Agent': 'TaksiElbasra/1.0'},
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final List data = json.decode(response.body);

        List<LocationSearchResult> results = [];

        for (var item in data) {
          try {
            final lat = double.parse(item['lat'].toString());
            final lon = double.parse(item['lon'].toString());

            final address = item['address'] ?? {};
            String displayName = item['display_name'] ?? '';

            List<String> addressParts = [];

            if (address['road'] != null) addressParts.add(address['road']);
            if (address['suburb'] != null) addressParts.add(address['suburb']);
            if (address['city'] != null) addressParts.add(address['city']);
            if (address['state'] != null) addressParts.add(address['state']);

            String formattedAddress =
                addressParts.isNotEmpty ? addressParts.join('، ') : displayName;

            results.add(LocationSearchResult(
              latLng: LatLng(lat, lon),
              address: formattedAddress,
              name: address['name'] ?? address['road'] ?? query,
              locality: address['city'] ?? address['suburb'] ?? 'البصرة',
              country: 'العراق',
            ));
          } catch (e) {
            _logWarning('خطأ في معالجة نتيجة: $e');
          }
        }

        return results;
      }

      return [];
    } catch (e) {
      _logWarning('خطأ في البحث باستخدام Nominatim: $e');
      return [];
    }
  }

  Future<List<LocationSearchResult>> _searchWithGeocoding(String query) async {
    try {
      await setLocaleIdentifier('ar_IQ');

      String searchQuery = query;
      if (!query.toLowerCase().contains('البصرة')) {
        searchQuery = '$query، البصرة، العراق';
      }

      List<Location> locations = await locationFromAddress(
        searchQuery,
      ).timeout(const Duration(seconds: 10));

      List<LocationSearchResult> results = [];

      for (Location location in locations.take(5)) {
        try {
          await setLocaleIdentifier('ar_IQ');
          List<Placemark> placemarks = await placemarkFromCoordinates(
            location.latitude,
            location.longitude,
          );

          if (placemarks.isNotEmpty) {
            Placemark placemark = placemarks.first;
            String address = _formatAddress(placemark);

            results.add(LocationSearchResult(
              latLng: LatLng(location.latitude, location.longitude),
              address: address,
              name: placemark.name ?? query,
              locality: placemark.locality ?? 'البصرة',
              country: placemark.country ?? 'العراق',
            ));
          }
        } catch (e) {
          _logWarning('خطأ في تحويل الإحداثيات: $e');
        }
      }

      return results;
    } catch (e) {
      _logWarning('خطأ في البحث بـ Geocoding: $e');
      return [];
    }
  }

  Future<String> getAddressFromLocation(LatLng location) async {
    try {
      final smartAddress = await SmartAddressService.getSmartAddress(location);

      if (smartAddress.isNotEmpty && smartAddress != 'موقع في البصرة') {
        return smartAddress;
      }

      await setLocaleIdentifier('ar_IQ');
      List<Placemark> placemarks = await placemarkFromCoordinates(
        location.latitude,
        location.longitude,
      ).timeout(const Duration(seconds: 8));

      if (placemarks.isNotEmpty) {
        String formatted = _formatAddress(placemarks.first);

        if (formatted.contains('+') &&
            formatted.contains(RegExp(r'[A-Z0-9]{4}\+[A-Z0-9]{2,}'))) {
          return 'موقع في البصرة';
        }
        return formatted;
      }

      return 'موقع في البصرة';
    } on TimeoutException {
      _logWarning('انتهت مهلة الحصول على العنوان');
      return 'موقع في البصرة';
    } catch (e) {
      _logWarning('خطأ في الحصول على العنوان: $e');
      return 'موقع في البصرة';
    }
  }

  Future<void> _updateAddressFromLocation(LatLng location) async {
    String address = await getAddressFromLocation(location);
    currentAddress.value = address;
  }

  String _formatAddress(Placemark placemark) {
    List<String> addressParts = [];

    if (placemark.name != null && placemark.name!.isNotEmpty) {
      addressParts.add(placemark.name!);
    }

    if (placemark.street != null && placemark.street!.isNotEmpty) {
      addressParts.add(placemark.street!);
    }

    if (placemark.locality != null && placemark.locality!.isNotEmpty) {
      addressParts.add(placemark.locality!);
    }

    if (placemark.administrativeArea != null &&
        placemark.administrativeArea!.isNotEmpty) {
      addressParts.add(placemark.administrativeArea!);
    }

    return addressParts.isNotEmpty ? addressParts.join('، ') : 'البصرة، العراق';
  }

  double calculateDistance(LatLng from, LatLng to) {
    final distanceInMeters = Geolocator.distanceBetween(
      from.latitude,
      from.longitude,
      to.latitude,
      to.longitude,
    );
    return distanceInMeters / 1000.0;
  }

  int estimateDuration(double distanceKm, {bool withStops = false}) {
    double averageSpeedKmPerHour = 30.0;

    if (distanceKm < 1.0) {
      averageSpeedKmPerHour = 20.0;
    } else if (distanceKm < 5.0) {
      averageSpeedKmPerHour = 30.0;
    } else {
      averageSpeedKmPerHour = 35.0;
    }

    double timeInHours = distanceKm / averageSpeedKmPerHour;
    int timeInMinutes = (timeInHours * 60).round();

    if (withStops) {
      timeInMinutes += 1;
    }

    return timeInMinutes > 0 ? timeInMinutes : 1;
  }

  Future<List<LatLng>> getRoute(LatLng from, LatLng to) async {
    try {
      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
        '?overview=full&geometries=geojson',
      );

      final response = await http.get(url).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data['routes'] != null && data['routes'].isNotEmpty) {
          final route = data['routes'][0];
          final coordinates = route['geometry']['coordinates'] as List;

          return coordinates.map((coord) {
            return LatLng(coord[1].toDouble(), coord[0].toDouble());
          }).toList();
        }
      }

      return [from, to];
    } catch (e) {
      _logWarning('خطأ في الحصول على المسار: $e');
      return [from, to];
    }
  }

  Future<bool> isLocationServiceEnabled() async {
    return await Geolocator.isLocationServiceEnabled();
  }

  Future<void> openLocationSettings() async {
    await Geolocator.openLocationSettings();
  }

  @override
  void onClose() {
    _logDebug('🧹 [LOCATION] تنظيف موارد LocationService');
    stopLocationTracking();
    currentLocation.value = null;
    currentAddress.value = '';
    hasLocationPermission.value = false;
    _logDebug('✅ [LOCATION] تم تنظيف جميع الموارد');
    super.onClose();
  }
}

class LocationSearchResult {
  final LatLng latLng;
  final String address;
  final String name;
  final String locality;
  final String country;

  /// First row of the "farther results" group (the list shows a divider above it).
  final bool startsFarther;

  LocationSearchResult({
    required this.latLng,
    required this.address,
    required this.name,
    required this.locality,
    required this.country,
    this.startsFarther = false,
  });

  @override
  String toString() => address;
}
