import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/widgets/state_views.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:basra_taksi/services/socket_location_service.dart';
import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:basra_taksi/services/unified_location_tracker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'dart:async';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:basra_taksi/services/data_service.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/services/map_services/map_singleton_service.dart';
import 'package:basra_taksi/views/driver/widgets/destination_change_alert.dart';
import 'package:basra_taksi/views/driver/widgets/hold_to_start_button.dart';
import 'package:basra_taksi/views/rider/rider_widgets/go_to_my_current_location.dart';
import 'package:basra_taksi/views/shared/trip_tracking_shared_widgets.dart';
import 'package:basra_taksi/services/map_services/map_marker_service.dart';
import 'package:basra_taksi/services/map_services/trip_markers_manager.dart';
import 'package:basra_taksi/utils/ui/pin_colors.dart';
import 'dart:math' as math;
import 'package:basra_taksi/utils/safe_log.dart';

class DriverTripTrackingView extends StatefulWidget {
  const DriverTripTrackingView({super.key});

  @override
  State<DriverTripTrackingView> createState() => _DriverTripTrackingViewState();
}

class _DriverTripTrackingViewState extends State<DriverTripTrackingView>
    with TickerProviderStateMixin {
  DriverController driverController = Get.find();
  MyMapController get mapController => Get.find<MyMapController>();

  final _db = DataService();
  final ValueNotifier<bool> _isExpanded = ValueNotifier<bool>(false);
  LatLng? _lastDriverLocation;
  LatLng _initialMapCenter = const LatLng(30.5090422, 47.7875914);

  final bool _followDriver = true;

  bool _mapInitialized = false;
  bool _disposed = false;

  LatLng? _lastFitLocation;

  static const _fitThresholdMeters = 50.0;

  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _initializeAnimations();
    _setupSocketListeners();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _initializeMapAndMarkers();
      }
    });
  }

  void _setupSocketListeners() {
    SocketLocationService.to.socket?.on('trip_cancelled', (data) {
      logger.w('❌ [Driver Socket] الرحلة ألغيت');

      if (driverController.isSelfCancelling) return;
      if (mounted) {
        driverController.currentTrip.value = null;
        driverController.isOnTrip.value = false;
        _navigateToDriverHome();
      }
    });

    
    SocketLocationService.to.socket?.on('trip_destination_changed', (data) {
      if (!mounted || data == null) return;
      logger.i('🔔 [Driver Socket] trip_destination_changed: $data');
      if (_approvalDialogShown) return;
      
      _approvalDialogShown = true;
      final tripId = driverController.currentTrip.value?.id;
      if (tripId != null) {
        _forceRefreshAndShowDialog(tripId);
      } else {
        _approvalDialogShown = false;
      }
    });
  }

  Future<void> _forceRefreshAndShowDialog(String tripId) async {
    try {
      final api = UnifiedApiService.to;
      final tripData = await api.getTrip(tripId);
      if (tripData == null || tripData['trip'] == null || !mounted) {
        _approvalDialogShown = false; 
        return;
      }
      final updatedTrip = TripModel.fromMap(tripData['trip']);
      if (updatedTrip.destinationChanged == true && updatedTrip.driverApproved == null) {
        if (mounted) _showDestinationChangeApprovalDialog(updatedTrip);
      } else {
        _approvalDialogShown = false; 
      }
    } catch (e) {
      _approvalDialogShown = false;
      logger.e('❌ [Driver] forceRefresh error: $e');
    }
  }

  Widget _buildArrivedButton() {
    return Material(
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _markAsArrived,
        child: Ink(
          decoration: const BoxDecoration(
            borderRadius: BorderRadius.all(Radius.circular(12)),
            gradient: LinearGradient(
              colors: [Colors.orange, Colors.redAccent],
              begin: AlignmentDirectional.centerEnd,
              end: AlignmentDirectional.centerStart,
            ),
          ),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.touch_app, color: Colors.white),
                SizedBox(width: 8),
                Text(
                  'وصلت إلى الراكب',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStartTripButton() {
    return HoldToStartButton(
      onCompleted: _startTrip,
      idleText: 'ركب الزبون/بدء الرحلة',
      holdingText: 'استمر بالضغط',
    );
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
                    origin: driverController.currentLocation.value,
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

  Widget _buildActionButtons(TripModel trip) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15.0),
      child: Obx(() {
        final currentTrip = driverController.currentTrip.value;
        if (currentTrip == null) return const SizedBox.shrink();

        switch (currentTrip.status) {
          case TripStatus.accepted:
            return _buildArrivedButton();
          case TripStatus.driverArrived:
            return _buildStartTripButton();
          case TripStatus.inProgress:
            return _buildEndTripButton();
          default:
            return const SizedBox.shrink();
        }
      }),
    );
  }

  void _initializeAnimations() {
    _pulseController = AnimationController(
      duration: const Duration(seconds: 1),
      vsync: this,
    )..repeat(reverse: true);
  }

  void _stopAllListenersAndTimers() {
    logger.i('🛑 [Driver] Stopping all background listeners and timers...');
    _driverLocationSubscription?.cancel();
    _driverLocationSubscription = null;
    _tripPollingTimer?.cancel();
    _tripPollingTimer = null;

    SocketLocationService.to.socket?.off('trip_cancelled');
    SocketLocationService.to.socket?.off('trip_destination_changed');
  }

  Timer? _tripPollingTimer;
  bool _approvalDialogShown = false;

  void _listenToTripFullUpdates(String tripId) {
    _tripPollingTimer?.cancel();
    logger.d('🎧 [Driver] بدء polling لتحديثات الرحلة من VPS: $tripId');

    _tripPollingTimer =
        Timer.periodic(const Duration(seconds: 3), (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }

      try {
        final api = UnifiedApiService.to;
        final tripData = await api.getTrip(tripId);

        if (tripData == null || tripData['trip'] == null) {
          logger.w('⚠️ [Driver] الرحلة لم تعد موجودة - الخروج');
          timer.cancel();
          if (mounted) {
            driverController.currentTrip.value = null;
            driverController.isOnTrip.value = false;
            Future.microtask(() => _navigateToDriverHome());
          }
          return;
        }

        TripModel updatedTrip = TripModel.fromMap(tripData['trip']);

        if (updatedTrip.riderId != null && updatedTrip.riderId!.isNotEmpty) {
          if (updatedTrip.rider == null || updatedTrip.rider!.name.isEmpty) {
            try {
              final riderData = await api.getUser(updatedTrip.riderId!);
              if (riderData != null) {
                updatedTrip = updatedTrip.copyWith(
                  rider: UserModel.fromMap(riderData),
                );
                logger.i('✅ [Driver] جلب راكب: ${updatedTrip.rider!.name}');
              }
            } catch (e) {
              logger.e('❌ فشل جلب راكب: $e');
            }
          }
        }

        if (updatedTrip.status == TripStatus.cancelled ||
            updatedTrip.status == TripStatus.completed) {
          logger.i('🏁 [Driver] الرحلة ${updatedTrip.status.name}');

          if (driverController.isSelfCancelling) {
            logger.i(
                '⏸️ [Driver] إلغاء ذاتي - polling بيوقف، navigation للـ service');
            timer.cancel();
            return;
          }
          timer.cancel();
          if (mounted) {
            driverController.currentTrip.value = null;
            driverController.isOnTrip.value = false;
            Future.microtask(() => _navigateToDriverHome());
          }
          return;
        }

        if (updatedTrip.destinationChanged == true &&
            updatedTrip.driverApproved == null &&
            !_approvalDialogShown) {
          _approvalDialogShown = true;
          _showDestinationChangeApprovalDialog(updatedTrip);
        } else if (updatedTrip.driverApproved != null) {
          _approvalDialogShown = false;
        }

        final currentTrip = driverController.currentTrip.value;

        final statusOrder = {
          TripStatus.pending: 0,
          TripStatus.accepted: 1,
          TripStatus.driverArrived: 2,
          TripStatus.inProgress: 3,
          TripStatus.completed: 4,
          TripStatus.cancelled: 5,
        };

        final currentOrder = statusOrder[currentTrip?.status] ?? -1;
        final newOrder = statusOrder[updatedTrip.status] ?? -1;

        if (newOrder > currentOrder ||
            (newOrder == currentOrder &&
                currentTrip?.rider?.name != updatedTrip.rider?.name)) {
          if (mounted) {
            driverController.currentTrip.value = updatedTrip;

            _updateStaticTripMarkers(updatedTrip);
            setState(() {});
            logger.d('📡 [Driver] تحديث: ${updatedTrip.status.name}');
          }
        } else if (newOrder < currentOrder) {
          logger.w(
              '⚠️ [Driver] تجاهل status رجع للخلف: ${updatedTrip.status.name}');
        }
      } catch (e) {
        logger.e('❌ [Driver] خطأ polling: $e');
      }
    });
  }

  Future<void> _initializeMapAndMarkers() async {
    if (!mounted) return;
    try {
      final args = Get.arguments as Map<String, dynamic>?;
      TripModel? trip = args?['trip'] as TripModel?;

      trip ??= driverController.currentTrip.value;

      if (trip == null) {
        logger.e('❌ لا توجد رحلة - العودة للهوم');
        _navigateToDriverHome();
        return;
      }

      driverController.currentTrip.value ??= trip;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _updateTripMarkers(trip!, fitBounds: !_mapInitialized);
          _mapInitialized = true;
        }
      });

      _listenToTripFullUpdates(trip.id);
      _listenToDriverLocation(trip.id);

      await Future.delayed(const Duration(milliseconds: 800));

      await Future.doWhile(() async {
        await Future.delayed(const Duration(milliseconds: 200));
        return mounted && mapController.isMapReady.value == false;
      });

      if (mounted) {
        _updateStaticTripMarkers(trip);
        _updateTripMarkers(trip, fitBounds: true);
      }

      logger.i('✅ تم إعداد ماركرز الرحلة للسائق');
    } catch (e) {
      logger.e('❌ خطأ في تهيئة الخريطة: $e');
      _navigateToDriverHome();
    }
  }

  void _updateTripMarkers(TripModel trip, {bool fitBounds = true}) {
    if (!mounted) return;
    try {
      final liveLoc = UnifiedLocationTracker.to.currentLocation.value;
      mapController.setupDriverTripView(
        trip,
        liveLoc,
        bearing: 0.0,
        fitBounds: fitBounds,
      );
    } catch (e) {
      logger.e('❌ خطأ في تحديث الماركرز: $e');
    }
  }

  void _updateStaticTripMarkers(TripModel trip) {
    if (!mounted) return;
    try {
      final mc = mapController;

      mc.markers.removeWhere((m) {
        if (m.key is! ValueKey) return false;
        final k = (m.key as ValueKey).value.toString();
        return k.startsWith('pickup_trip_') ||
            k.startsWith('destination_trip_') ||
            k.startsWith('additionalStop_trip_');
      });

      mc.markers.add(MapMarkerService.createMarker(
        type: MarkerType.pickup,
        location: trip.pickupLocation.latLng,
        id: TripMarkersManager.getPickupMarkerId(trip.id),
        label: 'انطلاق',
        number: '',
        color: PinColors.getColorForStep('pickup'),
      ));
      mc.markers.add(MapMarkerService.createMarker(
        type: MarkerType.destination,
        location: trip.destinationLocation.latLng,
        id: TripMarkersManager.getDestinationMarkerId(trip.id),
        label: 'وصول',
        number: '1',
        color: PinColors.getColorForStep('destination'),
      ));
      for (int i = 0; i < trip.additionalStops.length; i++) {
        mc.markers.add(MapMarkerService.createMarker(
          type: MarkerType.additionalStop,
          location: trip.additionalStops[i].location,
          id: TripMarkersManager.getAdditionalStopMarkerId(trip.id, i),
          label: 'وصول ${i + 1}',
          number: '${i + 1}',
          color: PinColors.getColorForStep('additional_stop'),
        ));
      }
      mc.markers.refresh();
    } catch (e) {
      logger.e('❌ خطأ في _updateStaticTripMarkers: $e');
    }
  }

  void _listenToDriverLocation(String tripId) {
    _driverLocationSubscription?.cancel();

    _driverLocationSubscription =
        UnifiedLocationTracker.to.currentLocation.listen((LatLng? loc) {
      if (loc == null || !mounted || _disposed) return;

      if (_initialMapCenter.latitude == 30.5090422) {
        setState(() => _initialMapCenter = loc);
      }

      double bearing = 0.0;
      if (_lastDriverLocation != null) {
        bearing = _calculateBearing(_lastDriverLocation!, loc);
      }
      _lastDriverLocation = loc;

      mapController.updateDriverMarker(
        location: loc,
        tripId: tripId,
        bearing: bearing,
      );

      final trip = driverController.currentTrip.value;
      if (trip != null &&
          !TripMarkersManager.hasMarker(mapController.markers,
              TripMarkersManager.getPickupMarkerId(trip.id))) {
        _updateStaticTripMarkers(trip);
      }
      if (trip != null) {
        final moved = _lastFitLocation == null
            ? double.infinity
            : const Distance().as(LengthUnit.Meter, _lastFitLocation!, loc);

        if (moved >= _fitThresholdMeters) {
          _lastFitLocation = loc;
          
          mapController.animatedMapMove(loc, 16.0, this);
        }
      }
    });
  }

  StreamSubscription? _driverLocationSubscription;

