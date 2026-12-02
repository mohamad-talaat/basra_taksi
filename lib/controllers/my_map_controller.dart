import 'dart:async';
import 'dart:math' as math;
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/map_services/geocoding/smart_address_service.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:basra_taksi/utils/ui/unified_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:latlong2/latlong.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/services/location_service.dart';
import 'package:basra_taksi/services/map_services/map_marker_service.dart';
import 'package:basra_taksi/services/map_services/trip_markers_manager.dart';
import 'package:basra_taksi/views/rider/rider_widgets/pin_color.dart';
import 'package:basra_taksi/utils/safe_log.dart';

Future<void> unawaited(Future<void> future) async {
  future;
}

void _logDebug(String message) {
  if (kDebugMode) {}
}

class MyMapController extends GetxController {
  static MyMapController get to => Get.find();

  late final MapController mapController;
  bool _isMapControllerInitialized = false;
  final BackendService _backend = BackendService();

  bool get isMapControllerReady => _isMapControllerInitialized;

  final RxBool isMapMoving = false.obs;
  final RxBool showConfirmButton = false.obs;
  final Rx<LatLng?> centerPinLocation = Rx<LatLng?>(null);
  final RxString currentStep = 'none'.obs;
  Timer? _mapMovementTimer;
  final RxList<Marker> markers = <Marker>[].obs;

  final Rx<LatLng> mapCenter = const LatLng(30.5090422, 47.7875914).obs;
  final RxDouble mapZoom = 13.0.obs;
  final RxBool isMapReady = false.obs;
  bool _isMapInitialized = false;
  static const String _riderCurrentLocationMarkerId =
      'rider_current_location_circle';

  final Rx<LatLng?> currentLocation = Rx<LatLng?>(null);
  final RxString currentAddress = ''.obs;

  final Rx<LatLng?> pickupLocation = Rx<LatLng?>(null);
  final RxString pickupAddress = ''.obs;

  final RxList<LocationSearchResult> searchResults =
      <LocationSearchResult>[].obs;
  final Rx<LatLng?> selectedLocation = Rx<LatLng?>(null);
  final RxString selectedAddress = ''.obs;
  final RxBool isSearchOpen = false.obs;
  final RxBool isSearching = false.obs;

  // "Recent places" was removed: wipe whatever older builds stored on device.
  void _purgeLegacyRecents() {
    try {
      final box = GetStorage();
      for (final k in box.getKeys<Iterable<String>>().toList()) {
        if (k.startsWith('recent_places_v1')) box.remove(k);
      }
    } catch (e) {
      logger.w('legacy recents purge skipped: $e');
    }
  }

  final RxList<AdditionalStop> additionalStops = <AdditionalStop>[].obs;
  final RxInt maxAdditionalStops = 1.obs;

  final Rx<TripModel?> activeTrip = Rx<TripModel?>(null);

  final RxBool isLoading = false.obs;
  final TextEditingController searchController = TextEditingController();

  final LocationService _locationService = LocationService.to;

  Timer? _searchDebounceTimer;
  int _searchSeq = 0;
  static const int _maxSearchOptions = 14;

  List<LocationSearchResult> _toSearchResults(List<SmartSearchResult> src) =>
      src
          .take(_maxSearchOptions)
          .map((e) => LocationSearchResult(
                name: e.displayName,
                address: e.fullAddress,
                latLng: e.location,
                country: '',
                locality: '',
                startsFarther: e.startsFarther,
              ))
          .toList();

  final RxBool isPickupConfirmed = false.obs;
  final RxBool isDestinationConfirmed = false.obs;

  final RxString currentTripId = ''.obs;
  final RxList<String> actionHistory = <String>[].obs;
  final RxString currentPinAddress = ''.obs;

  bool _isDisposed = false;

  final Rx<LatLng?> driverLocation = Rx<LatLng?>(null);

  final RxList<Polyline> polylines = <Polyline>[].obs;
  LatLngBounds? _currentTripBounds;
  final RxString userRole = 'rider'.obs;

  bool _riderTrackingSetup = false;
  Worker? _riderLocationWorker;
  Worker? _mapCenterDebounceWorker;

  bool _isManualMove = false;

  double? _lastBearing;
  AnimationController? _mapAnimationController;

  // Iraq/Basra service-area bounding box.
  static const double _iraqMinLat = 29.0;
  static const double _iraqMaxLat = 37.5;
  static const double _iraqMinLng = 38.5;
  static const double _iraqMaxLng = 48.5;

