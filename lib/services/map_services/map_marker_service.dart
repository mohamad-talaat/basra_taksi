import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:basra_taksi/views/rider/rider_widgets/pin_color.dart';
import 'package:basra_taksi/views/rider/rider_widgets/pin_painter.dart';

enum MarkerType {
  riderLocationCircle,
  driverCar,
  pickup,
  destination,
  additionalStop,
}

class MapMarkerService extends GetxService {
  static MapMarkerService get to => Get.find();

  static Marker createMarker({
    required MarkerType type,
    required LatLng location,
    String? id,
    String? label,
    String? number,
    Color? color,
    double bearing = 0.0,
    VoidCallback? onTap,
  }) {
    try {
      final markerKey = ValueKey(id ?? '${type.name}_${location.hashCode}');

      return Marker(
        key: markerKey,
        point: location,
        width: _getMarkerWidth(type),
        height: _getMarkerHeight(type),
        alignment: Alignment.center,
        child: GestureDetector(
          onTap: onTap,
          child: _buildMarkerWidget(
            type: type,
            label: label,
            number: number,
            color: color,
            bearing: bearing,
          ),
        ),
      );
    } catch (e) {
      return Marker(
        key: ValueKey('fallback_${type.name}_${location.hashCode}'),
        point: location,
        width: 20,
        height: 20,
        child: const Icon(Icons.location_on, color: Colors.red, size: 30),
      );
    }
  }

  static Widget _buildMarkerWidget({
    required MarkerType type,
    String? label,
    String? number,
    Color? color,
    double bearing = 0.0,
  }) {
    try {
      switch (type) {
        case MarkerType.riderLocationCircle:
          return _buildRiderLocationWidget();

        case MarkerType.driverCar:
          return _buildDriverCarWidget(bearing);

        case MarkerType.pickup:
        case MarkerType.destination:
        case MarkerType.additionalStop:
          return _buildPinWidget(
            label: label ?? '',
            number: number ?? '',
            color: color ?? PinColors.getColorForStep(type.name),
          );
      }
    } catch (e) {
      return Container(
        width: 30,
        height: 30,
        decoration: const BoxDecoration(
          color: Colors.red,
          shape: BoxShape.circle,
        ),
        child: const Icon(Icons.error, color: Colors.white, size: 20),
      );
    }
  }