void _showDestinationChangeApprovalDialog(TripModel trip) {
  if (!mounted) return;

  final pendingChanges = trip.pendingChanges ?? {};
  final newDestination = pendingChanges['newDestination'];

  final int cleanNewFare = double.tryParse(pendingChanges['newFare'].toString())?.toInt() ?? 0;
  final int cleanOldFare = double.tryParse(pendingChanges['oldData']['fare'].toString())?.toInt() ?? 0;
  final int newWaitingTime = int.tryParse(pendingChanges['newWaitingTime'].toString()) ?? 0;
  final int oldWaitingTime = int.tryParse(pendingChanges['oldData']?['waitingTime']?.toString() ?? '0') ?? 0;
  final int additionalStopsCount = (pendingChanges['newDestination'] != null)
      ? (trip.additionalStops.length)
      : 0;

  final bool fareIncreased = cleanNewFare > cleanOldFare;
  final fareColor = context.accentOf(fareIncreased ? Colors.red : Colors.green);

  Get.dialog(
    PopScope(
      canPop: false,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        elevation: 0,
        backgroundColor: Colors.transparent,
        child: Container(
          decoration: BoxDecoration(
            color: context.palette.surface,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 30,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              
              Container(
                padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Colors.orange.shade600, Colors.deepOrange.shade500],
                    begin: AlignmentDirectional.topEnd,
                    end: AlignmentDirectional.bottomStart,
                  ),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(24),
                    topRight: Radius.circular(24),
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.25),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.edit_location_alt, color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'طلب تعديل مسار',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.white),
                          ),
                          Text(
                            'الراكب يطلب تغيير الوجهة',
                            style: TextStyle(fontSize: 12, color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: context.tintOf(Colors.blue),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: context.edgeOf(Colors.blue)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.location_on, size: 20, color: context.accentOf(Colors.blue)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'الوجهة الجديدة',
                                  style: TextStyle(fontSize: 11, color: context.accentOf(Colors.blue), fontWeight: FontWeight.w600),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  newDestination?['address'] ?? 'وجهة جديدة',
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: context.palette.textPrimary),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    
                    Row(
                      children: [
                        Expanded(
                          child: _buildInfoChip(
                            label: 'السعر القديم',
                            value: '$cleanOldFare د.ع',
                            icon: Icons.payments_outlined,
                            color: context.palette.textSecondary,
                            strikethrough: true,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Icon(Icons.arrow_forward, size: 18, color: context.palette.textSecondary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildInfoChip(
                            label: 'السعر الجديد',
                            value: '$cleanNewFare د.ع',
                            icon: Icons.payments,
                            color: fareColor,
                          ),
                        ),
                      ],
                    ),

                    
                    if (newWaitingTime != oldWaitingTime) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: context.tintOf(Colors.amber),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: context.edgeOf(Colors.amber, light: 300)),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.timer, size: 18, color: context.accentOf(Colors.amber)),
                            const SizedBox(width: 8),
                            Text(
                              'وقت الانتظار: ',
                              style: TextStyle(fontSize: 13, color: context.accentOf(Colors.amber)),
                            ),
                            if (oldWaitingTime > 0)
                              Text(
                                '$oldWaitingTimeد ',
                                style: TextStyle(
                                  fontSize: 13,
                                  decoration: TextDecoration.lineThrough,
                                  color: context.palette.textSecondary,
                                ),
                              ),
                            Text(
                              '← $newWaitingTimeد',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: context.accentOf(Colors.amber),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    
                    if (additionalStopsCount > 0) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: context.tintOf(Colors.purple),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: context.edgeOf(Colors.purple)),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.place, size: 18, color: context.accentOf(Colors.purple)),
                            const SizedBox(width: 8),
                            Text(
                              'نقاط توقف إضافية: $additionalStopsCount',
                              style: TextStyle(fontSize: 13, color: context.accentOf(Colors.purple), fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _handleApproval(trip.id, false),
                        icon: const Icon(Icons.close, size: 18),
                        label: const Text('رفض', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.red.shade700,
                          side: BorderSide(color: Colors.red.shade300, width: 1.5),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        onPressed: () => _handleApproval(trip.id, true),
                        icon: const Icon(Icons.check, size: 18),
                        label: const Text('موافق على التعديل', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green.shade600,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    barrierDismissible: false,
  );
}

Widget _buildInfoChip({
  required String label,
  required String value,
  required IconData icon,
  required Color color,
  bool strikethrough = false,
}) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: 0.3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Row(
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: strikethrough ? context.palette.textSecondary : color,
                  decoration: strikethrough ? TextDecoration.lineThrough : null,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
  Future<void> _handleApproval(String tripId, bool approved) async {
    
    Get.back();
    

    try {
      final backend = BackendService();
      final result = await backend.approveDriverChanges(
        tripId: tripId,
        approved: approved,
      );

      if (result != null && result['success'] == true) {
        await Future.delayed(const Duration(milliseconds: 500));
        final api = UnifiedApiService.to;
        final tripData = await api.getTrip(tripId);
        if (tripData != null && tripData['trip'] != null) {
          final updatedTrip = TripModel.fromMap(tripData['trip']);
          if (mounted) {
            driverController.currentTrip.value = updatedTrip;
            _updateStaticTripMarkers(updatedTrip);
            _approvalDialogShown = false; 
            setState(() {});
          }
        }

        Get.snackbar(
          approved ? '✅ تمت الموافقة' : '❌ تم الرفض',
          approved ? 'تم تحديث بيانات الرحلة بنجاح' : 'تم الرجوع للوجهة الأصلية',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: approved ? Colors.green : Colors.orange,
          colorText: Colors.white,
        );
      } else {
        
        Get.snackbar(
          'خطأ في المعالجة',
          'يرجى المحاولة مرة أخرى',
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      }
    } catch (e) {
      logger.e('Error handling approval: $e');
      
      Get.snackbar(
        'خطأ',
        'حدث خطأ في معالجة الطلب',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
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

  void _navigateToDriverHome() {
    if (Get.currentRoute != AppRoutes.DRIVER_HOME) {
      logger.i('➡️ التنقل إلى صفحة السائق الرئيسية: ${AppRoutes.DRIVER_HOME}');
      Get.offAllNamed(AppRoutes.DRIVER_HOME);
    } else {
      logger.i('ℹ️ نحن بالفعل في صفحة السائق الرئيسية.');
    }
  }

  @override
  void dispose() {
    logger.i('🧹 [Driver] بدء dispose لـ DriverTripTrackingView');
    _disposed = true;
    _stopAllListenersAndTimers();
    if (Get.isRegistered<MyMapController>()) {
      Get.find<MyMapController>().stopMapAnimation();
    }

    if (_pulseController.isAnimating) {
      _pulseController.stop();
    }
    _pulseController.dispose();
    _isExpanded.dispose();

    final tripId = driverController.currentTrip.value?.id;
    Future.microtask(() {
      try {
        if (Get.isRegistered<MyMapController>()) {
          Get.find<MyMapController>().clearTripMarkers(tripId: tripId);
        }
      } catch (err) { logSwallowed('driver_trip_tracking_view.dispose', err); }
    });

    super.dispose();
    logger.i('✅ [Driver] تم dispose بنجاح');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Obx(() => QuickMap.forTracking(
                  mapController.mapController,
                  _initialMapCenter,
                  mapController.markers.toList(),
                )),
            const GoToMyLocationButton(),
            if (kDebugMode) _buildDebugTripButton(),
            Obx(() {
              final trip = driverController.currentTrip.value;
              if (trip == null) {
                logger.w('⚠️ [Tracking UI] currentTrip is NULL!');
                return const SkeletonList(itemCount: 3);
              }
              logger.i(
                  '✅ [Tracking UI] Trip loaded: ${trip.id}, Status: ${trip.status.name}');
              return Stack(
                children: [
                  PositionedDirectional(
                      bottom: 70 + MediaQuery.of(context).size.height / 3,
                      end: 0,
                      start: 13,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TripTrackingSharedWidgets.buildSmallActionButton(
                            icon: Icons.navigation,
                            label: 'تحديد المسار',
                            color: Colors.orange.shade700,
                            onPressed: () =>
                                TripTrackingSharedWidgets.showNavigationOptions(
                                    trip),
                          ),
                        ],
                      )),
                  if (trip.status == TripStatus.accepted ||
                      trip.status == TripStatus.driverArrived)
                    PositionedDirectional(
                      bottom: MediaQuery.of(context).size.height / 3,
                      end: 0,
                      start: 15,
                      child:
                          TripTrackingSharedWidgets().buildCancellationButton(
                        trip,
                        isDriver: true,
                      ),
                    ),
                  PositionedDirectional(
                    bottom: 16,
                    start: 16,
                    end: 16,
                    child: _buildBottomActionPanel(trip),
                  ),
                ],
              );
            }),
            const DestinationChangeAlert(),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomActionPanel(TripModel trip) {
    return Container(
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 20,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 50,
            height: 5,
            margin: const EdgeInsets.only(bottom: 3, top: 6),
            decoration: BoxDecoration(
              color: context.palette.border,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                trip.rider != null && trip.rider!.name.isNotEmpty
                    ? TripTrackingSharedWidgets.buildUserInfoSectionExpanded(
                        user: trip.rider!,
                        userType: 'rider',
                        trip: trip,
                        onChatPressed: () => TripTrackingSharedWidgets.openChat(
                          trip: trip,
                          otherUserId: trip.riderId ?? '',
                          otherUserName: trip.rider?.name ?? 'راكب',
                          currentUserType: 'driver',
                        ),
                        onCallPressed: () =>
                            TripTrackingSharedWidgets.showCallOptions(
                          trip.rider?.phone,
                        ),
                      )
                    : const SkeletonCard(padding: EdgeInsets.all(16)),
                const SizedBox(height: 1),
                TripTrackingSharedWidgets().buildExpandableDetails(context: context, trip: trip,
                  isExpandedNotifier: _isExpanded,
                  isDriver: true,
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
          _buildActionButtons(trip),
          SizedBox(height: 16 + MediaQuery.of(context).padding.bottom / 2),
        ],
      ),
    );
  }

  Future<bool?> _showConfirmEndDialog() {
    return showGeneralDialog<bool>(
      context: Get.context!,
      barrierDismissible: false,
      barrierColor: context.palette.textSecondary,
      transitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Material(
              color: context.palette.surface,
              borderRadius: BorderRadius.circular(20),
              elevation: 10,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                      ),
                      padding: const EdgeInsets.all(12),
                      child: const Icon(
                        Icons.warning_amber_rounded,
                        color: Colors.red,
                        size: 48,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'تأكيد إنهاء الرحلة',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'هل أنت متأكد أنك تريد إنهاء الرحلة؟',
                      style: TextStyle(
                        fontSize: 15,
                        color: context.palette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 28),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(context).pop(false),
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: context.palette.textDisabled),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            child: const Text(
                              'إلغاء',
                              style: TextStyle(
                                fontSize: 16,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () => Navigator.of(context).pop(true),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.red.shade600,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              elevation: 3,
                            ),
                            child: const Text(
                              'نعم، إنهِ الرحلة',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: Curves.easeOut,
          ),
          child: ScaleTransition(
            scale: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutBack,
            ),
            child: child,
          ),
        );
      },
    );
  }

  Widget _buildEndTripButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: () async {
          final trip = driverController.currentTrip.value;
          if (trip == null) return;

          final confirm = await _showConfirmEndDialog();

          if (confirm == true) {
            try {
              await driverController.endTrip(trip.id);

              _stopAllListenersAndTimers();

              Get.offAllNamed(AppRoutes.DRIVER_PAYMENT_CONFIRMATION,
                  arguments: {'trip': trip});
            } catch (e) {
              logger.e('Error ending trip: $e');
            }
          }
        },
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.red.shade600,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 2,
        ),
        child: const Text(
          'إنهاء الرحلة',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  void _markAsArrived() async {
    try {
      final trip = driverController.currentTrip.value;
      if (trip == null) return;

      await driverController.markAsArrived();
      

      Get.snackbar(
        'تم التحديث',
        'تم إعلام الراكب بأنك وصلت',
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.green,
        colorText: Colors.white,
      );
    } catch (e) {
      Get.snackbar(
        'خطأ',
        'تعذر تحديث الحالة',
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  void _startTrip() async {
    try {
      final trip = driverController.currentTrip.value;
      if (trip == null) return;

      await driverController.startTrip();
      

      Get.snackbar(
        'تم بدء الرحلة',
        'جاري التوجه إلى الوجهة',
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.green,
        colorText: Colors.white,
      );
    } catch (e) {
      Get.snackbar(
        'خطأ',
        'تعذر بدء الرحلة',
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }
}
