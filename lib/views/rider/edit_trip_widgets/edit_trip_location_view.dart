import 'dart:async';
import 'package:flutter/foundation.dart' show kDebugMode, debugPrint;
import 'package:basra_taksi/services/app_settings_service.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/views/rider/edit_trip_widgets/bottom_edit_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/main.dart';

import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/services/location_service.dart';
import 'package:basra_taksi/services/map_services/map_singleton_service.dart';
import 'package:basra_taksi/views/rider/edit_trip_widgets/map_center_pin.dart';
import 'package:basra_taksi/views/rider/rider_widgets/go_to_my_current_location.dart';
import 'package:basra_taksi/views/rider/rider_widgets/pin_color.dart';
import 'package:basra_taksi/views/rider/rider_widgets/pin_painter.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class EditTripLocationView extends StatefulWidget {
  const EditTripLocationView({super.key});

  @override
  State<EditTripLocationView> createState() => _EditTripLocationViewState();
}

class _EditTripLocationViewState extends State<EditTripLocationView> {
  final TripController tripController = Get.find();
  final MyMapController mapController = Get.find<MyMapController>();
  final LocationService locationService = LocationService.to;

  late TripModel originalTrip;
  final RxList<AdditionalStop> _additionalStops = <AdditionalStop>[].obs;
  final Rx<LocationPoint?> _destination = Rx<LocationPoint?>(null);
  final RxString currentStep = 'none'.obs;
  final RxBool isSubmitting = false.obs;
  final RxString centerAddress = '...'.obs;
  final RxBool isFetchingAddress = false.obs;
  final RxBool isMapMoving = false.obs;
  final RxBool isLoading = false.obs;
  final RxMap<int, int> stopWaitingTimes = <int, int>{}.obs;

  final RxInt tripWaitingTime = 0.obs;
  Timer? _debounce;

  final Rx<LatLng?> _lastStableCenter = Rx<LatLng?>(null);
  final RxBool _isCardExpanded = false.obs;

  
  List<Marker> _savedMarkers = [];
  bool _changesSentSuccessfully = false;

