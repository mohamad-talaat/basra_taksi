import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/services/map_services/map_marker_service.dart';
import 'package:basra_taksi/utils/ui/pin_colors.dart';
import 'package:basra_taksi/utils/safe_log.dart';

void _logDebug(String message) {
  if (kDebugMode) {}
}

void _logVerbose(String message) {
  if (kDebugMode) {}
}

class TripMarkersManager {
  static String getPickupMarkerId(String tripId) =>
      'pickup_trip_${tripId}_pickup';
  static String getDestinationMarkerId(String tripId) =>
      'destination_trip_${tripId}_destination';
  static String getAdditionalStopMarkerId(String tripId, int index) =>
      'additionalStop_trip_${tripId}_stop_$index';
  static String getDriverCarMarkerId(String tripId) =>
      'driverCar_trip_${tripId}_driver_car';
  static String getRiderLocationMarkerId() => 'rider_current_location_circle';

  static void setupTripMarkers({
    required RxList<Marker> markers,
    required TripModel trip,
    LatLng? driverLocation,
    LatLng? riderLocation,
    double driverBearing = 0.0,
    bool isDriverView = false,
  }) {
    _logDebug(
        '🗺️ [TripMarkersManager] Setting up markers for trip ${trip.id}');

    _completeCleanup(markers);

    final List<Marker> newMarkers = [];

    try {
      newMarkers.add(MapMarkerService.createMarker(
        type: MarkerType.pickup,
        location: trip.pickupLocation.latLng,
        id: getPickupMarkerId(trip.id),
        label: 'انطلاق',
        number: '',
        color: PinColors.getColorForStep('pickup'),
      ));

      newMarkers.add(MapMarkerService.createMarker(
        type: MarkerType.destination,
        location: trip.destinationLocation.latLng,
        id: getDestinationMarkerId(trip.id),
        label: 'وصول',
        number: '1',
        color: PinColors.getColorForStep('destination'),
      ));

      for (int i = 0; i < trip.additionalStops.length; i++) {
        final stop = trip.additionalStops[i];
        newMarkers.add(MapMarkerService.createMarker(
          type: MarkerType.additionalStop,
          location: stop.location,
          id: getAdditionalStopMarkerId(trip.id, i),
          label: 'وصول ${i + 1}',
          number: '${i + 1}',
          color: PinColors.getColorForStep('additional_stop'),
        ));
      }

      if (driverLocation != null) {
        try {
          final carMarker = MapMarkerService.createMarker(
            type: MarkerType.driverCar,
            location: driverLocation,
            id: getDriverCarMarkerId(trip.id),
            bearing: driverBearing,
          );
          newMarkers.add(carMarker);
        } catch (e) {
          _logDebug('❌ Failed to add driver car marker: $e');
        }
      }

      if (!isDriverView && riderLocation != null) {
        try {
          final riderMarker = MapMarkerService.createMarker(
            type: MarkerType.riderLocationCircle,
            location: riderLocation,
            id: getRiderLocationMarkerId(),
          );
          newMarkers.add(riderMarker);
        } catch (e) {
          _logDebug('❌ Failed to add rider location marker: $e');
        }
      }

      markers.value = newMarkers;

      _logDebug('✅ Trip markers setup complete. Total: ${newMarkers.length}');
    } catch (e) {
      _logDebug('❌ Critical error in setupTripMarkers: $e');

      try {
        markers.clear();
        markers.addAll(newMarkers);
      } catch (err) { logSwallowed('trip_markers_manager.setupTripMarkers', err); }
    }
  }