  bool isWithinIraqBoundary(double lat, double lng) {
    return lat >= _iraqMinLat &&
        lat <= _iraqMaxLat &&
        lng >= _iraqMinLng &&
        lng <= _iraqMaxLng;
  }

  void safeMapOperation(void Function(MapController) operation) {
    if (_isMapControllerInitialized && !_isDisposed) {
      try {
        operation(mapController);
      } catch (e) {
        if (!_isDisposed) {
          logger.w('⚠️ خطأ في MapController operation: $e');
        }
      }
    }
  }

  @override
  void onInit() {
    super.onInit();
    _purgeLegacyRecents();

    try {
      mapController = MapController();
      _isMapControllerInitialized = true;
      logger.i('✅ MapController تم تهيئته بنجاح');

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_isDisposed) {
          _initializeMap();
          _setupEnhancedListeners();
        }
      });
    } catch (e) {
      logger.e('❌ فشل تهيئة MapController: $e');
      _isMapControllerInitialized = false;
      return;
    }
  }

  @override
  void onClose() {
    _isDisposed = true;
    final hadMapController = _isMapControllerInitialized;
    _isMapControllerInitialized = false;

    _mapMovementTimer?.cancel();
    _searchDebounceTimer?.cancel();

    _riderLocationWorker?.dispose();
    _riderLocationWorker = null;
    _mapCenterDebounceWorker?.dispose();
    _mapCenterDebounceWorker = null;

    _mapAnimationController?.stop();
    _mapAnimationController?.dispose();
    _mapAnimationController = null;

    markers.clear();
    polylines.clear();
    additionalStops.clear();
    searchResults.clear();

    // Dispose after the current frame so a FlutterMap that is still
    // detaching from this controller never sees a disposed notifier.
    if (hadMapController) {
      final controllerToDispose = mapController;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          controllerToDispose.dispose();
        } catch (e) {
          if (kDebugMode) debugPrint('MapController dispose skipped: $e');
        }
      });
    }
    try {
      searchController.dispose();
    } catch (e) {
      if (kDebugMode) debugPrint('searchController dispose skipped: $e');
    }

    super.onClose();
  }

  Future<void> searchLocation(String query) async {
    if (_isDisposed || query.trim().isEmpty) return;

    final seq = ++_searchSeq;
    _searchDebounceTimer?.cancel();

    // Instant, offline-capable options (gazetteer + cached street list) so the
    // list never waits on the network; the debounced call below refines it.
    final instant =
        SmartAddressService.instantSearch(query, near: currentLocation.value);
    if (instant.isNotEmpty) {
      searchResults.value = _toSearchResults(instant);
    } else {
      isSearching.value = true;
    }

    _searchDebounceTimer = Timer(const Duration(milliseconds: 350), () async {
      try {
        isSearching.value = instant.isEmpty;
        final smartResults = await SmartAddressService.smartSearch(query,
            near: currentLocation.value);

        // A newer keystroke superseded this query: drop the stale answer.
        if (!_isDisposed && seq == _searchSeq) {
          searchResults.value = _toSearchResults(smartResults);
        }
      } catch (e) {
        if (!_isDisposed && seq == _searchSeq && instant.isEmpty) {
          searchResults.clear();
        }
      } finally {
        if (!_isDisposed && seq == _searchSeq) isSearching.value = false;
      }
    });
  }

  Future<void> confirmPinLocation() async {
    if (_isDisposed || currentStep.value == 'none' || isMapMoving.value) return;

    final LatLng pinLocation = mapController.camera.center;

    // if (!isWithinIraqBoundary(pinLocation.latitude, pinLocation.longitude)) {
    //   UnifiedToast.error('عذراً، هذا الموقع خارج نطاق الخدمة حالياً');
    //   return;
    // }

    isLoading.value = true;

    try {
      String smartAddress =
          await SmartAddressService.getSmartAddress(pinLocation);

      if (_isDisposed) return;

      if (currentStep.value == 'pickup') {
        await confirmPickupLocation(pinLocation, smartAddress);
      } else if (currentStep.value == 'destination') {
        await confirmDestinationLocation(pinLocation, smartAddress);
      } else if (currentStep.value == 'additional_stop') {
        await _confirmAdditionalStop(pinLocation, smartAddress);
      } else if (currentStep.value.startsWith('edit_stop_')) {
        final stopIndex = int.parse(currentStep.value.split('_').last);
        if (stopIndex < additionalStops.length) {
          additionalStops[stopIndex] = AdditionalStop(
            id: additionalStops[stopIndex].id,
            location: pinLocation,
            address: smartAddress,
            stopNumber: additionalStops[stopIndex].stopNumber,
          );
          _updateStopsMarkers();
          currentStep.value = 'none';
          UnifiedToast.success('تم تحديث نقطة التوقف');
        }
      }
    } catch (e) {
      logger.e('خطأ في تثبيت الموقع: $e');
      UnifiedToast.error('فشل تثبيت الموقع');
    } finally {
      isLoading.value = false;
    }
  }

  DateTime? _lastRiderUpdate;
  DateTime? _lastRiderBackendWrite;
  static const _updateThreshold = Duration(seconds: 2);
  static const _backendWriteThreshold = Duration(seconds: 10);

  void updateRiderLocation(LatLng location) {
    if (_isDisposed) return;

    currentLocation.value = location;

    if (!_isDisposed) {
      TripMarkersManager.updateRiderLocationMarker(
        markers: markers,
        riderLocation: location,
      );
    }
  }

  double _calculateBearing(LatLng from, LatLng to) {
    final lat1 = from.latitude * (math.pi / 180);
    final lat2 = to.latitude * (math.pi / 180);
    final dLng = (to.longitude - from.longitude) * (math.pi / 180);
    final y = math.sin(dLng) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLng);
    return (math.atan2(y, x) * (180 / math.pi) + 360) % 360;
  }

  void updateDriverMarker(
      {required LatLng location, double? bearing, String? tripId}) {
    if (_isDisposed) return;

    final LatLng oldLoc = driverLocation.value ?? location;

    final double effectiveBearing =
        bearing ?? _calculateBearing(oldLoc, location);

    driverLocation.value = location;
    _lastBearing = effectiveBearing;

    markers.removeWhere((m) =>
        m.key is ValueKey &&
        (m.key as ValueKey).value.toString().contains('driver_car'));

    final String markerKey =
        tripId != null ? 'driver_car_trip_$tripId' : 'driver_car';

    markers.add(
      MapMarkerService.createMarker(
        type: MarkerType.driverCar,
        location: location,
        id: markerKey,
        bearing: effectiveBearing,
      ),
    );
    markers.refresh();
  }

  void updateDriverLocation(LatLng location,
      {double bearing = 0.0, String? tripId, TripModel? trip}) {
    if (_isDisposed) return;

    _lastBearing = bearing;
    driverLocation.value = location;

    if (tripId != null && tripId.isNotEmpty) {
      TripMarkersManager.updateDriverCarMarker(
        markers: markers,
        tripId: tripId,
        driverLocation: location,
        bearing: bearing,
      );
      if (trip != null && _currentTripBounds != null) {
        _calculateAndFitBounds(trip, location);
      }
    } else {
      updateDriverLocationMarker(location, bearing: bearing);
    }
  }

  DateTime? _lastDriverUpdate;
  DateTime? _lastDriverBackendWrite;
  static const _driverBackendWriteThreshold = Duration(minutes: 1);

  void _setupRiderLocationTracking() {
    if (_riderTrackingSetup) return;

    final user = AuthController.to.currentUser.value;
    if (user == null || user.isDriver) return;

    _riderLocationWorker = ever(
      LocationService.to.currentLocation,
      (LatLng? newLocation) {
        if (newLocation != null && !_isDisposed) {
          updateRiderLocation(newLocation);
        }
      },
    );

    _riderTrackingSetup = true;
  }

  void setupDriverTripView(TripModel trip, LatLng? driverCurrentLocation,
      {double bearing = 0.0, bool fitBounds = true}) {
    if (_isDisposed) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isDisposed) return;

      try {
        polylines.clear();

        TripMarkersManager.setupTripMarkers(
          markers: markers,
          trip: trip,
          driverLocation: driverCurrentLocation,
          driverBearing: bearing,
          isDriverView: true,
        );

        if (fitBounds) {
          _calculateAndFitBounds(trip, driverCurrentLocation);
          if (isMapReady.value) fitBoundsToDriverTrip();
        }
      } catch (e) {
        _logDebug('❌ Error in setupDriverTripView: $e');
      }
    });
  }

  void setupRiderTripView(TripModel trip, LatLng? riderCurrentLocation,
      {LatLng? driverLocation, double driverBearing = 0.0}) {
    if (_isDisposed) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isDisposed) return;

      polylines.clear();

      TripMarkersManager.setupTripMarkers(
        markers: markers,
        trip: trip,
        riderLocation: riderCurrentLocation,
        driverLocation: driverLocation,
        driverBearing: driverBearing,
        isDriverView: false,
      );
      _calculateAndFitBounds(trip, driverLocation ?? riderCurrentLocation);
    });
  }

  Future<void> _initializeMap() async {
    if (_isMapInitialized) return;

    isLoading.value = true;
    try {
      LatLng? location = await _locationService.getCurrentLocation();
      if (_isDisposed) return;

      if (location != null) {
        currentLocation.value = location;
        mapCenter.value = location;
        currentAddress.value = _locationService.currentAddress.value;

        final user = AuthController.to.currentUser.value;

        if (user != null && user.isRider) {
          _updateRiderCurrentLocationMarker(location);
        } else if (user != null && user.isDriver && activeTrip.value == null) {
          updateDriverLocationMarker(location);
        }

        isMapReady.value = true;
        _isMapInitialized = true;
        moveToLocation(location);
      } else {
        showErrorSnackbar("خطأ", "الموقع غير متاح حالياً");
      }
    } catch (e) {
      _logDebug('خطأ في تهيئة الخريطة: $e');
      showErrorSnackbar("خطأ", 'تعذر تحميل الخريطة');
    } finally {
      if (!_isDisposed) {
        isLoading.value = false;
      }
    }
  }

  void _updateRiderCurrentLocationMarker(LatLng location) {
    TripMarkersManager.updateRiderLocationMarker(
      markers: markers,
      riderLocation: location,
    );
  }

  void _addPinMarker({
    required LatLng location,
    required MarkerType markerType,
    required String id,
    String? label,
    String? number,
    Color? color,
  }) {
    final newMarker = MapMarkerService.createMarker(
      type: markerType,
      location: location,
      id: id,
      label: label,
      number: number,
      color: color ?? PinColors.getColorForStep(markerType.name),
    );
    MapMarkerService.updateMarkerInList(markers, newMarker);
  }

  void updateDriverLocationMarker(LatLng location, {double bearing = 0.0}) {
    if (_isDisposed) return;

    markers.removeWhere((m) {
      if (m.key is ValueKey) {
        final k = (m.key as ValueKey).value.toString();
        return k == 'driver_car' ||
            k.contains('driverCar_') ||
            k.startsWith('driver_car');
      }
      return false;
    });

    final newMarker = MapMarkerService.createMarker(
      type: MarkerType.driverCar,
      location: location,
      id: 'driver_car',
      bearing: bearing,
    );

    markers.add(newMarker);
    markers.refresh();
  }

  void removePickupLocation() {
    isPickupConfirmed.value = false;
    currentAddress.value = '';
    MapMarkerService.removeMarkerFromList(markers, 'pickup_point');
    showSuccessSnackbar('تم حذف نقطة الانطلاق', 'اختر نقطة جديدة من الخريطة');
    Future.delayed(const Duration(milliseconds: 300), () {
      startLocationSelection('pickup');
    });
  }

  void removeDestinationLocation() {
    isDestinationConfirmed.value = false;
    selectedLocation.value = null;
    selectedAddress.value = '';
    MapMarkerService.removeMarkerFromList(markers, 'destination_point');
    showSuccessSnackbar('تم حذف نقطة الوصول', 'اختر نقطة جديدة من الخريطة');
    Future.delayed(const Duration(milliseconds: 300), () {
      startLocationSelection('destination');
    });
  }

  Future<void> confirmPickupLocation(LatLng location, String address) async {
    if (_isDisposed) return;

    pickupLocation.value = location;
    pickupAddress.value = address;
    currentAddress.value = address;
    isPickupConfirmed.value = true;
    actionHistory.add('pickup');

    _removeMarkersByIdPattern('pickup_point');

    _addPinMarker(
      location: location,
      markerType: MarkerType.pickup,
      id: 'pickup_point',
      label: 'انطلاق',
      number: '',
      color: PinColors.getColorForStep('pickup'),
    );

    if (!isDestinationConfirmed.value && selectedLocation.value == null) {
      currentStep.value = 'transitioning';
      UnifiedToast.success(
          'تم تثبيت نقطة الانطلاق \n يمكنك الآن اختيار نقطة الوصول');
      await Future.delayed(const Duration(milliseconds: 200));
      if (!_isDisposed) {
        startLocationSelection('destination');
      }
    } else {
      currentStep.value = 'none';
    }
  }

  Future<void> confirmDestinationLocation(
      LatLng location, String address) async {
    if (_isDisposed) return;

    selectedLocation.value = location;
    selectedAddress.value = address;
    isDestinationConfirmed.value = true;
    actionHistory.add('destination');

    _removeMarkersByIdPattern('destination_point');

    _addPinMarker(
      location: location,
      markerType: MarkerType.destination,
      id: 'destination_point',
      label: 'وصول',
      number: '1',
      color: PinColors.getColorForStep('destination'),
    );

    currentStep.value = 'none';
  }

  Future<void> _confirmAdditionalStop(LatLng location, String address) async {
    if (_isDisposed || additionalStops.length >= maxAdditionalStops.value) {
      UnifiedToast.error(
          'لا يمكن إضافة المزيد من نقاط التوقف\nالحد الأقصى هو ${maxAdditionalStops.value}');
      return;
    }

    final int stopNumber = additionalStops.length + 3;
    final String stopId = 'stop_${DateTime.now().millisecondsSinceEpoch}';
    final AdditionalStop newStop = AdditionalStop(
      id: stopId,
      location: location,
      address: address,
      stopNumber: stopNumber,
    );
    additionalStops.add(newStop);
    actionHistory.add('stop_${newStop.id}');

    _updateStopsMarkers();
    currentStep.value = 'none';

    UnifiedToast.success('تم تثبيت نقطة وصول إضافية ${additionalStops.length}');
  }

  void _updateStopsMarkers() {
    _removeMarkersByIdPattern('additional_stop_');

    for (int i = 0; i < additionalStops.length; i++) {
      final stop = additionalStops[i];
      _addPinMarker(
        location: stop.location,
        markerType: MarkerType.additionalStop,
        id: 'additional_stop_${stop.id}',
        label: 'وصول',
        number: (i + 2).toString(),
        color: PinColors.getColorForStep('additional_stop'),
      );
    }
  }

  Future<void> refreshCurrentLocation() async {
    final step = currentStep.value;
    if (step != 'none') return;

    isLoading.value = true;
    try {
      LatLng? location = await _locationService.getCurrentLocation();
      if (_isDisposed) return;

      if (location != null) {
        currentLocation.value = location;
        _updateRiderCurrentLocationMarker(location);
        moveToLocation(location, zoom: 16.0);
      } else {
        showErrorSnackbar("خطاء", 'تعذر تحديث الموقع الحالي');
      }
    } finally {
      if (!_isDisposed) isLoading.value = false;
    }
  }

  bool undoLastAction() {
    if (actionHistory.isEmpty) return false;

    final lastAction = actionHistory.removeLast();

    if (lastAction.startsWith('stop_')) {
      final stopId = lastAction.replaceFirst('stop_', '');
      additionalStops.removeWhere((stop) => stop.id == stopId);
      MapMarkerService.removeMarkerFromList(markers, 'additional_stop_$stopId');
      _updateStopsMarkers();
    } else if (lastAction == 'destination') {
      isDestinationConfirmed.value = false;
      selectedLocation.value = null;
      selectedAddress.value = '';
      MapMarkerService.removeMarkerFromList(markers, 'destination_point');
    } else if (lastAction == 'pickup') {
      isPickupConfirmed.value = false;
      pickupLocation.value = null;
      pickupAddress.value = '';
      MapMarkerService.removeMarkerFromList(markers, 'pickup_point');
    }
    return true;
  }

  void clearMap() {
    actionHistory.clear();
    MapMarkerService.clearAllMarkers(markers);
    selectedLocation.value = null;
    selectedAddress.value = '';
    isPickupConfirmed.value = false;
    isDestinationConfirmed.value = false;
    currentStep.value = 'none';
    showConfirmButton.value = false;
    additionalStops.clear();
    searchController.clear();
    polylines.clear();

    if (currentLocation.value != null) {
      _updateRiderCurrentLocationMarker(currentLocation.value!);
    } else {
      markers.refresh();
    }
  }

  void _onMapMovement() {
    if (_isDisposed || currentStep.value == 'none') return;
    _mapMovementTimer?.cancel();

    isMapMoving.value = true;
    showConfirmButton.value = false;
    currentPinAddress.value = 'جاري تحديد الموقع...';

    _mapMovementTimer = Timer(const Duration(milliseconds: 300), () async {
      if (_isDisposed || currentStep.value == 'none') return;

      final currentCenter = mapController.camera.center;
      final address =
          await _locationService.getAddressFromLocation(currentCenter);

      if (_isDisposed || currentStep.value == 'none') return;

      currentPinAddress.value =
          address.isNotEmpty ? address : 'الموقع الحالي على الخريطة';
      showConfirmButton.value = true;
      centerPinLocation.value = currentCenter;
      isMapMoving.value = false;
    });
  }

  void _removeMarkersByIdPattern(String pattern) {
    markers.removeWhere((m) {
      if (m.key is ValueKey) {
        return (m.key as ValueKey).value.toString().contains(pattern);
      }
      return false;
    });
  }

  void startLocationSelection(String step) {
    if (_isDisposed) return;
    currentStep.value = step;
    showConfirmButton.value = false;
    currentPinAddress.value = '';

    LatLng? targetLocation;
    double targetZoom = 16.5;

    if (step == 'pickup' && currentLocation.value != null) {
      targetLocation = currentLocation.value;
    } else if (step == 'destination' && selectedLocation.value != null) {
      targetLocation = selectedLocation.value;
    } else {
      targetLocation = mapCenter.value;
    }

    if (targetLocation != null) {
      moveToLocation(targetLocation, zoom: targetZoom, forced: true);
    }

    Future.delayed(const Duration(milliseconds: 300), () {
      if (!_isDisposed && currentStep.value == step) {
        _onMapMovement();
      }
    });
  }

  void _setupEnhancedListeners() {
    _mapCenterDebounceWorker?.dispose();
    _mapCenterDebounceWorker = debounce(mapCenter, (LatLng center) {
      if (!_isDisposed && !_isManualMove) {
        _onMapMovement();
      }
    }, time: const Duration(milliseconds: 300));
  }

  void removeAdditionalStop(String stopId) {
    additionalStops.removeWhere((stop) => stop.id == stopId);
    _updateStopsMarkers();
    showSuccessSnackbar('تم حذف نقطة التوقف', 'تم تحديث المسار');
  }

  void moveToLocation(LatLng location,
      {double zoom = 16.0, bool forced = false}) async {
    if (_isDisposed) return;

    final step = currentStep.value;
    if (step != 'none' && step != 'transitioning' && !forced) return;

    if (!isMapReady.value) {
      await Future.delayed(const Duration(milliseconds: 400));
    }
    try {
      _isManualMove = true;
      mapController.move(location, zoom);
      Future.delayed(
          const Duration(milliseconds: 300), () => _isManualMove = false);
    } catch (e) {
      _isManualMove = false;
    }
  }

  void resetMapToInitialState() {
    clearMap();
    _isMapInitialized = false;
    isMapReady.value = false;
    _initializeMap();
  }

  void clearTripMarkersKeepUserLocation() {
    actionHistory.clear();
    Marker? userLocationMarker;
    try {
      userLocationMarker = markers.firstWhereOrNull((m) {
        if (m.key is ValueKey) {
          final key = (m.key as ValueKey).value.toString();
          return key.contains('riderLocationCircle') || key == 'rider';
        }
        return false;
      });
    } catch (err) { logSwallowed('my_map_controller.clearTripMarkersKeepUserLocation', err); }

    markers.clear();
    polylines.clear();

    if (userLocationMarker != null) {
      markers.add(userLocationMarker);
    } else if (currentLocation.value != null) {
      _updateRiderCurrentLocationMarker(currentLocation.value!);
    }

    selectedLocation.value = null;
    selectedAddress.value = '';
    isPickupConfirmed.value = false;
    isDestinationConfirmed.value = false;
    currentStep.value = 'none';
    additionalStops.clear();
  }

  void keepMapAlive() {}

  void clearAllLocationMarkers() {
    MapMarkerService.clearAllMarkers(markers);
  }

  /// Must be called by any State that owns the vsync passed to the animated
  /// camera helpers, before its own `super.dispose()`: this controller outlives
  /// the view, so an active ticker would otherwise leak into a disposed State.
  void stopMapAnimation() {
    final c = _mapAnimationController;
    _mapAnimationController = null;
    if (c == null) return;
    c.stop();
    c.dispose();
  }

  void animatedMapMove(
      LatLng destLocation, double destZoom, TickerProvider vsync) {
    if (!_isMapControllerInitialized || _isDisposed) return;

    final LatLng current;
    try {
      current = mapController.camera.center;
    } catch (_) {
      return;
    }

    final distanceMoved =
        const Distance().as(LengthUnit.Meter, current, destLocation);

    if (distanceMoved < 3) return;

    _mapAnimationController?.stop();
    _mapAnimationController?.dispose();
    _mapAnimationController = null;

    final latTween =
        Tween<double>(begin: current.latitude, end: destLocation.latitude);
    final lngTween =
        Tween<double>(begin: current.longitude, end: destLocation.longitude);

    final controller = AnimationController(
        duration: const Duration(milliseconds: 600), vsync: vsync);
    _mapAnimationController = controller;
    final animation =
        CurvedAnimation(parent: controller, curve: Curves.easeOut);

    controller.addListener(() {
      if (_isDisposed || !_isMapControllerInitialized) {
        controller.stop();
        controller.dispose();
        return;
      }
      try {
        mapController.move(
          LatLng(latTween.evaluate(animation), lngTween.evaluate(animation)),
          destZoom,
        );
      } catch (e) {
        logger.w('⚠️ خطأ في تحريك الخريطة: $e');
        controller.stop();
        controller.dispose();
      }
    });

    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.dismissed) {
        if (_mapAnimationController == controller) {
          _mapAnimationController = null;
        }
        controller.dispose();
      }
    });

    controller.forward();
  }

  /// Smoothly frames [bounds] inside [padding]. Shares the animation slot of
  /// [animatedMapMove], so the two can never fight over the camera.
  void animatedFitBounds(
    LatLngBounds bounds,
    TickerProvider vsync, {
    EdgeInsets padding = EdgeInsets.zero,
    double maxZoom = 16.0,
  }) {
    if (!_isMapControllerInitialized || _isDisposed) return;

    final MapCamera start;
    final MapCamera target;
    try {
      start = mapController.camera;
      target = CameraFit.bounds(
        bounds: bounds,
        padding: padding,
        maxZoom: maxZoom,
      ).fit(start);
    } catch (e) {
      logger.w('animatedFitBounds skipped: $e');
      return;
    }

    _mapAnimationController?.stop();
    _mapAnimationController?.dispose();
    _mapAnimationController = null;

    final latTween = Tween<double>(
        begin: start.center.latitude, end: target.center.latitude);
    final lngTween = Tween<double>(
        begin: start.center.longitude, end: target.center.longitude);
    final zoomTween = Tween<double>(begin: start.zoom, end: target.zoom);

    final controller = AnimationController(
        duration: const Duration(milliseconds: 700), vsync: vsync);
    _mapAnimationController = controller;
    final animation =
        CurvedAnimation(parent: controller, curve: Curves.easeInOutCubic);

    controller.addListener(() {
      if (_isDisposed || !_isMapControllerInitialized) {
        controller.stop();
        return;
      }
      try {
        mapController.move(
          LatLng(latTween.evaluate(animation), lngTween.evaluate(animation)),
          zoomTween.evaluate(animation),
        );
      } catch (e) {
        logger.w('animatedFitBounds frame failed: $e');
        controller.stop();
      }
    });

    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.dismissed) {
        if (_mapAnimationController == controller) {
          _mapAnimationController = null;
        }
        controller.dispose();
      }
    });

    controller.forward();
  }

  void clearPickupLocation() {
    pickupLocation.value = null;
    pickupAddress.value = '';
    isPickupConfirmed.value = false;
    _removeMarkersByIdPattern('pickup_point');
  }

  void _calculateAndFitBounds(TripModel trip, LatLng? driverLocation) {
    final List<LatLng> points = [
      trip.pickupLocation.latLng,
      trip.destinationLocation.latLng,
      ...trip.additionalStops.map((s) => s.location),
      if (driverLocation != null) driverLocation,
    ];

    if (points.length > 1) {
      try {
        _currentTripBounds = LatLngBounds.fromPoints(points);
      } catch (err) { logSwallowed('my_map_controller._calculateAndFitBounds', err); }
    }
  }

  void fitBoundsToDriverTrip() {
    if (_currentTripBounds == null || _isDisposed || !isMapReady.value) {
      return;
    }

    try {
      mapController.fitCamera(
        CameraFit.bounds(
          bounds: _currentTripBounds!,
          padding: const EdgeInsets.fromLTRB(60, 80, 60, 200),
          maxZoom: 16.0,
        ),
      );
    } catch (err) { logSwallowed('my_map_controller.fitBoundsToDriverTrip', err); }
  }

  /// Keeps both pins clear of the top overlay buttons and the request card below the map.
  static const EdgeInsets tripRequestFitPadding =
      EdgeInsets.fromLTRB(56, 110, 56, 56);

  /// Frames pickup + drop-off (and any extra stops) of an incoming request.
  void fitBoundsForTripRequest(
    TripModel trip,
    TickerProvider vsync, {
    EdgeInsets padding = tripRequestFitPadding,
  }) {
    if (_isDisposed || !isMapReady.value) return;

    final points = <LatLng>[
      trip.pickupLocation.latLng,
      trip.destinationLocation.latLng,
      ...trip.additionalStops.map((s) => s.location),
    ];
    animatedFitBounds(LatLngBounds.fromPoints(points), vsync, padding: padding);
  }

  void fitToTripPoints(TripModel trip, LatLng? driverLoc) {
    if (_isDisposed || !isMapReady.value) return;

    final List<LatLng> points = [];
    if (driverLoc != null) points.add(driverLoc);

    switch (trip.status) {
      case TripStatus.accepted:
      case TripStatus.driverArrived:
        points.add(trip.pickupLocation.latLng);
        break;
      case TripStatus.inProgress:
        points.add(trip.destinationLocation.latLng);
        for (final stop in trip.additionalStops) {
          points.add(stop.location);
        }
        break;
      default:
        if (driverLoc != null) points.add(trip.pickupLocation.latLng);
    }

    if (points.length < 2) return;

    try {
      final bounds = LatLngBounds.fromPoints(points);

      mapController.fitCamera(
        CameraFit.bounds(
          bounds: bounds,
          padding: const EdgeInsets.only(
            top: 80,
            left: 60,
            right: 60,
            bottom: 280,
          ),
          maxZoom: 16.0,
          minZoom: 11.0,
        ),
      );
    } catch (err) { logSwallowed('my_map_controller.fitToTripPoints', err); }
  }

  void clearAllTripAndDriverMarkers() {
    if (_isDisposed) return;

    markers.value = markers.where((m) {
      if (m.key is! ValueKey) return true;
      final k = (m.key as ValueKey).value.toString();

      return k == 'rider' || k == 'driver_car_no_trip';
    }).toList();
    markers.refresh();

    polylines.clear();
    _currentTripBounds = null;
    selectedLocation.value = null;
    selectedAddress.value = '';
    isPickupConfirmed.value = false;
    isDestinationConfirmed.value = false;
    currentStep.value = 'none';
    additionalStops.clear();
  }

  void clearTripMarkers({String? tripId}) {
    if (_isDisposed) return;

    if (tripId != null && tripId.isNotEmpty) {
      TripMarkersManager.clearTripMarkers(markers, tripId);

      markers.removeWhere((m) {
        if (m.key is ValueKey) {
          final k = (m.key as ValueKey).value.toString();
          return k == 'driverCar_trip_$tripId';
        }
        return false;
      });
    } else {
      clearAllTripAndDriverMarkers();
    }

    polylines.clear();
    _currentTripBounds = null;
  }

  void selectSearchResult(LocationSearchResult result) {
    if (_isDisposed) return;

    moveToLocation(result.latLng, zoom: 17.0, forced: true);

    String cleanAddress = result.address;
    if (cleanAddress.contains(':')) {
      final parts = cleanAddress.split(':');
      if (parts.length > 1) {
        cleanAddress = parts.sublist(1).join(':').trim();
      }
    }
    currentPinAddress.value =
        cleanAddress.isNotEmpty ? cleanAddress : result.name;

    centerPinLocation.value = result.latLng;

    showConfirmButton.value = true;

    Future.delayed(const Duration(milliseconds: 100), () {
      if (!_isDisposed) {
        searchResults.clear();
        searchController.clear();
      }
    });
  }

  static void showErrorSnackbar(String title, String message) {
    Get.snackbar(
      title,
      message,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.red,
      colorText: Colors.white,
      duration: const Duration(seconds: 3),
      margin: const EdgeInsets.all(16),
      borderRadius: 12,
    );
  }

  static void showSuccessSnackbar(String title, String message) {
    Get.snackbar(
      title,
      message,
      snackPosition: SnackPosition.TOP,
      backgroundColor: Colors.green,
      colorText: Colors.white,
      duration: const Duration(seconds: 3),
      margin: const EdgeInsets.all(16),
      borderRadius: 12,
      icon: const Icon(Icons.check_circle, color: Colors.white),
    );
  }
}
