import 'dart:async';
import 'dart:math' as math;
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/mixins/account_status_mixin.dart';
import 'package:basra_taksi/services/unified_location_tracker.dart';
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:basra_taksi/views/common/admin_notification_badge_widget.dart';
import 'package:basra_taksi/widgets/smart_balance_widget.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:latlong2/latlong.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/services/app_settings_service.dart';
import 'package:basra_taksi/services/location_service.dart';
import 'package:basra_taksi/services/map_services/map_singleton_service.dart';
import 'package:basra_taksi/services/map_services/map_marker_service.dart';
import 'package:basra_taksi/services/map_services/map_preload_mixin.dart';
import 'package:basra_taksi/services/notification/notification_fix_dialog.dart';
import 'package:basra_taksi/services/app_update_service.dart';
import 'package:basra_taksi/services/ad_popup_service.dart';
import 'package:basra_taksi/services/deep_link_service.dart';
import 'package:basra_taksi/utils/ui/unified_toast.dart';

import 'package:basra_taksi/views/rider/rider_widgets/drawer.dart';
import 'package:basra_taksi/views/rider/rider_widgets/go_to_my_current_location.dart';
import 'package:basra_taksi/views/rider/rider_widgets/top_search_bar.dart';
import 'package:basra_taksi/views/rider/rider_widgets/search_results_overlay.dart';
import 'package:basra_taksi/views/rider/rider_widgets/center_location_pin.dart';
import 'package:basra_taksi/views/rider/rider_widgets/location_confirmation_section.dart';
import 'package:basra_taksi/views/common/promo_code_dialog.dart';

import 'package:basra_taksi/views/rider/rider_home_widgets/booking_bottom_sheet.dart';
import 'package:basra_taksi/views/rider/rider_home_widgets/selection_cancel_button.dart';
import 'package:basra_taksi/views/shared/home_common_mixin.dart';

class RiderHomeView extends StatefulWidget {
  const RiderHomeView({super.key});

  @override
  State<RiderHomeView> createState() => _RiderHomeViewState();
}

