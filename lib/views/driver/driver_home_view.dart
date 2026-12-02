import 'dart:async';
import 'dart:math' as math;
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/core/theme/app_spacing.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/mixins/error_handling_mixin.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/services/map_services/map_marker_service.dart';
import 'package:basra_taksi/services/map_services/map_singleton_service.dart';
import 'package:basra_taksi/services/map_services/trip_markers_manager.dart';
import 'package:basra_taksi/services/notification/notification_fix_dialog.dart';
import 'package:basra_taksi/services/app_update_service.dart';
import 'package:basra_taksi/services/ad_popup_service.dart';
import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:basra_taksi/utils/ui/unified_toast.dart';
import 'package:basra_taksi/views/common/admin_notification_badge_widget.dart';
import 'package:basra_taksi/views/driver/driver_card_request_widgets.dart';
import 'package:basra_taksi/views/rider/rider_widgets/go_to_my_current_location.dart';
import 'package:basra_taksi/services/app_settings_service.dart';
import 'package:basra_taksi/views/shared/adaptive_map_container.dart';
import 'package:basra_taksi/widgets/smart_balance_widget.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../../controllers/auth_controller.dart';
import '../../controllers/driver_controller.dart';
import '../../controllers/my_map_controller.dart';
import '../../services/unified_location_tracker.dart';
import '../../routes/app_routes.dart';
import '../../mixins/account_status_mixin.dart';
import 'widgets/online_toggle.dart';
import '../../services/socket_location_service.dart';
import 'driver_home_drawer.dart';

class DriverHomeView extends StatefulWidget {
  const DriverHomeView({super.key});

  @override
  State<DriverHomeView> createState() => _DriverHomeViewState();
}