  static Widget _buildRiderLocationWidget() {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.8, end: 1.2),
      duration: const Duration(seconds: 1),
      builder: (context, scale, child) {
        return Transform.scale(
          scale: scale,
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: Colors.blue.withOpacity(0.7),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.blue.shade900, width: 3),
              boxShadow: [
                BoxShadow(
                  color: Colors.blue.withOpacity(0.4),
                  blurRadius: 3,
                  spreadRadius: 3,
                ),
              ],
            ),
          ),
        );
      },
      onEnd: () {},
    );
  }

  static Widget _buildDriverCarWidget(double bearing) {
    return RepaintBoundary(
      child: _SmoothCarMarker(bearing: bearing),
    );
  }

  static Widget _buildPinWidget({
    required String label,
    required String number,
    required Color color,
  }) {
    return RepaintBoundary(
      child: EnhancedPinWidget(
        label: label,
        number: number,
        color: color,
        showLabel: true,
        size: 25,
      ),
    );
  }

  static double _getMarkerWidth(MarkerType type) {
    switch (type) {
      case MarkerType.riderLocationCircle:
        return 15;
      case MarkerType.driverCar:
        return 30;
      case MarkerType.pickup:
      case MarkerType.destination:
      case MarkerType.additionalStop:
        return 62;
    }
  }

  static double _getMarkerHeight(MarkerType type) {
    return _getMarkerWidth(type);
  }

  static double calculateBearingFromMovement(
    LatLng previousLocation,
    LatLng currentLocation,
  ) {
    try {
      final lat1 = previousLocation.latitude * (math.pi / 180);
      final lat2 = currentLocation.latitude * (math.pi / 180);
      final dLng = (currentLocation.longitude - previousLocation.longitude) *
          (math.pi / 180);

      final y = math.sin(dLng) * math.cos(lat2);
      final x = math.cos(lat1) * math.sin(lat2) -
          math.sin(lat1) * math.cos(lat2) * math.cos(dLng);

      final bearing = math.atan2(y, x) * (180 / math.pi);
      return (bearing + 360) % 360;
    } catch (e) {
      return 0.0;
    }
  }

  static double calculateDistance(LatLng p1, LatLng p2) {
    try {
      const double R = 6371e3;
      final double phi1 = p1.latitude * math.pi / 180;
      final double phi2 = p2.latitude * math.pi / 180;
      final double deltaPhi = (p2.latitude - p1.latitude) * math.pi / 180;
      final double deltaLambda = (p2.longitude - p1.longitude) * math.pi / 180;

      final a = math.sin(deltaPhi / 2) * math.sin(deltaPhi / 2) +
          math.cos(phi1) *
              math.cos(phi2) *
              math.sin(deltaLambda / 2) *
              math.sin(deltaLambda / 2);
      final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));

      return R * c;
    } catch (e) {
      return 0.0;
    }
  }

  static void updateMarkerInList(
    RxList<Marker> markers,
    Marker newMarker,
  ) {
    try {
      final keyToFind = newMarker.key;

      final Map<dynamic, Marker> uniqueMarkers = {};

      for (final marker in markers) {
        if (marker.key != keyToFind) {
          uniqueMarkers[marker.key] = marker;
        }
      }

      uniqueMarkers[keyToFind] = newMarker;

      markers.clear();
      markers.addAll(uniqueMarkers.values);
      markers.refresh();
    } catch (e) { logSwallowed('map_marker_service:229', e); }
  }

  static void removeMarkerFromList(
    RxList<Marker> markers,
    String markerId,
  ) {
    try {
      final int beforeCount = markers.length;

      markers.removeWhere((m) {
        if (m.key is ValueKey) {
          final keyValue = (m.key as ValueKey).value.toString();
          final shouldRemove = keyValue.contains(markerId);
          if (shouldRemove) {}
          return shouldRemove;
        }
        return false;
      });

      final int afterCount = markers.length;
      final int removed = beforeCount - afterCount;
      logger.d(
          '✅ removeMarkerFromList - ID: $markerId | قبل: $beforeCount | بعد: $afterCount | تم حذف: $removed');

      markers.refresh();
    } catch (e) { logSwallowed('map_marker_service:255', e); }
  }

  static void clearAllMarkers(RxList<Marker> markers) {
    try {
      markers.clear();
      markers.refresh();
    } catch (e) { logSwallowed('map_marker_service:262', e); }
  }
}

class _SmoothCarMarker extends StatefulWidget {
  final double bearing;
  const _SmoothCarMarker({required this.bearing});

  @override
  State<_SmoothCarMarker> createState() => _SmoothCarMarkerState();
}

class _SmoothCarMarkerState extends State<_SmoothCarMarker>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;
  double _currentAngle = 0;

  @override
  void initState() {
    super.initState();
    _currentAngle = widget.bearing;
    _ctrl = AnimationController(
      duration: const Duration(milliseconds: 400),
      vsync: this,
    );
    _anim = Tween<double>(begin: _currentAngle, end: _currentAngle)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
  }

  @override
  void didUpdateWidget(_SmoothCarMarker old) {
    super.didUpdateWidget(old);
    final diff = (widget.bearing - old.bearing).abs();
    if (diff > 1.0) {
      final from = _anim.value;
      _anim = Tween<double>(begin: from, end: widget.bearing)
          .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, __) => Transform.rotate(
        angle: _anim.value * (math.pi / 180),
        child: Image.asset(
          'assets/images/car.png',
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) =>
              const Icon(Icons.directions_car, color: Colors.blue, size: 25),
        ),
      ),
    );
  }
}
