import 'dart:async';
import 'package:basra_taksi/widgets/state_views.dart';

import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/services/unified_location_tracker.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/services/socket_location_service.dart';
import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/utils/ui/unified_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:latlong2/latlong.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/services/map_services/map_singleton_service.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/views/rider/rider_widgets/go_to_my_current_location.dart';
import 'package:basra_taksi/views/shared/trip_tracking_shared_widgets.dart';
import 'dart:math' as math;
import 'package:screenshot/screenshot.dart';

import '../../main.dart';
import 'package:basra_taksi/utils/safe_log.dart';

class RiderTripTrackingView extends StatefulWidget {
  const RiderTripTrackingView({super.key});

  @override
  State<RiderTripTrackingView> createState() => _RiderTripTrackingViewState();
}

class _RiderTripTrackingViewState extends State<RiderTripTrackingView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final mapController = Get.find<MyMapController>();
  late final tripController = Get.find<TripController>();
  final authController = Get.find<AuthController>();
  final sstorge = Get.put(GetStorage());
  final DriverController driverController = Get.find();

  final MapController flutterMapController = MapController();
  final ValueNotifier<bool> _isExpanded = ValueNotifier<bool>(false);
  bool _ratingPrompted = false;
  final RxBool _isLoadingDriverData = true.obs;
  StreamSubscription? _tripStreamSubscription;
  StreamSubscription? _driverLocationSubscription;
  final bool _followDriver = true;
  LatLng? _lastDriverLocation;
  final ScreenshotController _screenshotController = ScreenshotController();
  StreamSubscription? _riderLocationSubscription;

  bool _isViewInitialized = false;
  bool _isDisposed = false;
  AppLifecycleState? _lifecycleState;
  Timer? _tripPollingTimer;
  LatLng? _lastFitLocation;