class _DriverHomeViewState extends State<DriverHomeView>
    with
        AccountStatusMixin,
        _DriverStatusHandler,
        ErrorHandlingMixin,WidgetsBindingObserver ,
        TickerProviderStateMixin {
  @override
  final AuthController authController = Get.find<AuthController>();
  final DriverController driver = Get.find<DriverController>();
  final MyMapController map = Get.find<MyMapController>();
  late AnimationController _slideController;
  late Animation<Offset> _slideAnimation;
  Timer? tripRequestTimer;
  final bool _isDebtDialogShown = false;
  RiderType? _riderType;
  final GetStorage storage = GetStorage();

  LatLng? _previousLocation;
  double _currentBearing = 0.0;
  Worker? _tripRequestsWorker;
  Worker? _locationWorker;
  String? _lastShownTripId;
  final bool _isProcessingAccept = false;

  final ValueNotifier<bool> _isExpansionTileOpen = ValueNotifier<bool>(false);
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
  WidgetsBinding.instance.addObserver(this);
  WakelockPlus.enable();
  initAccountStatusMonitoring();
  _initializeSlideAnimation();

  WidgetsBinding.instance.addPostFrameCallback((_) {
    // Captain/Driver flow: also asks for full-screen-intent + battery exemption.
    SmartNotificationFix.showIfNeeded(isDriver: true);
  });

    Future.microtask(() async {
      _tripRequestsWorker?.dispose();
      _tripRequestsWorker =
          ever(driver.tripRequests, (trips) => _handleTripRequestsUI(trips));

      await driver.checkActiveTrip();

      final lock = storage.read('paymentLock');
      if (lock != null && lock['status'] == 'pending') {
        final expiry = lock['expiresAt'] != null
            ? DateTime.tryParse(lock['expiresAt'])
            : null;
        final isExpired = expiry != null && DateTime.now().isAfter(expiry);
        if (!isExpired) {
          logger.i('🔒 paymentLock detected – redirecting to payment page');
          Get.offNamed(AppRoutes.DRIVER_PAYMENT_CONFIRMATION);
          return;
        } else {
          storage.remove('paymentLock');
        }
      }

      if (driver.currentTrip.value == null &&
          !driver.isOnTrip.value &&
          driver.isOnline.value) {
        driver.startListeningForRequests();
        driver.startLocationUpdates();

        if (driver.tripRequests.isNotEmpty) {
          _handleTripRequestsUI(driver.tripRequests);
        }
      }

      checkAccountStatus();
      _setupDriverLocationListener();

      if (Get.isRegistered<SocketLocationService>()) {
        Get.find<SocketLocationService>().listenForBalanceUpdates();
      }

      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) AppUpdateService().checkAndShow(context).ignore();
      });

      // After the update check, so the two never stack; skipped while a ride request is on screen.
      Future.delayed(const Duration(seconds: 4), () {
        if (!mounted) return;
        AdPopupService.showIfAvailable(
          context,
          audience: 'driver',
          // Never over a ride request, the approval/review screen, a ban/suspension or the debt lock.
          canShow: () =>
              driver.tripRequests.isEmpty &&
              !isPendingApproval.value &&
              !isEditingProfile.value &&
              !isAccountBanned.value &&
              !isAccountSuspended.value &&
              !hasDebtLimit.value,
        ).ignore();
      });
    });
  }

  Widget _buildDebtLimitScreen() {
    final debtLimit = AppSettingsService.to.driverDebtLimitIqD;
    return Scaffold(
      backgroundColor: context.palette.background,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const SizedBox(height: 40),
                TweenAnimationBuilder(
                  tween: Tween<double>(begin: 0.85, end: 1.05),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeInOut,
                  builder: (context, double scale, child) {
                    return Transform.scale(
                      scale: scale,
                      child: Container(
                        padding: const EdgeInsets.all(28),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [Colors.red.shade300, Colors.red.shade700],
                            begin: AlignmentDirectional.topEnd,
                            end: AlignmentDirectional.bottomStart,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.red.withValues(alpha: 0.35),
                              blurRadius: 24,
                              spreadRadius: 6,
                            ),
                          ],
                        ),
                        child: const Icon(Icons.account_balance_wallet_outlined,
                            size: 72, color: Colors.white),
                      ),
                    );
                  },
                  onEnd: () {
                    if (mounted) setState(() {});
                  },
                ),
                const SizedBox(height: 32),
                Text(
                  '⛔ تجاوزت حد الديون',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: Colors.red.shade700,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.danger.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: AppColors.danger.withValues(alpha: 0.35),
                        width: 1.5),
                  ),
                  child: Column(
                    children: [
                      Text(
                        'وصل رصيدك إلى الحد المحدد',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: context.palette.textPrimary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'لن تتمكن من استقبال أي رحلات جديدة حتى تسديد ديونك. يرجى شحن رصيدك للمتابعة.',
                        style: TextStyle(
                            fontSize: 15,
                            color: context.palette.textSecondary,
                            height: 1.5),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: AppColors.warning.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.warning_amber_rounded,
                          color: Colors.orange.shade700, size: 28),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('حد الديون المسموح',
                                style: TextStyle(
                                    fontSize: 13,
                                    color: context.palette.textSecondary)),
                            Text(
                              '${debtLimit.toStringAsFixed(0)} د.ع',
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: AppColors.warning,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => Get.toNamed(AppRoutes.DRIVER_WALLET),
                    icon: const Icon(Icons.account_balance_wallet, size: 22),
                    label: const Text('شحن الرصيد الآن',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.successDark,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      elevation: 4,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => authController.signOut(),
                    icon: const Icon(Icons.logout, size: 20),
                    label: const Text('تسجيل الخروج',
                        style: TextStyle(fontSize: 16)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: context.palette.textSecondary,
                      side: BorderSide(color: context.palette.border),
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const Duration _manualMapCooldown = Duration(seconds: 45);
  static const Duration _mapLayoutSettleDelay = Duration(milliseconds: 450);

  /// Last pan / pinch by the driver. For [_manualMapCooldown] after it, nothing automatic
  /// (GPS stream, request switching, marker cleanup) may move the camera.
  DateTime? _lastUserMapInteraction;

  /// True while the camera is framed on a request's route: GPS ticks must not pull it
  /// back to the driver. Cleared by the recenter button or when the requests are gone.
  bool _cameraHeldOnRequest = false;

  bool get _isInManualMapCooldown {
    final last = _lastUserMapInteraction;
    return last != null && DateTime.now().difference(last) < _manualMapCooldown;
  }

  bool get _isAutoCenterBlocked =>
      _isInManualMapCooldown || _cameraHeldOnRequest;

  void _markUserMapInteraction() => _lastUserMapInteraction = DateTime.now();

  /// A request that appears while none is shown always frames its route (after waiting for
  /// the map to finish shrinking to make room for the request card). Switching between
  /// requests re-frames only when the driver isn't exploring the map.
  void _fitCameraToRequest(TripModel trip, {required bool isFirstRequest}) {
    if (!isFirstRequest && _isInManualMapCooldown) return;
    if (isFirstRequest) _lastUserMapInteraction = null;
    _cameraHeldOnRequest = true;

    final delay = isFirstRequest ? _mapLayoutSettleDelay : Duration.zero;
    Future.delayed(delay, () {
      if (!mounted) return;
      final isStillShown = driver.tripRequests.any((t) => t.id == trip.id);
      if (!isStillShown) return;
      if (!isFirstRequest && _isInManualMapCooldown) return;
      map.fitBoundsForTripRequest(trip, this);
    });
  }

  void _setupDriverLocationListener() {
    final tracker = UnifiedLocationTracker.to;
    _locationWorker = ever(tracker.currentLocation, (LatLng? loc) {
      if (loc == null || !mounted) return;

      if (_previousLocation != null) {
        _currentBearing = MapMarkerService.calculateBearingFromMovement(
            _previousLocation!, loc);
      }
      _previousLocation = loc;
      map.updateDriverLocationMarker(loc, bearing: _currentBearing);

      if (!_isAutoCenterBlocked && mounted) {
        map.animatedMapMove(loc, 16.0, this);
      }
    });
  }

  Widget _buildNotificationIcon() {
    return AdminNotificationBadgeWidget(
      top: MediaQuery.of(context).padding.top + 30,
      end: 10,
      onTap: () => Get.toNamed(AppRoutes.DRIVER_NOTIFICATIONS),
    );
  }

  void _showTripMarkersOnMap(TripModel trip) {
    if (_lastShownTripId == trip.id) return;
    final isFirstRequest = _lastShownTripId == null;
    _lastShownTripId = trip.id;

    map.markers.removeWhere((m) {
      if (m.key is! ValueKey) return false;
      final k = (m.key as ValueKey).value.toString();
      return k.startsWith('pickup_trip_') ||
          k.startsWith('destination_trip_') ||
          k.startsWith('additionalStop_trip_') ||
          k.startsWith('pickup_point') ||
          k.startsWith('destination_point');
    });

    TripMarkersManager.setupTripMarkers(
      markers: map.markers,
      trip: trip,
      driverLocation: driver.currentLocation.value,
      driverBearing: _currentBearing,
      isDriverView: true,
    );

    map.markers.refresh();

    _fitCameraToRequest(trip, isFirstRequest: isFirstRequest);
  }

  void _handleTripRequestsUI(List<TripModel> trips) {
    if (!mounted) return;
    if (trips.isNotEmpty) {
      // A ride request is time-critical: it must never sit behind an ad.
      AdPopupService.closeIfOpen();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_slideController.status != AnimationStatus.completed) {
          _slideController.forward();
        }
        if (driver.tripRequests.isNotEmpty) {
          _showTripMarkersOnMap(driver.tripRequests[driver.currentTripIndex
              .clamp(0, driver.tripRequests.length - 1)]);
        }
      });
    } else {
      _slideController.reverse();
      _clearTripMarkers();
    }
  }

  void _initializeSlideAnimation() {
    _slideController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero).animate(
      CurvedAnimation(parent: _slideController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    WakelockPlus.disable();
    _locationWorker?.dispose();
    _tripRequestsWorker?.dispose();
    map.stopMapAnimation();
    _slideController.stop();
    _slideController.dispose();
    disposeAccountStatusMixin();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (state == AppLifecycleState.resumed) {
      logger.i('🟢 الكابتن عاد.. جاري تحديث البيانات');

      if (driver.isOnline.value) {
        driver.startListeningForRequests();
      }

      Future.microtask(() async {
        await driver.checkActiveTrip();
        if (driver.currentTrip.value == null && driver.isOnline.value) {
          await driver.fetchPendingRequests();
          if (driver.tripRequests.isNotEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _handleTripRequestsUI(driver.tripRequests);
            });
          }
        }
      });
    } else if (state == AppLifecycleState.paused) {
      _stopTripRequestTimer();
    }
  }

  Widget _buildTripRequestsSection() {
    return Obx(() {
      if (driver.tripRequests.isEmpty || driver.currentTrip.value != null) {
        return const SizedBox.shrink();
      }
      return Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.54,
            minHeight: 250,
          ),
          margin: const EdgeInsetsDirectional.only(
            bottom: 10,
            start: 10,
            end: 10,
          ),
          decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 16,
                spreadRadius: 1,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildHeaderSlider(),
              Expanded(
                child: PageView.builder(
                  controller: driver.tripRequestsController,
                  itemCount: driver.tripRequests.length,
                  onPageChanged: (index) {
                    if (index < driver.tripRequests.length) {
                      driver.currentTripIndex = index;
                      _showTripMarkersOnMap(driver.tripRequests[index]);
                    }
                  },
                  itemBuilder: (context, index) {
                    return Obx(() {
                      if (index >= driver.tripRequests.length) {
                        return const SizedBox.shrink();
                      }
                      final trip = driver.tripRequests[index];
                      return TripRequestWidgets.buildTripRequestCard(
                        trip: trip,
                        index: index,
                        getRiderInfo: _getRiderInfo,
                        tripRequestsController: driver.tripRequestsController,
                        isExpansionTileOpen: _isExpansionTileOpen,
                        onTripAcceptedByOther: () => _removeTripFromList(trip.id),
                        onTripExpired: () => _removeTripFromList(trip.id),
                      );
                    });
                  },
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    // Opaque black behind the safe area keeps the status/navigation bar zones
    // clean and identical to the rider home screen.
    return ColoredBox(
      color: Colors.black,
      child: SafeArea(
      child: Scaffold(
      key: _scaffoldKey,
      drawer: DriverDrawer(),
      body: Stack(
          children: [
            Obx(() {
              final hasRequests = driver.tripRequests.isNotEmpty;
              return AdaptiveMapContainer(
                hasContent: hasRequests,
                minMapHeightFraction: 0.55,
                mapWidget: Stack(
                  children: [
                    Obx(() {
                      final markersToShow = map.markers.toList();

                      return QuickMap.forHome(
                        map.mapController,
                        map.mapCenter.value,
                        16,
                        markersToShow,
                        onUserGesture: _markUserMapInteraction,
                        onPositionChanged: (camera, hasGesture) {
                          map.mapCenter.value = camera.center;
                        },
                      );
                    }),
                    Obx(() {
                      if (isAccountBanned.value || isAccountSuspended.value) {
                        return const SizedBox.shrink();
                      }
                      return const OnlineToggle();
                    }),
                    if (kDebugMode) _buildDebugTripButton(),
                    _buildMenuButton(),
                    PositionedDirectional(
                      top: MediaQuery.of(context).padding.top + 30,
                      start: 10,
                      child: SmartBalanceWidget(
                        balance: authController.currentBalance.value,
                        isDriver: true,
                        onTap: () => Get.toNamed(AppRoutes.DRIVER_WALLET),
                      ),
                    ),
                    _buildNotificationIcon(),
                    GoToMyLocationButton(
                      onPressed: () {
                        // Explicit recenter: resume following the driver right away.
                        _lastUserMapInteraction = null;
                        _cameraHeldOnRequest = false;
                        final driverLoc = driver.currentLocation.value;
                        if (driverLoc != null) {
                          map.animatedMapMove(driverLoc, 16.0, this);
                        }
                      },
                    ),
                    Obx(() {
                      if (isEditingProfile.value) {
                        return _buildPendingApprovalScreen(true);
                      } else if (isPendingApproval.value) {
                        final user = authController.currentUser.value;
                        final isEditing =
                            user != null && user.isEditing == true;
                        final isApproved =
                            user != null && user.isApproved == false;

                        if (isEditing) {
                          return _buildPendingApprovalScreen(true);
                        }

                        if (isApproved) {
                          return _buildPendingApprovalScreen(false);
                        }
                      } else if (hasDebtLimit.value) {
                        return _buildDebtLimitScreen();
                      }
                      return const SizedBox.shrink();
                    }),
                  ],
                ),
                bottomContent: hasRequests
                    ? SlideTransition(
                        position: _slideAnimation,
                        child: _buildTripRequestsSection(),
                      )
                    : null,
              );
            }),
          ],
        ),
      ),
      ),
    );
  }

  void _stopTripRequestTimer() {
    tripRequestTimer?.cancel();
    tripRequestTimer = null;
  }

  void _restartTripRequestTimer() {
    _stopTripRequestTimer();
    _startTripRequestTimer();
    if (driver.tripRequestsController.hasClients &&
        driver.tripRequests.isNotEmpty) {
      final targetIndex = driver.currentTripIndex.clamp(
        0,
        driver.tripRequests.length - 1,
      );
      driver.tripRequestsController.animateToPage(
        targetIndex,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _startTripRequestTimer() {
    _stopTripRequestTimer();
    if (driver.tripRequests.length > 1) {
      tripRequestTimer = Timer.periodic(const Duration(seconds: 8), (timer) {
        if (driver.tripRequests.length > 1) {
          int nextIndex =
              (driver.currentTripIndex + 1) % driver.tripRequests.length;
          driver.currentTripIndex = nextIndex;

          if (driver.tripRequestsController.hasClients) {
            driver.tripRequestsController.animateToPage(
              nextIndex,
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeInOutQuad,
            );
          }
        } else {
          _stopTripRequestTimer();
        }
      });
    }
  }

  Future<UserModel?> _getRiderInfo(String riderId) async {
    try {
      return await authController.getUserById(riderId);
    } catch (e) {
      logger.e('❌ خطأ في جلب بيانات الراكب: $e');
      return null;
    }
  }

  void _removeTripFromList(String tripId) {
    if (!mounted) return;

    driver.tripRequests.removeWhere((trip) => trip.id == tripId);

    if (driver.currentTripIndex >= driver.tripRequests.length &&
        driver.tripRequests.isNotEmpty) {
      driver.currentTripIndex = driver.tripRequests.length - 1;
      if (driver.tripRequestsController.hasClients) {
        driver.tripRequestsController.jumpToPage(driver.currentTripIndex);
      }
    } else if (driver.tripRequests.isEmpty) {
      driver.currentTripIndex = 0;
      _clearTripMarkers();
    }

    logger.i('✅ تم إزالة الرحلة $tripId من القائمة');
  }

  void _clearTripMarkers() {
    if (!mounted) return;
    _lastShownTripId = null;
    _cameraHeldOnRequest = false;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      TripMarkersManager.clearAllTripMarkers(map.markers);
      map.polylines.clear();

      final driverLoc = driver.currentLocation.value;
      if (driverLoc != null) {
        map.updateDriverLocationMarker(driverLoc, bearing: _currentBearing);
        if (!_isInManualMapCooldown) map.mapController.move(driverLoc, 16.0);
      }
    });
  }

  Widget _buildArrowButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [Colors.orange.shade400, Colors.orange.shade600],
            begin: AlignmentDirectional.topEnd,
            end: AlignmentDirectional.bottomStart,
          ),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.orange.withValues(alpha: 0.4),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: IconButton(
          icon: Icon(icon, color: Colors.white, size: 18),
          onPressed: onTap,
          padding: const EdgeInsets.all(3),
          constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
        ),
      ),
    );
  }

  void _goToPreviousTripRequest() {
    if (driver.tripRequests.isNotEmpty &&
        driver.tripRequestsController.hasClients) {
      int prevIndex =
          (driver.currentTripIndex - 1 + driver.tripRequests.length) %
              driver.tripRequests.length;
      driver.tripRequestsController.animateToPage(
        prevIndex,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );

      _lastShownTripId = null;
      _showTripMarkersOnMap(driver.tripRequests[prevIndex]);
    }
  }

  void _goToNextTripRequest() {
    if (driver.tripRequests.isNotEmpty &&
        driver.tripRequestsController.hasClients) {
      int nextIndex =
          (driver.currentTripIndex + 1) % driver.tripRequests.length;
      driver.tripRequestsController.animateToPage(
        nextIndex,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeInOut,
      );
      _lastShownTripId = null;
      _showTripMarkersOnMap(driver.tripRequests[nextIndex]);
    }
  }

  Widget _buildHeaderSlider() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 4),
      child: Obx(() {
        if (driver.tripRequests.length <= 1) {
          return const SizedBox.shrink();
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (driver.tripRequests.length > 1)
              _buildArrowButton(
                icon: Icons.keyboard_double_arrow_right_sharp,
                onTap: _goToPreviousTripRequest,
              )
            else
              const SizedBox(width: 30),
            Text(
              'طلبات الرحلات',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: context.palette.textPrimary,
              ),
            ),
            if (driver.tripRequests.length > 1)
              _buildArrowButton(
                icon: Icons.keyboard_double_arrow_left_sharp,
                onTap: _goToNextTripRequest,
              )
            else
              const SizedBox(width: 30),
          ],
        );
      }),
    );
  }

  Widget _buildMenuButton() {
    return PositionedDirectional(
      start: 16,
      top: MediaQuery.of(context).padding.top - 25,
      child: SafeArea(
        child: GestureDetector(
          onTap: () => _scaffoldKey.currentState?.openDrawer(),
          child: Container(
            width: AppSpacing.minTouchTarget,
            height: AppSpacing.minTouchTarget,
            decoration: BoxDecoration(
              color: context.palette.surface,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 10,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Icon(Icons.menu, color: context.palette.textSecondary),
          ),
        ),
      ),
    );
  }

  Widget _buildDebugTripButton() {
    return PositionedDirectional(
      top: MediaQuery.of(context).padding.top + 130,
      end: 10,
      child: Column(
        children: [
          FloatingActionButton(
            mini: true,
            backgroundColor: Colors.purple.shade700,
            onPressed: _createDebugTrip,
            child: const Icon(Icons.add_road, size: 20),
          ),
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
                    origin: driver.currentLocation.value,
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

  void _createDebugTrip() async {
    try {
      final driverId = authController.currentUser.value?.id;
      if (driverId == null) {
        UnifiedToast.error('لا يوجد user ID');
        return;
      }

      // Use the driver's live location (fallback to Basra only if unavailable) so the
      // debug trip falls inside the Smart Match radius.
      final here = driver.currentLocation.value;
      final random = math.Random();
      final lat = (here?.latitude ?? 30.5) + (random.nextDouble() - 0.5) * 0.004;
      final lng = (here?.longitude ?? 47.8) + (random.nextDouble() - 0.5) * 0.004;
      final tripId = 'debug_${DateTime.now().millisecondsSinceEpoch}';

      final tripData = {
        '_id': tripId,
        'id': tripId,
        'riderId': driverId,
        'riderName': 'راكب تجريبي',
        'riderPhone': '073724678468',
        'pickupLocation': {
          'lat': lat,
          'lng': lng,
          'address':
              'نقطة انقطة انطلاق تجريبي نطلاق تجريبية نطلا\nق تجريبية نطلاق تجريبية نطلاق تجريبية تجريبية',
        },
        'destinationLocation': {
          'lat': lat + 0.02,
          'lng': lng + 0.02,
          'address':
              'نقطة انقطة انطلاق تجريبي نطلاق تجريبية نطلا\nق تجريبية نطلاق تجريبية تجريبية نطلاق تجريبية',
        },
        'fare': 5000.0,
        'distance': 3.0,
        'status': 'pending',
        'nearbyDriverIds': [driverId],
      };

      logger.i('🔑 API Key Length: ${BackendConfig.apiSecret.length}');
      logger.i('📤 Sending debug trip: $tripId');

      UnifiedToast.info('⏳ جاري إنشاء رحلة تجريبية...');

      final response = await UnifiedApiService.to.createTrip(tripData);

      logger.i('📬 Response: $response');

      if (response['success'] == true) {
        Future.delayed(const Duration(milliseconds: 500), () {
          UnifiedToast.success('✅ تم إنشاء الرحلة!');
        });
      } else {
        final error = response['error'] ?? 'خطأ غير معروف';
        logger.e('⛔ ❌ Trip creation failed: $error');
        UnifiedToast.error('فشل: $error');
      }
    } catch (e) {
      logger.e('❌ Debug Error: $e');
      UnifiedToast.error('خطأ تقني: $e');
    }
  }

  Widget _buildEditingScreen() {
    return Container(
      color: context.palette.textSecondary,
      child: Center(
        child: Card(
          margin: const EdgeInsets.all(20),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.hourglass_empty,
                  size: 60,
                  color: Colors.orange,
                ),
                const SizedBox(height: 16),
                const Text(
                  '⏳ تعديلاتك قيد المراجعة',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                const Text(
                  'تم استلام التعديلات وهي قيد المراجعة من قبل فريقنا.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: () {
                    Get.toNamed(AppRoutes.DRIVER_PROFILE_COMPLETION);
                  },
                  icon: const Icon(Icons.person),
                  label: const Text('عرض الملف الشخصي'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPendingApprovalScreen(bool isPendingEdit) {
    final iconData =
        isPendingEdit ? Icons.hourglass_empty_rounded : Icons.error_outline;
    final mainColor = isPendingEdit ? Colors.orange : Colors.red;
    final title =
        isPendingEdit ? '⏳ تعديلاتك قيد المراجعة' : '❌ تم رفض التعديلات';
    final subtitle = isPendingEdit
        ? 'شكراً لإرسال التعديلات!'
        : 'نأسف، لم يتم قبول التعديلات';
    final message = isPendingEdit
        ? 'تم استلام التعديلات وهي الآن قيد المراجعة من قبل فريقنا. سنقوم بالتحقق من جميع المستندات والبيانات المحدثة.'
        : 'للأسف، التعديلات التي قدمتها لم تستوفِ المتطلبات. يرجى التحقق من البيانات والمستندات وإعادة رفعها بشكل صحيح.';

    return Scaffold(
      backgroundColor: context.palette.background,
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const SizedBox(height: 40),
                TweenAnimationBuilder(
                  tween: Tween<double>(begin: 0.8, end: 1.1),
                  duration: const Duration(milliseconds: 800),
                  curve: Curves.easeInOut,
                  builder: (context, double scale, child) {
                    return Transform.scale(
                      scale: scale,
                      child: Container(
                        padding: const EdgeInsets.all(32),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [mainColor.shade300, mainColor.shade600],
                            begin: AlignmentDirectional.topEnd,
                            end: AlignmentDirectional.bottomStart,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: mainColor.withValues(alpha: 0.3),
                              blurRadius: 20,
                              spreadRadius: 5,
                            ),
                          ],
                        ),
                        child: Icon(iconData, size: 80, color: Colors.white),
                      ),
                    );
                  },
                  onEnd: () {
                    if (mounted) setState(() {});
                  },
                ),
                const SizedBox(height: 40),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: context.palette.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: context.tintOf(mainColor),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: context.edgeOf(mainColor), width: 2),
                  ),
                  child: Column(
                    children: [
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: context.isDarkTheme
                              ? mainColor.shade200
                              : mainColor.shade900,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        message,
                        style: TextStyle(
                          fontSize: 16,
                          color: context.palette.textSecondary,
                          height: 1.6,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                _buildDriverIdCard(),
                const SizedBox(height: 12),
                if (isPendingEdit) ...[
                  _buildInfoItem(
                    Icons.access_time,
                    'مدة المراجعة',
                    '24-48 ساعة',
                    Colors.blue,
                  ),
                  const SizedBox(height: 12),
                  _buildInfoItem(
                    Icons.notifications_active,
                    'ستصلك إشعار',
                    'فور الموافقة على التعديلات',
                    Colors.green,
                  ),
                  const SizedBox(height: 12),
                  _buildInfoItem(
                    Icons.block,
                    'لا يمكنك حالياً',
                    'استقبال رحلات حتى تتم الموافقة',
                    Colors.orange,
                  ),
                ] else ...[
                  _buildInfoItem(
                    Icons.info_outline,
                    'ما العمل؟',
                    'راجع البيانات وارفع المستندات الصحيحة',
                    Colors.blue,
                  ),
                  const SizedBox(height: 12),
                  _buildInfoItem(
                    Icons.upload_file,
                    'أعد الرفع',
                    'تأكد من وضوح الصور واكتمال البيانات',
                    Colors.orange,
                  ),
                  const SizedBox(height: 12),
                  _buildInfoItem(
                    Icons.block,
                    'غير مفعّل',
                    'لا يمكنك استقبال رحلات حتى القبول',
                    Colors.red,
                  ),
                ],
                const SizedBox(height: 30),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Get.toNamed(AppRoutes.DRIVER_PROFILE_COMPLETION);
                    },
                    icon: const Icon(Icons.person, size: 24),
                    label: Text(
                      isPendingEdit ? 'عرض الملف الشخصي' : 'تعديل البيانات',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryDark,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 4,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      final whatsappUrl = Uri.parse(
                        "https://wa.me/9647712998898",
                      );
                      if (await canLaunchUrl(whatsappUrl)) {
                        await launchUrl(
                          whatsappUrl,
                          mode: LaunchMode.externalApplication,
                        );
                      } else {
                        showError("لا يمكن فتح WhatsApp");
                      }
                    },
                    icon: const Icon(Icons.support_agent, size: 24),
                    label: const Text(
                      'تواصل مع الدعم',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.successDark,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 4,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      authController.signOut();
                    },
                    icon: const Icon(Icons.logout, size: 24),
                    label: const Text(
                      "تسجيل الخروج",
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.neutral700,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 4,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  isPendingEdit
                      ? 'نحن نعمل على مراجعة تعديلاتك بأسرع وقت ممكن'
                      : 'تواصل معنا إذا كنت بحاجة للمساعدة',
                  style: TextStyle(
                      fontSize: 14, color: context.palette.textSecondary),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Shown only after "Save" (pending / review screen), never during the first-time registration step.
  Widget _buildDriverIdCard() {
    final id = authController.currentUser.value?.id;
    if (id == null || id.isEmpty) return const SizedBox.shrink();
    final accent = context.accentOf(Colors.blue);
    return Container(
      padding: const EdgeInsetsDirectional.only(start: 16, top: 12, bottom: 12, end: 4),
      decoration: BoxDecoration(
        color: context.tintOf(Colors.blue),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.edgeOf(Colors.blue)),
      ),
      child: Row(
        children: [
          Icon(Icons.badge, color: accent, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'معرّف السائق',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: accent),
                ),
                const SizedBox(height: 4),
                SelectableText(
                  id,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Colors.blue,
                    fontFamily: 'Courier',
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'نسخ المعرّف',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            icon: Icon(Icons.copy, color: accent),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: id));
              UnifiedToast.success('تم نسخ معرّف السائق');
            },
          ),
        ],
      ),
    );
  }

  Widget _buildInfoItem(
    IconData icon,
    String title,
    String subtitle,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: context.palette.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                      fontSize: 13, color: context.palette.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  void showEditingDialog() {}

  @override
  void showPendingApprovalDialog() {}

  @override
  void showDebtLimitDialog() {}
}

mixin _DriverStatusHandler {
  void showEditingDialog();
  void showPendingApprovalDialog();
  void showDebtLimitDialog();
}



























































































































































































































































































































































































































































































































































































































































































































































































































































































































































































































































































































































































































































































