class _RiderHomeViewState extends State<RiderHomeView>
    with
        TickerProviderStateMixin,
        MapPreloadMixin,
        HomeCommonMixin,
        AccountStatusMixin {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  @override
  AuthController authController = Get.find<AuthController>();
  MyMapController mapController = Get.find<MyMapController>();
  TripController tripController = Get.find<TripController>();
  final map = MapController();
  final RxBool isPlusTrip = false.obs;
  final RxBool isRoundTrip = false.obs;
  final RxInt waitingTime = 0.obs;
  final RxDouble baseFare = 0.0.obs;
  final RxDouble totalFare = 0.0.obs;
  final RxBool isCalculatingFare = false.obs;
  final RxString paymentMethod = 'cash'.obs;
  final RxString appliedDiscountCode = ''.obs;
  final RxDouble appliedDiscountAmount = 0.0.obs;

  bool _isDisposed = false;
  final RxBool shouldShowBottomSheet = false.obs;

  late AnimationController _slideController;
  late AnimationController _priceAnimationController;
  late Animation<Offset> _slideAnimation;
  late Animation<double> _priceAnimation;

  final DraggableScrollableController _bottomSheetController =
      DraggableScrollableController();

  Timer? _riderLogTimer;
  Timer? _fareDebounceTimer;
  LatLng? _lastFareFrom;
  LatLng? _lastFareTo;
  double? _lastMainDistanceKm;

  RiderType? riderType;
  final GetStorage storage = GetStorage();
  final AppSettingsService _appSettingsService = Get.find<AppSettingsService>();

  Future<void> _requestTrip({bool isRush = false}) async {
    await tripController.checkActiveTrip();

    final activeTrip = tripController.activeTrip.value;
    if (activeTrip != null &&
        activeTrip.status != TripStatus.cancelled &&
        activeTrip.status != TripStatus.completed) {
      Get.snackbar(
        'رحلة نشطة',
        'لا يمكنك طلب رحلة جديدة، لديك رحلة جارية حالياً',
        snackPosition: SnackPosition.TOP,
        backgroundColor: AppColors.brand,
        colorText: AppColors.primary,
        duration: const Duration(seconds: 3),
      );

      Get.offNamed(AppRoutes.RIDER_TRIP_TRACKING);
      return;
    }

    // 🛡️ Pickup can still legitimately be unresolved here (e.g. GPS
    // permission just granted, or a deep-link cold start where location
    // is still catching up). Instead of just showing an error and leaving
    // the person stuck with no way forward, actively try to resolve it
    // now with a bounded, visible wait before giving up.
    if (!_isDisposed && mapController.pickupLocation.value == null) {
      final resolved = await _tryResolvePickupNow();
      if (!resolved) {
        if (!_isDisposed) {
          _showError('تعذر تحديد موقعك الحالي، يرجى التأكد من تفعيل الموقع والمحاولة مرة أخرى');
        }
        return;
      }
    }

    if (_isDisposed ||
        mapController.pickupLocation.value == null ||
        mapController.selectedLocation.value == null) {
      if (!_isDisposed) {
        _showError('يرجى تحديد نقطة البداية والوجهة');
      }
      return;
    }

    PromoCodeDialog.show(
      currentFare: totalFare.value,
      onApplied: (promoCode, discountAmount, finalFare) {
        appliedDiscountCode.value = promoCode;
        appliedDiscountAmount.value = discountAmount.toDouble();
        totalFare.value = finalFare;
        _proceedWithTripRequest(isRush: isRush);
      },
      onSkipped: () {
        appliedDiscountCode.value = '';
        appliedDiscountAmount.value = 0.0;
        _proceedWithTripRequest(isRush: isRush);
      },
    );
  }

  Widget _buildNotificationIcon() {
    return AdminNotificationBadgeWidget(
      top: MediaQuery.of(context).padding.top + 40,
      end: 10,
      onTap: () => Get.toNamed(AppRoutes.RIDER_NOTIFICATIONS),
    );
  }

  /// Actively resolves the current GPS position and confirms it as pickup,
  /// with a bounded (max ~10s) visible wait, instead of leaving the person
  /// stuck on a silent error when they try to book before GPS is ready.
  /// Returns true if pickup ended up confirmed.
  Future<bool> _tryResolvePickupNow() async {
    if (_isDisposed) return false;

    UnifiedToast.info('جاري تحديد موقعك الحالي...');

    try {
      final location = await LocationService.to
          .getCurrentLocation()
          .timeout(const Duration(seconds: 10), onTimeout: () => null);

      if (_isDisposed || location == null) return false;

      mapController.currentLocation.value = location;
      final address = await LocationService.to.getAddressFromLocation(location);
      if (_isDisposed) return false;

      await mapController.confirmPickupLocation(location, address);
      return mapController.isPickupConfirmed.value;
    } catch (e) {
      logger.w('⚠️ _tryResolvePickupNow failed: $e');
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    _setupBalanceListener();

    final args = Get.arguments;
    final bool isFromDeepLink = args?['fromDeepLink'] == true;

    if (args != null && args['type'] != null) {
      riderType = args['type'];
      _saveSelectedRiderType(riderType!);
    } else {
      riderType = _getSavedRiderType();
    }

    if (isFromDeepLink) {
      logger
          .i('🎯 From Deep Link - location will be applied by DeepLinkService');
    }

    initAccountStatusMonitoring();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isDisposed) {
        mapController.clearAllTripAndDriverMarkers();
        if (mapController.currentLocation.value != null) {
          mapController
              .updateRiderLocation(mapController.currentLocation.value!);
        }
      }
    });

    _initializeAnimations();
    _setupLocationListeners();
    _checkUserProfile();
    _setupConditionalBottomSheetVisibility();

    _riderLogTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_isDisposed) return;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _quickStart();

      if (Get.isRegistered<DeepLinkService>()) {
        Future.delayed(const Duration(milliseconds: 1200), () {
          if (!_isDisposed) {
            Get.find<DeepLinkService>().applyPendingLocationIfExists();
          }
        });
      }

      if (!_isDisposed) {
        // ⚠️ Riders must NEVER be asked for "Display over other apps"
        // (SYSTEM_ALERT_WINDOW) or background location — that prompt is
        // Captain/Driver-only (see driver_home_view.dart).
        SmartNotificationFix.showIfNeeded(isDriver: false);
      }

      checkAccountStatus();

      Future.delayed(const Duration(seconds: 2), () {
        if (_isDisposed || !context.mounted) return;
        AppUpdateService().checkAndShow(context).ignore();
      });

      // After the update check, so the two never stack.
      Future.delayed(const Duration(seconds: 4), () {
        if (_isDisposed || !context.mounted) return;
        AdPopupService.showIfAvailable(context, audience: 'rider').ignore();
      });
    });

    
    everAll([
      mapController.isPickupConfirmed,
      mapController.isDestinationConfirmed,
      mapController.selectedLocation, 
      mapController.pickupLocation,   
      mapController.additionalStops,
      isPlusTrip,
      isRoundTrip,
      waitingTime,
      _appSettingsService.currentSettings,
    ], (_) {
      _fareDebounceTimer?.cancel();
      _fareDebounceTimer = Timer(const Duration(milliseconds: 400), () {
        if (mapController.isPickupConfirmed.value &&
            mapController.isDestinationConfirmed.value &&
            _appSettingsService.currentSettings.value != null &&
            mapController.pickupLocation.value != null &&
            mapController.selectedLocation.value != null) {
          _calculateFare();
        }
      });
    });
  }

  void _saveSelectedRiderType(RiderType type) {
    storage.write('selected_rider_type', type.name);
  }

  void _setupBalanceListener() {
    authController.initializeRiderBalanceListener();
  }

  RiderType? _getSavedRiderType() {
    final saved = storage.read('selected_rider_type');
    if (saved != null) {
      try {
        return RiderType.values.firstWhere((e) => e.name == saved);
      } catch (e) {
        return null;
      }
    }
    return null;
  }

  bool _userMovedMapManually = false;
  Timer? _manualMoveTimer;

  void _setupLocationListeners() {
    final tracker = UnifiedLocationTracker.to;
    tracker.startTracking();

    ever(tracker.currentLocation, (LatLng? location) {
      if (location != null && !_isDisposed) {
        _updateRiderMarker(location);

        final step = mapController.currentStep.value;
        
        if (!_userMovedMapManually &&
            !shouldShowBottomSheet.value &&
            step == 'pickup') {
          mapController.animatedMapMove(location, 16.0, this);
        }
      }
    });
  }

  void _updateRiderMarker(LatLng location) {
    if (_isDisposed) return;

    mapController.markers.removeWhere((m) =>
        m.key.toString().contains('rider') ||
        m.key.toString().contains('driver'));

    final newMarker = MapMarkerService.createMarker(
      type: MarkerType.riderLocationCircle,
      location: location,
      id: 'rider',
    );

    MapMarkerService.updateMarkerInList(mapController.markers, newMarker);
    mapController.markers.refresh();

    final step = mapController.currentStep.value;
    if (!_userMovedMapManually &&
        step == 'none' &&
        !shouldShowBottomSheet.value) {
      mapController.mapCenter.value = location;
    }
  }

  Future<void> _quickStart() async {
    if (_isDisposed) return;

    try {
      mapController.clearAllTripAndDriverMarkers();

      await _checkActiveTripAndRedirect();
      await checkAccountStatus(showDialogs: false);

      if (_isDisposed || Get.currentRoute != AppRoutes.RIDER_HOME) return;

      await mapController.refreshCurrentLocation();

      if (_isDisposed) return;

      if (mapController.currentLocation.value != null) {
        mapController.startLocationSelection('pickup');
        _hideBottomSheetForSelection();
      }
    } catch (e) { logSwallowed('rider_home:370', e); }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _riderLogTimer?.cancel();
    _fareDebounceTimer?.cancel();
    _manualMoveTimer?.cancel();
    mapController.stopMapAnimation();
    _slideController.dispose();
    _priceAnimationController.dispose();
    _bottomSheetController.dispose();
    disposeAccountStatusMixin();
    super.dispose();
  }

  void _hideBottomSheetForSelection() {
    if (_isDisposed) return;
    if (shouldShowBottomSheet.value) {
      shouldShowBottomSheet.value = false;
      if (_bottomSheetController.isAttached) {
        _bottomSheetController.animateTo(0.0,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut);
      }
    }
  }

  void _showBottomSheetAfterSelection() {
    if (_isDisposed) return;
    if (!shouldShowBottomSheet.value) {
      shouldShowBottomSheet.value = true;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isDisposed &&
          shouldShowBottomSheet.value &&
          _bottomSheetController.isAttached &&
          _bottomSheetController.size < 0.35) {
        try {
          _bottomSheetController.animateTo(
            0.35,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
          );
        } catch (e) { logSwallowed('rider_home:415', e); }
      }
    });
  }

  void _initializeAnimations() {
    _slideController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );

    _priceAnimationController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 1),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _slideController,
      curve: Curves.easeOut,
    ));

    _priceAnimation = Tween<double>(
      begin: 1.0,
      end: 1.1,
    ).animate(CurvedAnimation(
      parent: _priceAnimationController,
      curve: Curves.elasticOut,
    ));
  }

  void _setupConditionalBottomSheetVisibility() {
    ever(mapController.currentStep, (String step) {
      if (_isDisposed) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_isDisposed) return;
        if (step != 'none') {
          _hideBottomSheetForSelection();
        } else {
          _evaluateAndShowBottomSheet();
        }
      });
    });

    ever(mapController.isPickupConfirmed, (_) => _evaluateAndShowBottomSheet());
    ever(mapController.isDestinationConfirmed,
        (_) => _evaluateAndShowBottomSheet());

    ever(mapController.actionHistory, (_) => _evaluateAndShowBottomSheet());
  }

  void _evaluateAndShowBottomSheet() {
    if (_isDisposed) return;

    final bool isSelectionActive = mapController.currentStep.value != 'none';
    final bool hasRequiredLocations = mapController.isPickupConfirmed.value &&
        mapController.isDestinationConfirmed.value;

    if (!isSelectionActive && hasRequiredLocations) {
      _showBottomSheetAfterSelection();
    } else {
      _hideBottomSheetForSelection();
    }
  }

  void _toggleBottomSheet() {
    if (!_isDisposed && shouldShowBottomSheet.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_isDisposed || !_bottomSheetController.isAttached) return;

        try {
          double currentSize = _bottomSheetController.size;
          double targetSize = currentSize > 0.35 ? 0.35 : 0.1;
          if (currentSize == 0.1) {
            targetSize = 0.35;
          } else if (currentSize == 0.35) targetSize = 0.1;

          _bottomSheetController.animateTo(
            targetSize,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
          );
        } catch (e) { logSwallowed('rider_home:499', e); }
      });
    }
  }

  void _checkUserProfile() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final user = authController.currentUser.value;
      if (user != null) {
        final bool missingName = ((user.name).trim().isEmpty);
        final bool missingPhone = ((user.phone).trim().isEmpty);
        if (missingName || missingPhone) {
          Get.toNamed(AppRoutes.RIDER_PROFILE_COMPLETION);
        }
      }
    });
  }

  void _animatePriceChange() {
    if (_isDisposed) return;
    try {
      _priceAnimationController.reset();
      _priceAnimationController.forward();
    } catch (e) { logSwallowed('rider_home:522', e); }
  }

  Widget _buildDebugTripButton() {
    return PositionedDirectional(
      top: MediaQuery.of(context).padding.top + 130,
      end: 10,
      child: Column(
        children: [
          const SizedBox(height: 8),
          Obx(() {
            final sim = Get.find<UnifiedLocationTracker>();
            final isRunning = sim.isSimulating.value;
            return FloatingActionButton(
              mini: true,
              backgroundColor: isRunning ? Colors.red : Colors.green.shade700,
              heroTag: 'sim_btn',
              onPressed: () {
                if (isRunning) {
                  sim.stopSimulation();
                } else {
                  sim.startSimulation(
                    origin: mapController.currentLocation.value,
                    speedKmh: 30,
                    steps: 30,
                  );
                }
              },
              child:
                  Icon(isRunning ? Icons.stop : Icons.directions_run, size: 18),
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: PopScope(
        canPop: false,
        onPopInvoked: (bool didPop) async {
          if (didPop) return;

          if (mapController.currentStep.value != 'none') {
            mapController.currentStep.value = 'none';
            mapController.showConfirmButton.value = false;
            return;
          }

          if (mapController.actionHistory.isNotEmpty) {
            mapController.undoLastAction();

            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mapController.isPickupConfirmed.value) {
                mapController.startLocationSelection('pickup');
              } else if (!mapController.isDestinationConfirmed.value) {
                mapController.startLocationSelection('destination');
              }
            });

            return;
          }

          mapController.clearTripMarkersKeepUserLocation();
          isPlusTrip.value = false;
          isRoundTrip.value = false;
          waitingTime.value = 0;
          totalFare.value = 0.0;
          baseFare.value = 0.0;
          paymentMethod.value = 'cash';
          appliedDiscountCode.value = '';
          appliedDiscountAmount.value = 0.0;
          shouldShowBottomSheet.value = false;

          Get.offAllNamed(AppRoutes.Rider_TYPE_SELECTION);
        },
        child: Scaffold(
          key: _scaffoldKey,
          drawer: RiderDrawer(authController: authController),
          body: Stack(
            children: [
              Obx(() {
                final _ = mapController.markers.length;
                return QuickMap.forHome(
                  mapController.mapController,
                  mapController.mapCenter.value,
                  16,
                  mapController.markers.toList(),
                  onPositionChanged: (camera, hasGesture) {
                    if (hasGesture) {
                      _userMovedMapManually = true;
                      _manualMoveTimer?.cancel();
                      _manualMoveTimer = Timer(
                        const Duration(seconds: 5),
                        () => _userMovedMapManually = false,
                      );
                    } else {
                      _userMovedMapManually = false;
                    }
                    mapController.mapCenter.value = camera.center;
                  },
                );
              }),
              Obx(() {
                if (isAccountBanned.value || isAccountSuspended.value) {
                  return const SizedBox.shrink();
                }
                return LocationConfirmationSection(
                  mapController: mapController,
                  onConfirm: _confirmCurrentLocation,
                );
              }),
              CenterLocationPin(mapController: mapController),
              const ExpandableSearchBar(),
              SelectionCancelButton(
                mapController: mapController,
                onCancel: _showBottomSheetAfterSelection,
              ),
              PositionedDirectional(
                top: MediaQuery.of(context).padding.top + 40,
                start: 10,
                child: SmartBalanceWidget(
                  balance: authController.currentBalance.value,
                  isDriver: false,
                  onTap: () => Get.toNamed(AppRoutes.RIDER_WALLET),
                ),
              ),
              _buildNotificationIcon(),
              // Drawn after the wallet badge and bell so the suggestions panel
              // covers them instead of being covered.
              const SearchResultsOverlay(),
              GoToMyLocationButton(onPressed: () {
                
                final realLoc = UnifiedLocationTracker.to.currentLocation.value
                    ?? mapController.currentLocation.value;
                if (realLoc != null) {
                  mapController.mapController.move(realLoc, 16.0);
                  mapController.mapCenter.value = realLoc;
                }
              }),
              if (kDebugMode) _buildDebugTripButton(),
              Obx(() {
                if (shouldShowBottomSheet.value &&
                    _appSettingsService.isSettingsLoaded.value) {
                  return AnimatedPositionedDirectional(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeInOut,
                    bottom: 5,
                    start: 5,
                    end: 5,
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeInOut,
                      child: IntrinsicHeight(
                        child: BookingBottomSheet(
                          bottomSheetController: _bottomSheetController,
                          mapController: mapController,
                          authController: authController,
                          tripController: tripController,
                          baseFare: baseFare,
                          totalFare: totalFare,
                          isCalculatingFare: isCalculatingFare,
                          riderType: riderType,
                          isPlusTrip: isPlusTrip,
                          isRoundTrip: isRoundTrip,
                          waitingTime: waitingTime,
                          paymentMethod: paymentMethod,
                          appliedDiscountCode: appliedDiscountCode,
                          onToggleBottomSheet: _toggleBottomSheet,
                          onHideBottomSheet: _hideBottomSheetForSelection,
                          onShowBottomSheet: _showBottomSheetAfterSelection,
                          onCalculateFare: _calculateFare,
                          onAnimatePriceChange: _animatePriceChange,
                          onRequestTrip: _requestTrip,
                          onShowError: _showError,
                          priceAnimation: _priceAnimation,
                        ),
                      ),
                    ),
                  );
                }
                return const SizedBox.shrink();
              }),
            ],
          ),
        ),
      ),
    );
  }

  void _calculateFare() async {
    if (_isDisposed) return;

    final settings = _appSettingsService.currentSettings.value;
    if (settings == null) return;

    final from = mapController.pickupLocation.value;
    final to = mapController.selectedLocation.value;

    
    if (from == null || to == null) {
      logger.w('⚠️ [FARE] لم يتم تحديد الانطلاق أو الوصول');
      return;
    }

    
    final straightLineSanity = LocationService.to.calculateDistance(from, to);
    if (straightLineSanity < 0.05) {
      logger.w('⚠️ [FARE] الانطلاق والوصول في نفس المكان تقريباً');
      
    }

    isCalculatingFare.value = true;
    try {
      

      
      double mainDistanceKm;
      final sameRoute = _lastFareFrom == from &&
          _lastFareTo == to &&
          _lastMainDistanceKm != null;
      if (sameRoute) {
        mainDistanceKm = _lastMainDistanceKm!;
      } else {
        try {
          mainDistanceKm = await LocationService.to
              .calculateTotalDistanceWithStops(pickup: from, destination: to)
              .timeout(const Duration(seconds: 8));
          if (mainDistanceKm.isNaN || mainDistanceKm.isInfinite || mainDistanceKm < 0) {
            mainDistanceKm = LocationService.to.calculateDistance(from, to);
          }
        } catch (_) {
          mainDistanceKm = LocationService.to.calculateDistance(from, to);
          logger.w('[FARE] mainDist API timeout, using Haversine: ${mainDistanceKm.toStringAsFixed(2)} km');
        }
        _lastFareFrom = from;
        _lastFareTo = to;
        _lastMainDistanceKm = mainDistanceKm;
      }

      
      final stops = mapController.additionalStops;
      final List<double> segmentDistances = [];

      if (stops.isNotEmpty) {
        LatLng lastPoint = to;
        for (final stop in stops) {
          double dist;
          try {
            dist = await LocationService.to
                .calculateTotalDistanceWithStops(
                    pickup: lastPoint, destination: stop.location)
                .timeout(const Duration(seconds: 8));
            if (dist.isNaN || dist.isInfinite || dist <= 0) {
              dist = LocationService.to.calculateDistance(lastPoint, stop.location);
            }
          } catch (_) {
            dist = LocationService.to.calculateDistance(lastPoint, stop.location);
            logger.w('[FARE] stop dist API timeout, fallback: ${dist.toStringAsFixed(2)} km');
          }
          segmentDistances.add(dist);
          lastPoint = stop.location;
        }
      }

      if (_isDisposed) return;

      
      final calculatedFareValue = _appSettingsService.calculateTotalFare(
        distanceKm: mainDistanceKm,
        isPlusTrip: isPlusTrip.value,
        isRoundTrip: isRoundTrip.value,
        waitingTimeMinutes: waitingTime.value,
        additionalStopsCount: segmentDistances.length, 
        stopDistancesKm: segmentDistances,
      );

      
      totalFare.value = calculatedFareValue;
      
      
      baseFare.value = mainDistanceKm * settings.perKmRate;
      baseFare.value = math.max(baseFare.value, settings.minimumFare);

      
      double totalDistSum = mainDistanceKm + (segmentDistances.fold(0.0, (a, b) => a + b));
      logger.i(
        '📏 [FARE_CALC] \n'
        'الأساسية: ${mainDistanceKm.toStringAsFixed(2)} كم\n'
        'المحطات: ${segmentDistances.map((e) => e.toStringAsFixed(2)).toList()} كم\n'
        'إجمالي المسافة: ${totalDistSum.toStringAsFixed(2)} كم\n'
        'السعر النهائي: ${calculatedFareValue.toStringAsFixed(0)} د.ع'
      );

      _animatePriceChange();
      
    } catch (e) {
      logger.e('❌ [FARE] خطأ أثناء حساب المسافات: $e');
      
      totalFare.value = 0.0;
    } finally {
      if (!_isDisposed) {
        isCalculatingFare.value = false;
      }
    }
  }
  
  Future<void> _confirmCurrentLocation() async {
    try {
      await mapController
          .confirmPinLocation()
          .timeout(const Duration(seconds: 10));
    } on TimeoutException {
      _showError('انتهت مهلة العملية، يرجى المحاولة مرة أخرى');
    } catch (e) {
      _showError('حدث خطأ غير متوقع أثناء تثبيت الموقع');
    }
  }

  Future<void> _checkActiveTripAndRedirect() async {
    await tripController.checkActiveTrip();
    final activeTrip = tripController.activeTrip.value;

    if (activeTrip != null &&
        activeTrip.status != TripStatus.cancelled &&
        activeTrip.status != TripStatus.completed) {
      Get.offNamed(AppRoutes.RIDER_TRIP_TRACKING);

      Get.snackbar(
        'رحلة نشطة',
        'لديك رحلة جارية، تم نقلك لصفحة المتابعة',
        snackPosition: SnackPosition.TOP,
        backgroundColor: AppColors.primary,
        colorText: AppColors.white,
        duration: const Duration(seconds: 3),
      );
    }
  }

  Future<void> _proceedWithTripRequest({required bool isRush}) async {
    if (_isDisposed) return;

    final pickupLatLng = mapController.pickupLocation.value!;
    final destLatLng = mapController.selectedLocation.value!;

    String pickupAddress = mapController.pickupAddress.value;
    if (pickupAddress.isEmpty) {
      pickupAddress =
          await LocationService.to.getAddressFromLocation(pickupLatLng);
      if (_isDisposed) return;
    }

    String destinationAddress = mapController.selectedAddress.value;
    if (destinationAddress.isEmpty) {
      destinationAddress =
          await LocationService.to.getAddressFromLocation(destLatLng);
      if (_isDisposed) return;
    }

    final pickup = LocationPoint(
        lat: pickupLatLng.latitude,
        lng: pickupLatLng.longitude,
        address: pickupAddress);

    final destination = LocationPoint(
        lat: destLatLng.latitude,
        lng: destLatLng.longitude,
        address: destinationAddress);

    logger.i('🚕 [REQUEST] pickup=$pickup | dest=$destination | fare=${totalFare.value}');

    final tripDetails = {
      'riderType': riderType ?? RiderType.regularTaxi,
      'isPlusTrip': isPlusTrip.value,
      'additionalStops': mapController.additionalStops.toList(),
      'isRoundTrip': isRoundTrip.value,
      'waitingTime': waitingTime.value,
      'totalFare': totalFare.value,
      'isRush': isRush,
      'paymentMethod': paymentMethod.value,
      'skipPaymentPage': paymentMethod.value == 'cash',
      'discountCode': appliedDiscountCode.value.isNotEmpty ? appliedDiscountCode.value : null,
      
      'discountAmount': appliedDiscountAmount.value > 0 ? appliedDiscountAmount.value : null,
      'originalFare': appliedDiscountAmount.value > 0
          ? (totalFare.value + appliedDiscountAmount.value)
          : totalFare.value,
    };

    if (!_isDisposed) {
      Get.dialog(
        const PopScope(
          canPop: false,
          child: Center(child: CircularProgressIndicator()),
        ),
        barrierDismissible: false,
      );

      try {
        tripController
            .requestTrip(
              pickup: pickup,
              destination: destination,
              details: tripDetails,
            )
            .catchError((e) => logger.e('خطأ في طلب الرحلة: $e'));

        await Future.delayed(const Duration(milliseconds: 500));
        Get.back();

        Get.offNamed(AppRoutes.RIDER_SEARCHING, arguments: {
          'pickup': pickup,
          'destination': destination,
          'estimatedFare': totalFare.value,
          'estimatedDuration': LocationService.to.estimateDuration(
            LocationService.to.calculateDistance(
              pickup.latLng,
              destination.latLng,
            ),
          ),
        });
      } catch (e) {
        Get.back();
        _showError('حدث خطأ، يرجى المحاولة مرة أخرى');
      }
    }
  }

  void _showError(String message) {
    if (_isDisposed) return;

    Get.snackbar(
      'خطأ',
      message,
      snackPosition: SnackPosition.TOP,
      backgroundColor: Colors.red,
      colorText: Colors.white,
      duration: const Duration(seconds: 3),
      margin: const EdgeInsets.all(16),
      borderRadius: 12,
    );
  }
}