  @override
  void initState() {
    super.initState();
    
    _savedMarkers = List.from(mapController.markers);
    originalTrip = Get.arguments['trip'] as TripModel;
    _destination.value = originalTrip.destinationLocation;
    _additionalStops.assignAll(originalTrip.additionalStops.take(2).toList());
    tripWaitingTime.value = originalTrip.waitingTime;

    currentStep.listen((step) {
      if (step != 'none') {
        _isCardExpanded.value = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _initializeMapForStep(step);
        });
      } else {
        _isCardExpanded.value = false;
        _rebuildMarkers();
      }
    });

    mapController.mapController.mapEventStream.listen((event) {
      if (event is MapEventMoveEnd && mounted && currentStep.value != 'none') {
        final center = mapController.mapController.camera.center;
        mapController.mapCenter.value = center;
        _lastStableCenter.value = center;
        _onMapMove(center);
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_destination.value != null) {
        final destLatLng = _destination.value!.latLng;
        mapController.mapController.move(destLatLng, 15);
        mapController.mapCenter.value = destLatLng;
        _lastStableCenter.value = destLatLng;
        _rebuildMarkers();
      } else {
        _initializeMapToCurrentUserLocation();
      }
    });
  }

  void _initializeMapForStep(String step) {
    LatLng? targetLocation;

    if (step == 'destination' && _destination.value != null) {
      targetLocation = _destination.value!.latLng;
    } else if (step.startsWith('edit_stop_')) {
      int idx = int.parse(step.split('_').last);
      if (idx < _additionalStops.length) {
        targetLocation = _additionalStops[idx].location;
      }
    }

    if (targetLocation != null) {
      mapController.mapController.move(targetLocation, 15);

      mapController.mapCenter.value = targetLocation;
      _lastStableCenter.value = targetLocation;

      Future.delayed(const Duration(milliseconds: 300), () {
        _onMapMove(targetLocation!);
      });
    }
  }

  Future<void> _initializeMapToCurrentUserLocation() async {
    try {
      final userLocation = await locationService.getCurrentLocation();
      if (userLocation != null && mounted) {
        mapController.mapController.move(userLocation, 15);
        mapController.mapCenter.value = userLocation;
        _lastStableCenter.value = userLocation;

        Future.delayed(const Duration(milliseconds: 300), () {
          _onMapMove(userLocation);
        });
      }
    } catch (e) {
      logger.e('Failed to get initial user location: $e');
    }
  }

  void _onMapMove(LatLng center) {
    if (currentStep.value == 'none') return;

    centerAddress.value =
        '${center.latitude.toStringAsFixed(4)}, ${center.longitude.toStringAsFixed(4)}';
    isMapMoving.value = true;

    _debounce?.cancel();

    _debounce = Timer(const Duration(milliseconds: 150), () async {
      if (!mounted || currentStep.value == 'none') return;

      isFetchingAddress.value = true;
      try {
        final address =
            await locationService.getAddressFromLocation(center).timeout(
                  const Duration(seconds: 2),
                  onTimeout: () => 'موقع على الخريطة',
                );

        if (mounted && currentStep.value != 'none') {
          centerAddress.value = address.isNotEmpty ? address : 'موقع محدد';
        }
      } catch (e) {
        if (mounted && currentStep.value != 'none') {
          centerAddress.value = 'موقع محدد على الخريطة';
        }
      } finally {
        if (mounted) {
          isFetchingAddress.value = false;
          isMapMoving.value = false;
        }
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    
    
    mapController.markers.assignAll(_savedMarkers);
    mapController.markers.refresh();
    super.dispose();
  }

  void _rebuildMarkers() {
    mapController.markers.removeWhere((m) {
      if (m.key is ValueKey) {
        final key = (m.key as ValueKey).value.toString();
        return key == 'destination' ||
            key == 'pickup_point' ||
            key.startsWith('stop') ||
            key.startsWith('additional_stop_') ||
            key.contains('pickup') ||
            key.contains('destination') ||
            key.contains('stop');
      }
      return false;
    });

    final pickupMarker = Marker(
      key: const ValueKey('pickup_point'),
      point: originalTrip.pickupLocation.latLng,
      width: 80,
      height: 80,
      child: EnhancedPinWidget(
        color: PinColors.getColorForStep('pickup'),
        label: 'انطلاق',
        number: '1',
        showLabel: true,
        size: 30,
      ),
    );
    mapController.markers.add(pickupMarker);

    if (_destination.value != null) {
      final destMarker = Marker(
        key: const ValueKey('destination'),
        point: _destination.value!.latLng,
        width: 80,
        height: 80,
        child: EnhancedPinWidget(
          color: PinColors.getColorForStep('destination'),
          label: 'وصول',
          number: '${_additionalStops.length + 2}',
          showLabel: true,
          size: 30,
        ),
      );
      mapController.markers.add(destMarker);
    }

    for (int i = 0; i < _additionalStops.length; i++) {
      final stop = _additionalStops[i];
      final stopMarker = Marker(
        key: ValueKey('stop_${stop.id}'),
        point: stop.location,
        width: 80,
        height: 80,
        child: EnhancedPinWidget(
          color: PinColors.getColorForStep('additional_stop'),
          label: 'وصول ${i + 1}',
          number: '${i + 2}',
          showLabel: true,
          size: 30,
        ),
      );
      mapController.markers.add(stopMarker);
    }

    mapController.markers.refresh();
    logger.i(
        '✅ Markers rebuilt: pickup=1, destination=${_destination.value != null}, stops=${_additionalStops.length}');
  }

  Future<void> _confirmCurrentLocation() async {
    final center = _lastStableCenter.value;

    if (center == null) {
      Get.snackbar('خطأ', 'يرجى تحريك الخريطة قليلاً',
          backgroundColor: Colors.orange, colorText: Colors.white);
      return;
    }

    String finalAddress = centerAddress.value;

    if (finalAddress == '...' ||
        finalAddress.isEmpty ||
        finalAddress.contains('جاري') ||
        finalAddress.contains(',')) {
      isLoading.value = true;
      try {
        finalAddress =
            await locationService.getAddressFromLocation(center).timeout(
                  const Duration(seconds: 2),
                  onTimeout: () => 'موقع على الخريطة',
                );
      } catch (e) {
        finalAddress = 'موقع على الخريطة';
      } finally {
        isLoading.value = false;
      }
    }

    centerAddress.value = finalAddress;

    if (centerAddress.value == 'لم يتمكن من تحديد العنوان' ||
        centerAddress.value == '...') {
      centerAddress.value = 'الموقع المحدد على الخريطة';
    }

    try {
      isLoading.value = true;
      final center = _lastStableCenter.value!;
      final address = centerAddress.value;

      logger.i(
          '✅ Confirming location: ${center.latitude}, ${center.longitude} - $address');

      if (currentStep.value == 'destination') {
        _destination.value = LocationPoint(
            lat: center.latitude, lng: center.longitude, address: address);
        _rebuildMarkers();
        Get.snackbar('تم', 'تم تحديث الوجهة مؤقتاً',
            backgroundColor: Colors.green, colorText: Colors.white);
      } else if (currentStep.value == 'additional_stop') {
        if (_additionalStops.length >= 2) {
          Get.snackbar('تنبيه', 'لا يمكن إضافة أكثر من نقطتي توقف',
              backgroundColor: Colors.orange, colorText: Colors.white);
        } else {
          final newStop = AdditionalStop(
            location: center,
            address: address,
            stopNumber: _additionalStops.length + 2,
            id: 'stop_${DateTime.now().millisecondsSinceEpoch}',
          );
          _additionalStops.add(newStop);
          logger.i('✅ Added stop: ${newStop.id} - ${newStop.address}');
          _rebuildMarkers();
          Get.snackbar('تم', 'تمت إضافة نقطة توقف',
              backgroundColor: Colors.green, colorText: Colors.white);
        }
      } else if (currentStep.value.startsWith('edit_stop_')) {
        int idx = int.parse(currentStep.value.split('_').last);
        if (idx < _additionalStops.length) {
          final oldStop = _additionalStops[idx];
          _additionalStops[idx] =
              oldStop.copyWith(location: center, address: address);
          logger.i('✅ Updated stop $idx: ${_additionalStops[idx].address}');
          _rebuildMarkers();
          Get.snackbar('تم', 'تم تحديث نقطة التوقف',
              backgroundColor: Colors.green, colorText: Colors.white);
        }
      }

      currentStep.value = 'none';
      centerAddress.value = '...';
      _lastStableCenter.value = null;
    } catch (e) {
      logger.e('Error confirming location: $e');
      Get.snackbar('خطأ', 'حدث خطأ أثناء تثبيت الموقع',
          backgroundColor: Colors.red, colorText: Colors.white);
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> _confirmChanges() async {
    if (_destination.value == null) {
      Get.snackbar('خطأ', 'يجب تحديد الوجهة الجديدة',
          backgroundColor: Colors.red, colorText: Colors.white);
      return;
    }

    if (currentStep.value != 'none') {
      Get.snackbar('تنبيه', 'يرجى إنهاء التعديل الحالي قبل الحفظ',
          backgroundColor: Colors.orange, colorText: Colors.white);
      return;
    }

    try {
      isSubmitting.value = true;

      
      final appSettings = Get.find<AppSettingsService>();
      final from     = originalTrip.pickupLocation.latLng;
      final to       = _destination.value!.latLng;

      // Same route model as the booking screen: pickup → destination is the main leg and every extra
      // stop is its own segment that starts at the previous point (destination → stop 1 → stop 2).
      final loc = LocationService.to;
      Future<double> roadKm(LatLng a, LatLng b) async {
        try {
          final km = await loc
              .calculateTotalDistanceWithStops(pickup: a, destination: b)
              .timeout(const Duration(seconds: 8));
          if (!km.isNaN && !km.isInfinite && km > 0) return km;
        } catch (err) {
          logger.w('[EDIT TRIP] road distance fallback: $err');
        }
        return loc.calculateDistance(a, b) * 1.35;
      }

      final mainDistanceKm = await roadKm(from, to);
      final segmentKms = <double>[];
      var previousPoint = to;
      for (final stop in _additionalStops) {
        segmentKms.add(await roadKm(previousPoint, stop.location));
        previousPoint = stop.location;
      }
      final totalDistanceKm = mainDistanceKm;

      
      if (appSettings.currentSettings.value == null) {
        Get.snackbar('خطأ', 'الإعدادات غير محملة، يرجى المحاولة مرة أخرى',
            backgroundColor: Colors.red, colorText: Colors.white);
        return;
      }
      final settings = appSettings.currentSettings.value!;

      // Hint only (the server re-prices and wins): current fare + (new route price - old route price).
      double gross({
        required double mainKm,
        required List<double> segKms,
        required int waiting,
      }) =>
          appSettings.calculateTotalFare(
            distanceKm: mainKm,
            isPlusTrip: originalTrip.isPlusTrip,
            isRoundTrip: originalTrip.isRoundTrip,
            waitingTimeMinutes: waiting,
            additionalStopsCount: segKms.length,
            stopDistancesKm: segKms,
          );

      var oldPoint = originalTrip.destinationLocation.latLng;
      final oldSegKms = <double>[];
      for (final s in originalTrip.additionalStops.take(1)) {
        oldSegKms.add(s.segmentDistanceKm ?? loc.calculateDistance(oldPoint, s.location) * 1.35);
        oldPoint = s.location;
      }
      final newGross = gross(mainKm: mainDistanceKm, segKms: segmentKms, waiting: tripWaitingTime.value);
      final oldGross = gross(mainKm: originalTrip.distance, segKms: oldSegKms, waiting: originalTrip.waitingTime);
      final safeFare = (originalTrip.fare + (newGross - oldGross))
          .clamp(settings.minimumFare, double.infinity)
          .toDouble();

      if (kDebugMode) {
        debugPrint('[EDIT TRIP] main=${mainDistanceKm.toStringAsFixed(2)}km stops=$segmentKms '
            'orig=${originalTrip.fare.toStringAsFixed(0)} -> hint=${safeFare.toStringAsFixed(0)} IQD');
      }

      final newAdditionalStops = <Map<String, dynamic>>[
        for (var i = 0; i < _additionalStops.length; i++)
          _additionalStops[i].copyWith(segmentDistanceKm: segmentKms[i]).toMap(),
      ];

      final success = await tripController.updateTripDestination(
        tripId:            originalTrip.id,
        newDestination:    _destination.value!,
        newAdditionalStops: newAdditionalStops,
        newWaitingTime:    tripWaitingTime.value,
        estimatedFare:     safeFare,
        estimatedDistance: totalDistanceKm,
        mainDistanceKm:    mainDistanceKm,
      );

      if (success && mounted) {
        _changesSentSuccessfully = true;
        Get.snackbar(
          '✅ تم الإرسال',
          'تم إرسال تعديلاتك للسائق — انتظر رده',
          backgroundColor: Colors.green,
          colorText: Colors.white,
          snackPosition: SnackPosition.TOP,
          duration: const Duration(seconds: 2),
        );
        Get.until((route) => route.settings.name == AppRoutes.RIDER_TRIP_TRACKING);
      } else if (mounted) {
        Get.snackbar(
          'خطأ',
          'فشل تحديث المسار، يرجى المحاولة مرة أخرى',
          backgroundColor: Colors.red,
          colorText: Colors.white,
          snackPosition: SnackPosition.TOP,
        );
      }
    } catch (e) {
      logger.e('❌ Error confirming changes: $e');
      Get.snackbar('خطأ', 'فشل تحديث المسار، يرجى المحاولة مرة أخرى',
          backgroundColor: Colors.red, colorText: Colors.white);
    } finally {
      if (mounted) isSubmitting.value = false;
    }
  }

  List<Marker> _buildMarkers() {
    final markers = <Marker>[];

    markers.add(Marker(
      width: 70,
      height: 70,
      point: originalTrip.pickupLocation.latLng,
      child: EnhancedPinWidget(
          color: PinColors.getColorForStep('pickup'),
          label: "انطلاق",
          number: '1',
          showLabel: true,
          size: 30),
    ));

    for (int i = 0; i < _additionalStops.length; i++) {
      final stop = _additionalStops[i];
      markers.add(Marker(
        width: 70,
        height: 70,
        point: stop.location,
        child: EnhancedPinWidget(
            color: PinColors.getColorForStep('additional_stop'),
            label: "وصول ${i + 1}",
            number: '${i + 2}',
            showLabel: true,
            size: 30),
      ));
    }

    if (_destination.value != null) {
      markers.add(Marker(
        width: 70,
        height: 70,
        point: _destination.value!.latLng,
        child: EnhancedPinWidget(
            color: PinColors.getColorForStep('destination'),
            label: "وصول",
            number: '${_additionalStops.length + 2}',
            showLabel: true,
            size: 30),
      ));
    }

    return markers;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.palette.surfaceVariant,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'تعديل مسار الرحلة',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.white,
                fontSize: 16,
              ),
            ),
            Text(
              originalTrip.pickupLocation.address.length > 30
                  ? 'من: ${originalTrip.pickupLocation.address.substring(0, 30)}...'
                  : 'من: ${originalTrip.pickupLocation.address}',
              style: const TextStyle(fontSize: 11, color: Colors.white70),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        backgroundColor: const Color(0xFFE65100),
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, color: Colors.white),
          onPressed: () => Get.until(
            (route) => route.settings.name == AppRoutes.RIDER_TRIP_TRACKING,
          ),
        ),
        actions: [
          Container(
            margin: const EdgeInsetsDirectional.only(start: 10, top: 10, bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.directions_car, color: Colors.white, size: 14),
                SizedBox(width: 4),
                Text(
                  'جارية',
                  style: TextStyle(color: Colors.white, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Stack(
          children: [
            Obx(() => QuickMap.forEditing(
                  mapController.mapController,
                  mapController.mapCenter.value,
                  _buildMarkers(),
                  (camera, hasGesture) {
                    if (hasGesture && mounted && currentStep.value != 'none') {
                      mapController.mapCenter.value = camera.center;
                      _onMapMove(camera.center);
                    }
                  },
                )),
            GoToMyLocationButton(onPressed: () {
              if (mapController.currentLocation.value != null) {
                mapController.mapController.move(
                  mapController.currentLocation.value!,
                  16.0,
                );
              }
            }),
            MapCenterPin(
                currentStep: currentStep, additionalStops: _additionalStops),
            PositionedDirectional(
              top: 16,
              start: 16,
              child: Obx(() {
                if (currentStep.value == 'none') return const SizedBox.shrink();
                return FloatingActionButton(
                  heroTag: 'cancel_selection',
                  backgroundColor: Colors.red,
                  mini: true,
                  onPressed: () {
                    currentStep.value = 'none';
                    centerAddress.value = '...';
                    _lastStableCenter.value = null;
                  },
                  child: const Icon(Icons.close, color: Colors.white, size: 20),
                );
              }),
            ),
            Obx(() => BottomEditCard(
                  currentStep: currentStep,
                  centerAddress: centerAddress,
                  isLoading: isLoading,
                  isMapMoving: isMapMoving,
                  isFetchingAddress: isFetchingAddress,
                  onConfirmLocation: _confirmCurrentLocation,
                  additionalStops: _additionalStops,
                  tripWaitingTime: tripWaitingTime,
                  waitingTimeLocked: originalTrip.waitingTimeEdited,
                  isSubmitting: isSubmitting,
                  onConfirmChanges: _confirmChanges,
                  onEditStop: (index) {
                    currentStep.value = 'edit_stop_$index';

                    if (index < _additionalStops.length) {
                      final LatLng stopLocation =
                          _additionalStops[index].location;
                      mapController.mapController.move(stopLocation, 15);
                      _lastStableCenter.value = stopLocation;
                      _onMapMove(stopLocation);
                    }
                  },
                  onDeleteStop: (index) {
                    _additionalStops.removeAt(index);
                    _rebuildMarkers();
                    Get.snackbar('تم الحذف', 'تم حذف نقطة التوقف',
                        backgroundColor: Colors.red, colorText: Colors.white);
                  },
                  isExpanded: _isCardExpanded.value,
                  onToggleExpand: (bool expand) {},
                )),
          ],
        ),
      ),
    );
  }
}
