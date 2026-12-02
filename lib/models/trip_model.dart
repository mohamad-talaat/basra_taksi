import 'dart:convert';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/backend_adapter.dart';
import 'package:latlong2/latlong.dart';
import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/utils/safe_log.dart';

enum TripStatus {
  pending,
  accepted,
  driverArrived,
  inProgress,
  completed,
  cancelled,
}

enum TripType {
  taxi,
  lineHire,
  delivery,
}

enum RiderType {
  regularTaxi,
  lineService,
  delivery,
  external,
}

class AdditionalStop {
  final String id;
  final LatLng location;
  final String address;
  final int stopNumber;

  /// Road km from the previous point of the route (destination → this stop); null until measured.
  final double? segmentDistanceKm;

  AdditionalStop({
    required this.id,
    required this.location,
    required this.address,
    required this.stopNumber,
    this.segmentDistanceKm,
  });

  AdditionalStop copyWith({
    String? id,
    LatLng? location,
    String? address,
    int? stopNumber,
    double? segmentDistanceKm,
  }) {
    return AdditionalStop(
      id: id ?? this.id,
      location: location ?? this.location,
      address: address ?? this.address,
      stopNumber: stopNumber ?? this.stopNumber,
      segmentDistanceKm: segmentDistanceKm ?? this.segmentDistanceKm,
    );
  }