  static void _completeCleanup(RxList<Marker> markers) {
    final beforeCount = markers.length;

    try {
      final toRemove = <Marker>[];

      for (final m in markers) {
        try {
          if (m.key is ValueKey) {
            final key = (m.key as ValueKey).value.toString();
            if (key.contains('_trip_') ||
                key.startsWith('pickup_') ||
                key.startsWith('destination_') ||
                key.startsWith('additionalStop_') ||
                key.startsWith('driverCar_') ||
                key.startsWith('driver_') ||
                key == 'driver_car' ||
                key.contains('riderLocationCircle') ||
                key.contains('rider_current_location')) {
              toRemove.add(m);
            }
          }
        } catch (err) { logSwallowed('trip_markers_manager._completeCleanup', err); }
      }

      for (final m in toRemove) {
        markers.remove(m);
      }

      final removed = beforeCount - markers.length;
      if (removed > 0) {}
    } catch (e) {
      _logDebug('❌ Critical error in cleanup: $e');
    }
  }

  static void updateDriverCarMarker({
    required RxList<Marker> markers,
    required String tripId,
    required LatLng driverLocation,
    double bearing = 0.0,
  }) {
    try {
      final carMarkerId = getDriverCarMarkerId(tripId);

      markers.removeWhere((m) {
        if (m.key is ValueKey) {
          final key = (m.key as ValueKey).value.toString();
          return key == carMarkerId ||
              key.startsWith('driverCar_') ||
              key == 'driver_car' ||
              key.contains('driver_car');
        }
        return false;
      });

      final newMarker = MapMarkerService.createMarker(
        type: MarkerType.driverCar,
        location: driverLocation,
        id: carMarkerId,
        bearing: bearing,
      );

      markers.add(newMarker);
    } catch (e) {
      _logDebug('❌ Error updating driver car marker: $e');
    }
  }

  static void updateRiderLocationMarker({
    required RxList<Marker> markers,
    required LatLng riderLocation,
  }) {
    try {
      final riderMarkerId = getRiderLocationMarkerId();

      markers.removeWhere((m) {
        if (m.key is ValueKey) {
          final key = (m.key as ValueKey).value.toString();
          return key == riderMarkerId ||
              key.contains('riderLocationCircle') ||
              key.contains('rider_current_location');
        }
        return false;
      });

      final newMarker = MapMarkerService.createMarker(
        type: MarkerType.riderLocationCircle,
        location: riderLocation,
        id: riderMarkerId,
      );

      markers.add(newMarker);
    } catch (e) {
      _logDebug('❌ Error updating rider location marker: $e');
    }
  }

  static void clearTripMarkers(RxList<Marker> markers, String tripId) {
    final beforeCount = markers.length;

    markers.removeWhere((m) {
      if (m.key is ValueKey) {
        final key = (m.key as ValueKey).value.toString();
        return key.contains('_trip_$tripId') ||
            key.contains('_$tripId') ||
            key.contains(tripId) ||
            key.startsWith('pickup_') ||
            key.startsWith('destination_') ||
            key.startsWith('additionalStop_') ||
            key.startsWith('driverCar_') ||
            key.startsWith('driver_') ||
            key == 'driver_car';
      }
      return false;
    });

    final removed = beforeCount - markers.length;
    if (removed > 0) {
      _logVerbose('🧹 Removed $removed markers for trip $tripId');
    }
  }

  static void clearAllTripMarkers(RxList<Marker> markers) {
    try {
      Marker? riderMarker;
      try {
        riderMarker = markers.firstWhereOrNull((m) {
          if (m.key is ValueKey) {
            final key = (m.key as ValueKey).value.toString();
            return key == getRiderLocationMarkerId();
          }
          return false;
        });
      } catch (err) { logSwallowed('trip_markers_manager.clearAllTripMarkers', err); }

      _completeCleanup(markers);

      if (riderMarker != null) {
        markers.add(riderMarker);
      }
    } catch (e) {
      _logDebug('❌ Error in clearAllTripMarkers: $e');
    }
  }

  static bool hasMarker(RxList<Marker> markers, String markerId) {
    return markers.any((m) {
      if (m.key is ValueKey) {
        return (m.key as ValueKey).value == markerId;
      }
      return false;
    });
  }

  static int getTripMarkersCount(RxList<Marker> markers, String tripId) {
    return markers.where((m) {
      if (m.key is ValueKey) {
        final key = (m.key as ValueKey).value.toString();
        return key.contains('_trip_$tripId');
      }
      return false;
    }).length;
  }
}