static const _fitThresholdMeters = 50.0;
  DateTime? _lastRiderPush;
  Timer? _driverPollTimer;
  void Function(dynamic)? _driverSocketHandler;
  DateTime? _lastLiveFixAt;
  LatLng? _lastDriverFix;
  double _lastDriverBearing = 0.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setupSocketListeners();
    _initializeView();
  }

  @override
  void reassemble() {
    super.reassemble();
    logger.i('🔄 [Rider] Hot reload detected - keeping state');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _tripPollingTimer?.cancel();
      logger.i('⏸️ [Rider] Polling paused');
    } else if (state == AppLifecycleState.resumed) {
      if (!mounted || _isDisposed) return;
      final trip = tripController.activeTrip.value;
      if (trip != null) {
        _listenToTripUpdates(trip.id);
        _listenToDriverLocation(trip.id);
        logger.i('▶️ [Rider] Polling resumed');
      } else {
        
        if (_isViewInitialized) {
          _isViewInitialized = false;
          _initializeView();
          logger.i('🔄 [Rider] Re-initializing view on resume');
        }
      }
    }
  }

  void _setupSocketListeners() {
    SocketLocationService.to.socket?.on('trip_cancelled', (data) {
      logger.w('❌ [Rider Socket] الرحلة ألغيت');
      if (mounted && !_isDisposed) {
        tripController.activeTrip.value = null;
        driverController.currentTrip.value = null;
        driverController.isOnTrip.value = false;

        final storage = Get.find<GetStorage>();
        storage.remove('riderInTrip');

        _safeCleanupAndNavigate(() {
          Get.offAllNamed(AppRoutes.RIDER_HOME);
        });
      }
    });

    
    SocketLocationService.to.socket?.on('trip_destination_approved', (data) {
      if (!mounted || _isDisposed || data == null) return;
      logger.i('💰 [Rider Socket] trip_destination_approved: $data');
      final currentTrip = tripController.activeTrip.value;
      if (currentTrip == null) return;
      try {
        
        LocationPoint newDestination = currentTrip.destinationLocation;
        if (data['destinationLocation'] != null) {
          try {
            final dest = Map<String, dynamic>.from(data['destinationLocation']);
            newDestination = LocationPoint.fromMap(dest);
          } catch (err) { logSwallowed('rider_trip_tracking_view._setupSocketListeners', err); }
        }

        
        List<AdditionalStop> newStops = currentTrip.additionalStops;
        if (data['additionalStops'] != null) {
          try {
            final stopsRaw = data['additionalStops'] as List;
            newStops = stopsRaw
                .map((s) => AdditionalStop.fromMap(Map<String, dynamic>.from(s)))
                .toList();
          } catch (err) { logSwallowed('rider_trip_tracking_view._setupSocketListeners', err); }
        }

        final updatedTrip = currentTrip.copyWith(
          fare: (data['fare'] as num?)?.toDouble() ?? currentTrip.fare,
          distance: (data['distance'] as num?)?.toDouble() ?? currentTrip.distance,
          estimatedDuration: (data['estimatedDuration'] as num?)?.toInt() ?? currentTrip.estimatedDuration,
          waitingTime: (data['waitingTime'] as num?)?.toInt() ?? currentTrip.waitingTime,
          waitingTimeEdited: data['waitingTimeEdited'] == true || currentTrip.waitingTimeEdited,
          destinationLocation: newDestination,
          additionalStops: newStops,
        );
        tripController.activeTrip.value = updatedTrip;

        
        _rebuildTrackingMarkers(updatedTrip);

        setState(() {});
        Get.snackbar(
          data['approved'] == true ? '✅ تم تحديث الرحلة' : '❌ رفض التعديل',
          data['approved'] == true
              ? 'وافق السائق على تعديل الوجهة. السعر الجديد: ${((data['fare'] as num?) ?? currentTrip.fare).toInt()} د.ع'
              : 'رفض السائق التعديل. تم الرجوع للوجهة الأصلية',
          snackPosition: SnackPosition.TOP,
          backgroundColor: data['approved'] == true ? Colors.green : Colors.orange,
          colorText: Colors.white,
          duration: const Duration(seconds: 4),
        );
      } catch (e) {
        logger.e('❌ [Rider] خطأ في معالجة السوكت: $e');
      }
    });
  }

  Future<void> _safeCleanupAndNavigate(Function navigate) async {
    if (_isDisposed) return;

    await Future.delayed(const Duration(milliseconds: 300));
    _cleanupResources();
    await Future.delayed(const Duration(milliseconds: 100));

    if (mounted && !_isDisposed) {
      navigate();
    }
  }

  Future<void> _initializeView() async {
    if (_isViewInitialized || _isDisposed) {
      logger.w('⚠️ View already initialized or disposed');
      return;
    }

    try {
      logger.i('🔄 بدء تهيئة RiderTripTrackingView');

      TripModel? trip = tripController.activeTrip.value;

      
      if (trip == null) {
        final storage = sstorge;
        final cachedId = storage.read<String>('lastActiveRiderTripId');
        if (cachedId != null && cachedId.isNotEmpty) {
          logger.i('🔄 [Rider View] جلب الرحلة من الـ cache: $cachedId');
          try {
            final res = await UnifiedApiService.to.getTripById(cachedId);
            if (res['success'] == true && res['trip'] != null) {
              final cachedTrip =
                  TripModel.fromMap(Map<String, dynamic>.from(res['trip']));
              if (cachedTrip.isActive) {
                tripController.currentTrip.value = cachedTrip;
                tripController.hasActiveTrip.value = true;
                trip = cachedTrip;
              }
            }
          } catch (e) {
            logger.e('❌ [Rider View] فشل جلب الرحلة من cache: $e');
          }
        }
      }

      if (trip == null) {
        logger.w('❌ لا توجد رحلة نشطة');
        _isLoadingDriverData.value = false;
        
        if (mounted && !_isDisposed) {
          Get.offAllNamed(AppRoutes.Rider_TYPE_SELECTION);
        }
        return;
      }

      final tripStorage = sstorge;
      tripStorage.write('riderInTrip', {
        'tripId': trip.id,
        'timestamp': DateTime.now().toIso8601String(),
      });

      await _ensureDriverDataLoaded(trip);
      _listenToTripUpdates(trip.id);
      _listenToTripStatus();
      await _initializeMapAndMarkers();

      _isViewInitialized = true;
      _isLoadingDriverData.value = false;
    } catch (e) {
      logger.e('❌ خطأ في تهيئة الـ View: $e');
      _isLoadingDriverData.value = false;
    }
  }

  Future<void> _ensureDriverDataLoaded(TripModel trip) async {
    logger.d('🔍 فحص بيانات السائق في الرحلة');

    if (trip.driver != null && trip.driver!.name.isNotEmpty) {
      logger.i('✅ بيانات السائق موجودة: ${trip.driver!.name}');
      return;
    }

    if (trip.driverId != null && trip.driverId!.isNotEmpty) {
      try {
        logger.d('📥 جلب بيانات السائق من VPS للـ ID: ${trip.driverId}');

        final api = UnifiedApiService.to;
        final driverData = await api.getUser(trip.driverId!);

        if (driverData != null) {
          final fetchedDriver = UserModel.fromMap(driverData);
          logger.i('✅ تم جلب بيانات السائق: ${fetchedDriver.name}');

          if (mounted && !_isDisposed) {
            tripController.activeTrip.value =
                trip.copyWith(driver: fetchedDriver);
            tripController.activeTrip.refresh();
            setState(() {});
          }
        } else {
          logger.w('⚠️ لم يتم العثور على بيانات السائق');
        }
      } catch (e) {
        logger.e('❌ خطأ في جلب بيانات السائق: $e');
      }
    } else {
      logger.w('⚠️ لا يوجد driverId في الرحلة');
    }
  }

  Future<void> _initializeMapAndMarkers() async {
    if (_isDisposed) return;

    final trip = tripController.activeTrip.value;
    if (trip == null) return;

    await Future.delayed(const Duration(milliseconds: 100));

    if (!mounted || _isDisposed) return;

    mapController.setupRiderTripView(
      trip,
      mapController.currentLocation.value,
      driverLocation: mapController.driverLocation.value,
      driverBearing: 0.0,
    );

    logger.i('✅ تم إعداد ماركرز الرحلة');

    _listenToDriverLocation(trip.id);
    _listenToRiderLocation();
  }

  void _listenToDriverLocation(String tripId) {
    _driverLocationSubscription?.cancel();
    _driverPollTimer?.cancel();

    // The backend relays driver fixes to the `trip:<id>` room as
    // `location_changed` (socket_master.js update_location). The rider must
    // JOIN that room and listen to that event; `driver_location_update` is
    // never emitted by the server, so the old listener never fired and the
    // marker only moved from the 5s REST fallback.
    final socket = SocketLocationService.to;
    final riderId = authController.currentUser.value?.id;
    if (riderId != null && riderId.isNotEmpty) {
      socket.joinTrip(tripId: tripId, userId: riderId, userType: 'rider');
    }

    _detachDriverSocketHandler();
    _driverSocketHandler = (data) {
      if (!mounted || _isDisposed || data is! Map) return;
      if (data['userType'] == 'rider') return;
      final lat = (data['lat'] as num?)?.toDouble();
      final lng = (data['lng'] as num?)?.toDouble();
      if (lat == null || lng == null) return;
      _applyDriverFix(LatLng(lat, lng), tripId,
          bearing: (data['bearing'] as num?)?.toDouble(), live: true);
    };
    socket.socket?.on('location_changed', _driverSocketHandler!);
    socket.socket?.on('driver_location_update', _driverSocketHandler!);

    // REST fallback only when the live socket has been silent.
    _driverPollTimer = Timer.periodic(const Duration(seconds: 5), (timer) {
      if (!mounted ||
          _isDisposed ||
          _lifecycleState == AppLifecycleState.paused) {
        timer.cancel();
        return;
      }
      final last = _lastLiveFixAt;
      if (last != null &&
          DateTime.now().difference(last) < const Duration(seconds: 15)) {
        return;
      }
      _fetchDriverLocationFallback(tripId);
    });
  }

  void _detachDriverSocketHandler() {
    final h = _driverSocketHandler;
    if (h == null) return;
    final s = SocketLocationService.to.socket;
    s?.off('location_changed', h);
    s?.off('driver_location_update', h);
    _driverSocketHandler = null;
  }

  void _applyDriverFix(LatLng pos, String tripId,
      {double? bearing, required bool live}) {
    if (live) _lastLiveFixAt = DateTime.now();

    final prev = _lastDriverFix;
    if (bearing != null) {
      _lastDriverBearing = bearing;
    } else if (prev != null &&
        const Distance().as(LengthUnit.Meter, prev, pos) >= 4) {
      _lastDriverBearing = _calculateBearing(prev, pos);
    }
    _lastDriverFix = pos;

    mapController.updateDriverMarker(
      location: pos,
      bearing: _lastDriverBearing,
      tripId: tripId,
    );

    if (tripController.activeTrip.value == null) return;
    final moved = _lastFitLocation == null
        ? double.infinity
        : const Distance().as(LengthUnit.Meter, _lastFitLocation!, pos);
    if (moved >= _fitThresholdMeters) {
      _lastFitLocation = pos;
      mapController.animatedMapMove(pos, 16.0, this);
    }
  }

  Future<void> _fetchDriverLocationFallback(String tripId) async {
    if (_isDisposed) return;

    try {
      final tripData = await UnifiedApiService.to.getTrip(tripId);
      if (tripData == null || tripData['trip'] == null || !mounted || _isDisposed) {
        return;
      }
      final driverLoc = tripData['trip']['driverLocation'];
      if (driverLoc != null && driverLoc['lat'] != null && driverLoc['lng'] != null) {
        _applyDriverFix(
          LatLng((driverLoc['lat'] as num).toDouble(),
              (driverLoc['lng'] as num).toDouble()),
          tripId,
          live: false,
        );
      }
    } catch (e) {
      logSwallowed('rider_trip_tracking_view._fetchDriverLocationFallback', e);
    }
  }
  void _listenToRiderLocation() {
    _riderLocationSubscription?.cancel();
    final tracker = UnifiedLocationTracker.to;
    if (!tracker.isTracking.value) tracker.startTracking();
    final first = tracker.currentLocation.value;
    if (first != null) mapController.updateRiderLocation(first);
    _pushRiderLocation(first ?? mapController.currentLocation.value);
    _riderLocationSubscription = tracker.currentLocation.listen((location) {
      if (location != null && mounted && !_isDisposed) {
        mapController.updateRiderLocation(location);
        _pushRiderLocation(location);
        if (!_followDriver) {
          mapController.animatedMapMove(location, 16.0, this);
        }
      }
    });
  }

  Future<void> _pushRiderLocation(LatLng? loc) async {
    final trip = tripController.activeTrip.value;
    if (loc == null || trip == null || _isDisposed) return;
    final now = DateTime.now();
    if (_lastRiderPush != null &&
        now.difference(_lastRiderPush!) < const Duration(seconds: 8)) {
      return;
    }
    _lastRiderPush = now;
    try {
      await UnifiedApiService.to.sendRiderTripLocation(
        tripId: trip.id,
        lat: loc.latitude,
        lng: loc.longitude,
      );
    } catch (e) {
      logSwallowed('rider_trip_tracking_view._pushRiderLocation', e);
    }
  }

  double _calculateBearing(LatLng from, LatLng to) {
    final lat1 = from.latitude * (3.14159265359 / 180);
    final lat2 = to.latitude * (3.14159265359 / 180);
    final dLng = (to.longitude - from.longitude) * (3.14159265359 / 180);

    final y = math.sin(dLng) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLng);

    double bearing = math.atan2(y, x) * (180 / 3.14159265359);
    bearing = (bearing + 360) % 360;
    return bearing;
  }

  void _listenToTripUpdates(String tripId) {
    _tripStreamSubscription?.cancel();
    _tripPollingTimer?.cancel();

    logger.d('🎧 بدء polling لتحديثات الرحلة: $tripId');

    _tripPollingTimer =
        Timer.periodic(const Duration(seconds: 3), (timer) async {
      if (!mounted || _isDisposed) {
        timer.cancel();
        return;
      }

      try {
        _pushRiderLocation(mapController.currentLocation.value);
        final api = UnifiedApiService.to;
        final tripData = await api.getTrip(tripId);

        if (tripData == null || tripData['trip'] == null) {
          logger.w('⚠️ [Rider] الرحلة لم تعد موجودة');
          timer.cancel();

          final storage = sstorge;
          storage.remove('riderInTrip');

          _safeCleanupAndNavigate(() {
            tripController.activeTrip.value = null;
            Get.offAllNamed(AppRoutes.RIDER_HOME);
          });
          return;
        }

        TripModel updatedTrip = TripModel.fromMap(tripData['trip']);

        
        final cachedDriver = tripController.activeTrip.value?.driver;
        if (cachedDriver != null) {
          updatedTrip = updatedTrip.copyWith(driver: cachedDriver);
        }

        if (updatedTrip.status == TripStatus.cancelled) {
          logger.w('❌ الرحلة ملغاة');
          timer.cancel();

          final storage = Get.find<GetStorage>();
          storage.remove('riderInTrip');

          _safeCleanupAndNavigate(() {
            tripController.activeTrip.value = null;
            Get.offAllNamed(AppRoutes.RIDER_HOME);
          });
          return;
        }

        if (updatedTrip.status == TripStatus.completed) {
          logger.i('✅ الرحلة اكتملت');
          timer.cancel();

          final storage = sstorge;

          storage.remove('riderInTrip');

          if (mounted && !_ratingPrompted && !_isDisposed) {
            _ratingPrompted = true;
            _safeCleanupAndNavigate(() {
              tripController.activeTrip.value = updatedTrip;
              Get.offAllNamed(
                AppRoutes.TRIP_RATING,
                arguments: {'trip': updatedTrip, 'isDriver': false},
              );
            });
          }
          return;
        }

        if (mounted && !_isDisposed) {
          final currentTrip = tripController.activeTrip.value;
          final fareChanged = currentTrip?.fare != updatedTrip.fare;
          final destChanged = currentTrip?.destinationLocation.address != updatedTrip.destinationLocation.address;
          if (currentTrip?.status != updatedTrip.status ||
              currentTrip?.driver?.name != updatedTrip.driver?.name ||
              fareChanged ||
              destChanged ||
              currentTrip?.waitingTimeEdited != updatedTrip.waitingTimeEdited) {
            tripController.activeTrip.value = updatedTrip;
            setState(() {});
            if (fareChanged || destChanged) {
              logger.i('💰 [Rider] تحديث فوري: fare=${updatedTrip.fare}, dest=${updatedTrip.destinationLocation.address}');
            }
            logger.d('📡 تم تحديث: ${updatedTrip.status.name}');
          }
        }
      } catch (e) {
        logger.e('❌ خطأ في polling: $e');
      }
    });
  }

  void _listenToTripStatus() {
    ever<TripModel?>(tripController.activeTrip, (trip) {
      if (_isDisposed || !mounted) return;

      if (trip == null) return;

      if (trip.status == TripStatus.completed && !_ratingPrompted) {
        _ratingPrompted = true;

        final storage = Get.find<GetStorage>();
        storage.remove('riderInTrip');

        _safeCleanupAndNavigate(() {
          Get.offAllNamed(AppRoutes.TRIP_RATING,
              arguments: {'trip': trip, 'isDriver': false});
        });
      } else if (trip.status == TripStatus.cancelled) {
        final storage = Get.find<GetStorage>();
        storage.remove('riderInTrip');

        _safeCleanupAndNavigate(() => Get.offAllNamed(AppRoutes.RIDER_HOME));
      }
    });
  }

  
  void _rebuildTrackingMarkers(TripModel trip) {
    if (_isDisposed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isDisposed) return;
      mapController.setupRiderTripView(
        trip,
        mapController.currentLocation.value,
        driverLocation: mapController.driverLocation.value,
        driverBearing: 0.0,
      );
    });
  }

  void _cleanupResources() {
    if (_isDisposed) return;

    logger.i('🧹 Cleaning up resources...');
    try {
      _tripStreamSubscription?.cancel();
      _tripPollingTimer?.cancel();
      _driverLocationSubscription?.cancel();
      _riderLocationSubscription?.cancel();

      final trip = tripController.activeTrip.value;
      if (trip != null) {
        mapController.clearTripMarkers(tripId: trip.id);
      }

      _driverPollTimer?.cancel();
      _detachDriverSocketHandler();
      if (trip != null) SocketLocationService.to.leaveTrip(trip.id);
      SocketLocationService.to.socket?.off('trip_cancelled');
      SocketLocationService.to.socket?.off('trip_destination_approved');

      logger.i('✅ Cleanup completed');
    } catch (e) {
      logger.e('❌ Error during cleanup: $e');
    }
  }

  @override
  void dispose() {
    logger.i('🧹 Disposing RiderTripTrackingView...');
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _cleanupResources();
    mapController.stopMapAnimation();
    _isExpanded.dispose();
    _isViewInitialized = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        Get.snackbar(
          'تنبيه',
          'لا يمكن الخروج أثناء الرحلة',
          snackPosition: SnackPosition.TOP,
          backgroundColor: Colors.orange,
          colorText: Colors.white,
          duration: const Duration(seconds: 2),
        );
      },
      child: Scaffold(
        body: SafeArea(
          child: Obx(() {
            final trip = tripController.activeTrip.value;
            if (trip == null && _isLoadingDriverData.value) {
              return const SkeletonList(itemCount: 3);
            }

            if (trip == null) return const SizedBox.shrink();

            if (trip.status == TripStatus.completed && !_ratingPrompted) {
              _ratingPrompted = true;
              Future.delayed(const Duration(milliseconds: 100), () {
                if (mounted && !_isDisposed) {
                  final storage = Get.find<GetStorage>();
                  storage.remove('riderInTrip');

                  _safeCleanupAndNavigate(() {
                    Get.offAllNamed(
                      AppRoutes.TRIP_RATING,
                      arguments: {'trip': trip, 'isDriver': false},
                    );
                  });
                }
              });
              return const SizedBox();
            }

            return Stack(
                children: [
                  Screenshot(
                    controller: _screenshotController,
                    child: Obx(() => QuickMap.forTracking(
                          mapController.mapController,
                          mapController.mapCenter.value,
                          mapController.markers.toList(),
                        )),
                  ),
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  
                  PositionedDirectional(
                    bottom: MediaQuery.of(context).size.height / 3 + 25,
                    start: 10,
                    child: Column(
                      children: [
                        if (trip.status == TripStatus.accepted ||
                            trip.status == TripStatus.driverArrived)
                          TripTrackingSharedWidgets()
                              .buildCancellationButton(trip),
                        TripTrackingSharedWidgets.buildSmallActionButton(
                          icon: Icons.share,
                          label: 'مشاركة الرحلة',
                          color: Colors.purple,
                          onPressed: () =>
                              TripTrackingSharedWidgets.shareTripWithScreenshot(
                            trip,
                            _screenshotController,
                            mapController.mapController,
                          ),
                        ),
                      TripTrackingSharedWidgets.buildSmallActionButton(
                      icon: Icons.route_rounded,
                      label: 'تعديل الرحلة',
                      color: const Color.fromARGB(255, 234, 142, 4),
                      onPressed: () {
                      
                      
                        final currentTrip = tripController.activeTrip.value ?? trip;
                          Get.toNamed(AppRoutes.EDIT_TRIP_LOCATION,
              arguments: {'trip': currentTrip});
        },
      ),
                      ],
                    ),
                  ),
                  GoToMyLocationButton(
                    onPressed: () {
                      
                      final realLoc =
                          UnifiedLocationTracker.to.currentLocation.value ??
                          mapController.currentLocation.value;
                      if (realLoc != null) {
                        mapController.mapController.move(realLoc, 16.0);
                      }
                    },
                  ),
                  _buildBottomActionPanel(trip),
                ],
            );
          }),
        ),
      ),
    );
  }

  Widget _buildBottomActionPanel(TripModel trip) {
    return PositionedDirectional(
      bottom: 16,
      start: 16,
      end: 16,
      child: _buildDriverInfoBottomSheet(trip),
    );
  }

  Widget _buildDriverInfoBottomSheet(TripModel trip) {
    if (trip.driver == null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.palette.surface,
          borderRadius: BorderRadius.circular(25),
        ),
        child: const SkeletonCard(),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 20,
            offset: const Offset(0, -5),
          ),
        ],
      ),
      padding: const EdgeInsets.all(8),
      child: SingleChildScrollView(
        child: Column(
          children: [
            Container(
              width: 50,
              height: 5,
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                color: context.palette.border,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            TripTrackingSharedWidgets.buildUserInfoSectionExpanded(
              user: trip.driver,
              userType: 'driver',
              trip: trip,
              onChatPressed: () => TripTrackingSharedWidgets.openChat(
                trip: trip,
                otherUserId: trip.driverId!,
                otherUserName: trip.driver!.name,
                currentUserType: 'rider',
              ),
              onCallPressed: () =>
                  TripTrackingSharedWidgets.showCallOptions(trip.driver?.phone),
            ),
            const SizedBox(height: 4),
            const Divider(),
            const SizedBox(height: 4),
            TripTrackingSharedWidgets.buildVehicleInfo(trip.driver),
            const SizedBox(height: 4),
            TripTrackingSharedWidgets().buildExpandableDetails(context: context, trip: trip,
              isExpandedNotifier: _isExpanded,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _centerOnRiderLocation() async {
    try {
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      flutterMapController.move(
        LatLng(position.latitude, position.longitude),
        16,
      );

      UnifiedToast.success('تم تحديد موقعك الحالي 📍',
          duration: const Duration(seconds: 2));
    } catch (e) {
      logger.e('❌ خطأ في جلب الموقع: $e');
      UnifiedToast.error('تعذر تحديد موقعك ⚠️');
    }
  }
}