  factory AdditionalStop.fromMap(Map<String, dynamic> map) {
    return AdditionalStop(
      id: map['id'] ?? '',
      location: LatLng(
        (map['location']?['lat'] as num?)?.toDouble() ?? 0.0,
        (map['location']?['lng'] as num?)?.toDouble() ?? 0.0,
      ),
      address: map['address'] ?? '',
      stopNumber: (map['stopNumber'] as num?)?.toInt() ?? 0,
      segmentDistanceKm: (map['segmentDistanceKm'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'location': {'lat': location.latitude, 'lng': location.longitude},
        'address': address,
        'stopNumber': stopNumber,
        if (segmentDistanceKm != null) 'segmentDistanceKm': segmentDistanceKm,
      };
}

class LocationPoint {
  final double lat;
  final double lng;
  final String address;

  LocationPoint({
    required this.lat,
    required this.lng,
    required this.address,
  });

  LatLng get latLng => LatLng(lat, lng);
  factory LocationPoint.fromMap(Map<String, dynamic> map) {
    double d(dynamic v) {
      if (v == null) return 0.0;
      if (v is double) return v;
      if (v is int) return v.toDouble();
      return double.tryParse(v.toString()) ?? 0.0;
    }

    double latitude = d(map['lat'] ?? map['pickupLat'] ?? map['latitude']);
    double longitude = d(map['lng'] ?? map['pickupLng'] ?? map['longitude']);
    String addr = map['address'] ?? map['pickupAddress'] ?? '';

    return LocationPoint(
      lat: latitude,
      lng: longitude,
      address: addr,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'lat': lat,
      'lng': lng,
      'address': address,
    };
  }
}

class TripModel {
  final String id;
  final String? riderId;
  final String? driverId;
  final bool isPlusTrip;
  final String? riderName;
  final String? driverName;
  final String? riderPhone;
  final TripType tripType;
  UserModel? driver;
  UserModel? rider;
  final RiderType riderType;
  String? promoCode;
  final LocationPoint pickupLocation;
  final LocationPoint destinationLocation;
  final String? discountCode;
  final double? discountAmount;
  final double? originalFare;
  /// App commission on this trip. Only the backend sends it, and only to the trip's driver.
  final double? commission;
  final double? driverEarning;
  final TripStatus status;
  final double fare;
  final double distance;
  final int estimatedDuration;
  final DateTime createdAt;
  final DateTime? acceptedAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final String? notes;
  final List<LatLng>? routePolyline;

  final List<AdditionalStop> additionalStops;

  final bool isRoundTrip;

  final int waitingTime;
  final bool waitingTimeEdited;
  final bool isRush;
  final String? paymentMethod;
  final bool destinationChanged;
  final DateTime? destinationChangedAt;
  final bool driverNotified;
  final bool? driverApproved;
  final double? newFare;
  final int? driverRating;
  final String? driverComment;
  final int? riderRating;
  final String? riderComment;
  final DateTime? expiresAt;
  final String tripCode;
  final Map<String, dynamic>? pendingChanges;

  TripModel({
    required this.id,
    required this.riderId,
    this.riderPhone,
    this.discountCode,
    this.driver,
    this.rider,
    this.driverId,
    this.tripType = TripType.taxi,
    this.riderType = RiderType.regularTaxi,
    this.riderName,
    this.driverName,
    this.promoCode,
    this.isPlusTrip = false,
    required this.pickupLocation,
    required this.destinationLocation,
    this.status = TripStatus.pending,
    required this.fare,
    required this.distance,
    required this.estimatedDuration,
    required this.createdAt,
    this.discountAmount,
    this.originalFare,
    this.commission,
    this.driverEarning,
    this.acceptedAt,
    this.startedAt,
    this.completedAt,
    this.notes,
    this.routePolyline,
    this.additionalStops = const [],
    this.isRoundTrip = false,
    this.waitingTime = 0,
    this.waitingTimeEdited = false,
    this.isRush = false,
    this.paymentMethod,
    this.destinationChanged = false,
    this.destinationChangedAt,
    this.driverNotified = false,
    this.driverApproved,
    this.newFare,
    this.driverRating,
    this.driverComment,
    this.riderRating,
    this.riderComment,
    this.expiresAt,
    this.pendingChanges,
    String? tripCode,
  }) : tripCode = id;

  factory TripModel.fromMap(Map<String, dynamic> map) {
    double d(dynamic v, [double fallback = 0.0]) {
      if (v == null) return fallback;
      if (v is double) return v;
      if (v is int) return v.toDouble();
      return double.tryParse(v.toString()) ?? fallback;
    }

    int i(dynamic v, [int fallback = 0]) {
      if (v == null) return fallback;
      if (v is int) return v;
      if (v is double) return v.toInt();
      return int.tryParse(v.toString()) ?? fallback;
    }

    bool b(dynamic v, [bool fallback = false]) {
      if (v == null) return fallback;
      if (v is bool) return v;
      return v.toString().toLowerCase() == 'true';
    }

    List<LatLng>? polyline;
    if (map['routePolyline'] != null && map['routePolyline'] is List) {
      polyline = (map['routePolyline'] as List).map((point) {
        if (point is Map) {
          return LatLng(
            (point['lat'] ?? 0.0).toDouble(),
            (point['lng'] ?? 0.0).toDouble(),
          );
        }
        return const LatLng(0, 0);
      }).toList();
    }

    T parseEnum<T>(List<T> values, String? key, T defaultValue) {
      if (key == null) return defaultValue;

      String snakeToCamel(String s) => s.replaceAllMapped(
          RegExp(r'_([a-z])'), (m) => m.group(1)!.toUpperCase());
      return values.firstWhere(
        (e) {
          final name = e.toString().split('.').last;
          return name == key ||
              name == snakeToCamel(key) ||
              e.toString() == key;
        },
        orElse: () => defaultValue,
      );
    }

    UserModel? parsedRider;
    UserModel? parsedDriver;
    try {
      if (map['rider'] != null &&
          map['rider'] is Map &&
          (map['rider']['name']?.toString().isNotEmpty == true)) {
        parsedRider =
            UserModel.fromMap(Map<String, dynamic>.from(map['rider']));
      }
      if (map['driver'] != null &&
          map['driver'] is Map &&
          (map['driver']['name']?.toString().isNotEmpty == true)) {
        parsedDriver =
            UserModel.fromMap(Map<String, dynamic>.from(map['driver']));
      }
    } catch (err) { logSwallowed('trip_model.snakeToCamel', err); }

    return TripModel(
      id: (map['_id'] ?? map['id'] ?? map['tripId'] ?? map['tripCode'] ?? '')
          .toString(),
      riderId: (map['riderId'] ?? '').toString(),
      promoCode: map['promoCode']?.toString(),
      discountCode: map['discountCode']?.toString(),
      discountAmount: map['discountAmount'] != null
          ? d(map['discountAmount'])
          : map['discount_amount'] != null
              ? d(map['discount_amount'])
              : null,
      originalFare: map['originalFare'] != null
          ? d(map['originalFare'])
          : map['original_fare'] != null
              ? d(map['original_fare'])
              : null,
      commission: map['commission'] != null ? d(map['commission']) : null,
      driverEarning:
          map['driverEarning'] != null ? d(map['driverEarning']) : null,
      driverId: map['driverId']?.toString(),
      isPlusTrip: map['isPlusTrip'] ?? false,
      riderName: map['riderName']?.toString(),
      riderPhone: map['riderPhone']?.toString(),
      driverName: map['driverName']?.toString(),
      pickupLocation:
          map['pickupLocation'] != null && map['pickupLocation'] is Map
              ? LocationPoint.fromMap(
                  Map<String, dynamic>.from(map['pickupLocation']))
              : LocationPoint(
                  lat: (map['pickupLat'] ?? 0.0).toDouble(),
                  lng: (map['pickupLng'] ?? 0.0).toDouble(),
                  address: map['pickupAddress']?.toString() ?? '',
                ),
      destinationLocation: map['destinationLocation'] != null &&
              map['destinationLocation'] is Map
          ? LocationPoint.fromMap(
              Map<String, dynamic>.from(map['destinationLocation']))
          : LocationPoint(
              lat: (map['destinationLat'] ?? 0.0).toDouble(),
              lng: (map['destinationLng'] ?? 0.0).toDouble(),
              address: (map['destinationAddress']?.toString() ?? ''),
            ),
      status: parseEnum(TripStatus.values, map['status'], TripStatus.pending),
      tripType: parseEnum(TripType.values, map['tripType'], TripType.taxi),
      riderType:
          parseEnum(RiderType.values, map['riderType'], RiderType.regularTaxi),
      fare: d(map['fare']),
      distance: d(map['distance']),
      estimatedDuration: i(map['estimatedDuration']),
      createdAt: _parseDateTime(map['createdAt']) ?? DateTime.now(),
      acceptedAt: _parseDateTime(map['acceptedAt']),
      startedAt: _parseDateTime(map['startedAt']),
      completedAt: _parseDateTime(map['completedAt']),
      notes: map['notes']?.toString(),
      routePolyline: polyline,
      additionalStops: _parseAdditionalStops(map['additionalStops']),
      isRoundTrip: b(map['isRoundTrip']),
      waitingTime: i(map['waitingTime']),
      waitingTimeEdited: b(map['waitingTimeEdited']),
      isRush: b(map['isRush']),
      paymentMethod: map['paymentMethod']?.toString(),
      destinationChanged: b(map['destinationChanged']),
      destinationChangedAt: _parseDateTime(map['destinationChangedAt']),
      driverNotified: b(map['driverNotified']),
      driverApproved:
          map['driverApproved'] != null ? b(map['driverApproved']) : null,
      newFare: map['newFare'] != null ? d(map['newFare']) : null,
      pendingChanges: map['pendingChanges'] != null
          ? Map<String, dynamic>.from(map['pendingChanges'])
          : null,
      expiresAt: _parseDateTime(map['expiresAt']),
      rider: parsedRider,
      driver: parsedDriver,
    );
  }

  static DateTime? _parseDateTime(dynamic value) {
    if (value == null) return null;
    try {
      if (value is Map && value.containsKey('\$date')) {
        return DateTime.parse(value['\$date'].toString());
      }
      if (value is Timestamp) return value.toDate();
      if (value is String) return DateTime.parse(value);
      if (value is DateTime) return value;

      if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    } catch (e) {
      logger.w("❌ Error parsing date: $value -> $e");
    }
    return null;
  }

  static List<AdditionalStop> _parseAdditionalStops(dynamic value) {
    if (value == null) return [];
    try {
      if (value is String) {
        if (value.isEmpty || value == '[]') return [];
        final decoded = json.decode(value);
        if (decoded is List) {
          return decoded
              .map((stop) =>
                  AdditionalStop.fromMap(Map<String, dynamic>.from(stop)))
              .toList();
        }
      }

      if (value is List) {
        return value
            .map((stop) =>
                AdditionalStop.fromMap(Map<String, dynamic>.from(stop)))
            .toList();
      }
    } catch (e) {
      logger.w("❌ Error parsing additionalStops: $value -> $e");
    }
    return [];
  }

  Map<String, dynamic> toMap() {
    if (routePolyline != null) {}

    return {
      'id': id,
      'riderId': riderId,
      'promoCode': promoCode,
      'driverId': driverId,
      'isPlusTrip': isPlusTrip,
      'discountCode': discountCode,
      'discountAmount': discountAmount,
      'originalFare': originalFare,
      'riderPhone': riderPhone,
      'driverName': driverName,
      'riderName': riderName,
      'status': status.name,
      'tripType': tripType.name,
      'riderType': riderType.name,
      'fare': fare,
      'distance': distance,
      'pickupLocation': pickupLocation.toMap(),
      'destinationLocation': destinationLocation.toMap(),
      'createdAt': createdAt.toIso8601String(),
      'acceptedAt': acceptedAt?.toIso8601String(),
      'completedAt': completedAt?.toIso8601String(),
      'additionalStops': additionalStops.map((stop) => stop.toMap()).toList(),
      'routePolyline': routePolyline
          ?.map((p) => {'lat': p.latitude, 'lng': p.longitude})
          .toList(),
      'estimatedDuration': estimatedDuration,
      'startedAt': startedAt != null ? Timestamp.fromDate(startedAt!) : null,
      'notes': notes,
      'isRoundTrip': isRoundTrip,
      'waitingTime': waitingTime,
      'waitingTimeEdited': waitingTimeEdited,
      'isRush': isRush,
      'paymentMethod': paymentMethod,
      'destinationChanged': destinationChanged,
      'destinationChangedAt': destinationChangedAt != null
          ? Timestamp.fromDate(destinationChangedAt!)
          : null,
      'driverNotified': driverNotified,
      'driverApproved': driverApproved,
      'newFare': newFare,
      'driverRating': driverRating,
      'driverComment': driverComment,
      'riderRating': riderRating,
      'riderComment': riderComment,
      'expiresAt': expiresAt != null ? Timestamp.fromDate(expiresAt!) : null,
      'pendingChanges': pendingChanges,
      'tripCode': tripCode,
    };
  }

  String get riderTypeLabel {
    switch (riderType) {
      case RiderType.regularTaxi:
        return 'راكب';
      case RiderType.lineService:
        return 'طلب خط';
      case RiderType.delivery:
        return 'طلب توصيل';
      case RiderType.external:
        return 'عميل خارجي';
    }
  }

  String get tripTypeLabel {
    switch (tripType) {
      case TripType.taxi:
        return 'طلب تاكسي';
      case TripType.lineHire:
        return 'طلب خط';
      case TripType.delivery:
        return 'طلب توصيل';
    }
  }

  TripModel copyWith({
    String? id,
    String? riderId,
    String? driverId,
    LocationPoint? pickupLocation,
    LocationPoint? destinationLocation,
    TripStatus? status,
    String? promoCode,
    String? discountCode,
    String? riderPhone,
    String? riderName,
    String? driverName,
    UserModel? driver,
    UserModel? rider,
    double? fare,
    double? distance,
    int? estimatedDuration,
    DateTime? createdAt,
    DateTime? acceptedAt,
    DateTime? startedAt,
    DateTime? completedAt,
    String? notes,
    List<LatLng>? routePolyline,
    List<AdditionalStop>? additionalStops,
    TripType? tripType,
    RiderType? riderType,
    bool? isRoundTrip,
    int? waitingTime,
    bool? waitingTimeEdited,
    bool? isRush,
    String? paymentMethod,
    bool? destinationChanged,
    DateTime? destinationChangedAt,
    bool? driverNotified,
    bool? driverApproved,
    double? newFare,
    DateTime? expiresAt,
    Map<String, dynamic>? pendingChanges,
    bool? isPlusTrip,
    double? discountAmount,
    double? originalFare,
    double? commission,
    double? driverEarning,
    int? driverRating,
    String? driverComment,
    int? riderRating,
    String? riderComment,
  }) {
    return TripModel(
      id: id ?? this.id,
      riderId: riderId ?? this.riderId,
      driverId: driverId ?? this.driverId,
      riderPhone: riderPhone ?? this.riderPhone,
      promoCode: promoCode ?? this.promoCode,
      pickupLocation: pickupLocation ?? this.pickupLocation,
      destinationLocation: destinationLocation ?? this.destinationLocation,
      status: status ?? this.status,
      driver: driver ?? this.driver,
      rider: rider ?? this.rider,
      discountCode: discountCode ?? this.discountCode,
      riderName: riderName ?? this.riderName,
      driverName: driverName ?? this.driverName,
      fare: fare ?? this.fare,
      distance: distance ?? this.distance,
      estimatedDuration: estimatedDuration ?? this.estimatedDuration,
      createdAt: createdAt ?? this.createdAt,
      acceptedAt: acceptedAt ?? this.acceptedAt,
      startedAt: startedAt ?? this.startedAt,
      completedAt: completedAt ?? this.completedAt,
      notes: notes ?? this.notes,
      routePolyline: routePolyline ?? this.routePolyline,
      additionalStops: additionalStops ?? this.additionalStops,
      isRoundTrip: isRoundTrip ?? this.isRoundTrip,
      waitingTime: waitingTime ?? this.waitingTime,
      waitingTimeEdited: waitingTimeEdited ?? this.waitingTimeEdited,
      isRush: isRush ?? this.isRush,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      destinationChanged: destinationChanged ?? this.destinationChanged,
      destinationChangedAt: destinationChangedAt ?? this.destinationChangedAt,
      driverNotified: driverNotified ?? this.driverNotified,
      driverApproved: driverApproved ?? this.driverApproved,
      newFare: newFare ?? this.newFare,
      expiresAt: expiresAt ?? this.expiresAt,
      pendingChanges: pendingChanges ?? this.pendingChanges,
      tripType: tripType ?? this.tripType,
      riderType: riderType ?? this.riderType,
      isPlusTrip: isPlusTrip ?? this.isPlusTrip,
      discountAmount: discountAmount ?? this.discountAmount,
      originalFare: originalFare ?? this.originalFare,
      commission: commission ?? this.commission,
      driverEarning: driverEarning ?? this.driverEarning,
      driverRating: driverRating ?? this.driverRating,
      driverComment: driverComment ?? this.driverComment,
      riderRating: riderRating ?? this.riderRating,
      riderComment: riderComment ?? this.riderComment,
    );
  }

  bool get isActive => [
        TripStatus.accepted,
        TripStatus.driverArrived,
        TripStatus.inProgress
      ].contains(status);

  bool get isCompleted =>
      [TripStatus.completed, TripStatus.cancelled].contains(status);

  String get statusText {
    switch (status) {
      case TripStatus.pending:
        return 'في انتظار السائق';
      case TripStatus.accepted:
        return 'تم قبول الرحلة';
      case TripStatus.driverArrived:
        return 'وصل السائق';
      case TripStatus.inProgress:
        return 'جاري التوصيل';
      case TripStatus.completed:
        return 'مكتملة';
      case TripStatus.cancelled:
        return 'ملغاة';
    }
  }

  Null get dropoffLocation => null;
}
