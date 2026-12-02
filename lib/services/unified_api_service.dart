import 'dart:async';
import 'dart:convert';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:http/http.dart' as http;
import 'package:basra_taksi/services/shared_http_client.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as client;
import '../config/backend_config.dart';
import '../main.dart';
import 'auth/session_auth.dart';
import 'package:basra_taksi/utils/safe_log.dart';

class UnifiedApiService extends GetxService {
  static UnifiedApiService get to => Get.find<UnifiedApiService>();

  final _baseUrl = BackendConfig.backendUrl;

  final isHealthy = true.obs;
  Timer? _healthTimer;

  @override
  void onInit() {
    super.onInit();
    _startHealthCheck();
  }

  Future<Map<String, dynamic>> editTripLocation({
    required String tripId,
    required LocationPoint? pickupLocation,
    required LocationPoint? destinationLocation,
    required List<AdditionalStop> additionalStops,
    required String riderId,
  }) async {
    try {
      final response = await client.patch(
        Uri.parse('$_baseUrl/api/trips/$tripId/edit-location'),
        headers: await SessionAuth.headers(),
        body: json.encode({
          'pickupLocation': pickupLocation?.toMap(),
          'destinationLocation': destinationLocation?.toMap(),
          'additionalStops': additionalStops.map((s) => s.toMap()).toList(),
          'riderId': riderId,
        }),
      );

      if (response.statusCode == 200) {
        return json.decode(response.body);
      } else {
        final error = json.decode(response.body);
        throw Exception(error['error'] ?? 'فشل التعديل');
      }
    } catch (e) {
      logger.e('❌ خطأ في editTripLocation: $e');
      rethrow;
    }
  }

  void _startHealthCheck() {
    _healthTimer = Timer.periodic(const Duration(seconds: 45), (_) async {
      try {
        final res = await sharedHttp
            .get(Uri.parse('$_baseUrl/health'))
            .timeout(const Duration(seconds: 5));
        final wasUnhealthy = !isHealthy.value;
        isHealthy.value = res.statusCode == 200;

        if (wasUnhealthy && isHealthy.value) {
          logger.i('✅ Backend connection restored');
        }
      } catch (e) {
        if (isHealthy.value) {
          logger.w('⚠️ Backend unreachable: $e');
        }
        isHealthy.value = false;
      }
    });
  }

  Future<bool> notifyTripRequest(String tripId, List<String> driverIds) async {
    final res = await _request('POST', '/api/notify/trip-request', body: {
      'tripId': tripId,
      'driverIds': driverIds,
    });
    return res['success'] == true;
  }

  Future<bool> notifyTripStatus({
    required String tripId,
    required String status,
    required String riderId,
    String? driverName,
  }) async {
    final res = await _request('POST', '/api/notify/trip-status', body: {
      'tripId': tripId,
      'status': status,
      'riderId': riderId,
      'driverName': driverName,
    });
    return res['success'] == true;
  }

  Future<bool> notifyChatMessage({
    required String chatId,
    required String senderId,
    required String receiverId,
    required String message,
    String? tripId,
  }) async {
    final res = await _request('POST', '/api/notify/chat', body: {
      'chatId': chatId,
      'senderId': senderId,
      'receiverId': receiverId,
      'message': message,
      'tripId': tripId,
    });
    return res['success'] == true;
  }

  Future<bool> notifyAccountStatus({
    required String userId,
    required String status,
    String? reason,
  }) async {
    final res = await _request('POST', '/api/notify/account-status', body: {
      'userId': userId,
      'status': status,
      'reason': reason,
    });
    return res['success'] == true;
  }

  Future<bool> notifyAdminBroadcast({
    required String title,
    required String body,
    String target = 'all',
    String? userId,
  }) async {
    final res = await _request('POST', '/api/notify/admin-broadcast', body: {
      'title': title,
      'body': body,
      'target': target,
      'userId': userId,
    });
    return res['success'] == true;
  }

  Future<bool> notifyPayment({
    required String userId,
    required String type,
    required double amount,
    String status = 'success',
  }) async {
    final res = await _request('POST', '/api/notify/payment', body: {
      'userId': userId,
      'type': type,
      'amount': amount,
      'status': status,
    });
    return res['success'] == true;
  }

  Future<Map<String, dynamic>> createTrip(Map<String, dynamic> tripData) async {
    final res = await _request('POST', '/api/trips', body: tripData);

    logger.i('🔍 [UNIFIED API] createTrip - الرد من الباك إند:');
    logger.i('  success: ${res['success']}');

    return res;
  }

  Future<Map<String, dynamic>> acceptTrip(
    String tripId,
    String driverId, {
    String? driverName,
    String? driverPhone,
    String? driverPhoto,
  }) async {
    try {
      logger.i('═══════════════════════════════════');
      logger.i('🚗 Calling /api/trips/$tripId/accept');
      logger.i('👤 Driver: $driverId');
      logger.i('═══════════════════════════════════');

      final res = await _request('POST', '/api/trips/$tripId/accept', body: {
        'driverId': driverId,
        'driverName': driverName ?? '',
        'driverPhone': driverPhone ?? '',
        'driverPhoto': driverPhoto ?? '',
      });

      logger.i('═══════════════════════════════════');
      logger.i('📡 Backend Response:');
      logger.i('  - Full: $res');
      logger.i('═══════════════════════════════════');

      return res;
    } catch (e) {
      logger.e('❌ Exception in acceptTrip: $e');
      return {
        'success': false,
        'error': e.toString(),
        'code': 'EXCEPTION',
      };
    }
  }

  Future<bool> updateTrip(String tripId, Map<String, dynamic> data) async {
    final res = await _request('PATCH', '/api/trips/$tripId', body: data);
    return res['success'] == true;
  }

  Future<Map<String, dynamic>?> getTrip(String tripId) async {
    return await getTripById(tripId);
  }

  Future<Map<String, dynamic>> processTripPayment({
    required String tripId,
    required double receivedAmount,
  }) async {
    try {
      logger.i('💳 Sending payment processing request for trip: $tripId');
      final response = await _request(
        'POST',
        '/api/trips/$tripId/process-payment',
        body: {'receivedAmount': receivedAmount},
      );

      if (response['success'] == true) {
        logger.i('✅ Payment processed successfully by the server.');
      } else {
        
        
        logger.e('❌❌ [PAYMENT FAILED] tripId=$tripId');
        logger.e('❌   error   : ${response['error']}');
        logger.e('❌   message : ${response['message']}');
        logger.e('❌   status  : ${response['statusCode']}');
        logger.e('❌   body    : ${response['body']}');
        
        
        final rawBody = response['body'];
        if (rawBody is String && rawBody.isNotEmpty) {
          try {
            final parsed = jsonDecode(rawBody) as Map<String, dynamic>;
            if (parsed['stack'] != null) {
              logger.e('❌   SERVER STACK TRACE:\n${parsed['stack']}');
            }
          } catch (err) { logSwallowed('unified_api_service.updateTrip', err); }
        }
      }

      return response;
    } catch (e) {
      logger.e('❌ Exception in processTripPayment: $e');
      return {'success': false, 'error': 'فشل الاتصال بالخادم'};
    }
  }

  Future<Map<String, dynamic>> getTripById(String tripId) async {
    try {
      final res = await _request('GET', '/api/trips/$tripId');

      if (res['success'] == true && res['trip'] != null) {
        final tripData = res['trip'];

        return {'success': true, 'trip': tripData};
      }
      return res;
    } catch (e) {
      logger.e('❌ Error getting trip: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, dynamic>?> getActiveTrip(String userId) async {
    final res = await _request('GET', '/api/trips/active/$userId');
    return res['trip'];
  }

  Future<List<Map<String, dynamic>>> findNearbyDrivers({
    required double lat,
    required double lng,
    double radius = 10.0,
    bool isPlusTrip = false,
  }) async {
    final res = await _request('POST', '/api/drivers/nearby', body: {
      'lat': lat,
      'lng': lng,
      'radius': radius,
      'isPlusTrip': isPlusTrip,
    });

    if (res['success'] == true && res['drivers'] != null) {
      return List<Map<String, dynamic>>.from(res['drivers']);
    }
    return [];
  }

  Future<void> updateDriverLocation(
      String driverId, double lat, double lng) async {
    await _request('POST', '/api/drivers/$driverId/location', body: {
      'lat': lat,
      'lng': lng,
    });
  }

  Future<bool> sendDriverHeartbeat({
    required String driverId,
    required double lat,
    required double lng,
  }) async {
    try {
      final res =
          await _request('POST', '/api/drivers/$driverId/heartbeat', body: {
        'lat': lat,
        'lng': lng,
      });
      return res['success'] == true;
    } catch (e) {
      logger.w('⚠️ Heartbeat error: $e');
      return false;
    }
  }

  Future<void> updateTripLocation({
    required String tripId,
    required String driverId,
    required double lat,
    required double lng,
  }) async {
    await _request('POST', '/api/trips/$tripId/location', body: {
      'driverId': driverId,
      'lat': lat,
      'lng': lng,
    });
  }

  Future<void> sendRiderTripLocation({
    required String tripId,
    required double lat,
    required double lng,
  }) async {
    await _request('POST', '/api/trips/$tripId/rider-location', body: {
      'lat': lat,
      'lng': lng,
    });
  }

  dynamic _sanitizeData(dynamic data) {
    if (data == null) return null;
    if (data is Map) {
      return data
          .map((key, value) => MapEntry(key.toString(), _sanitizeData(value)));
    } else if (data is List) {
      return data.map((item) => _sanitizeData(item)).toList();
    } else if (data is DateTime) {
      return data.toUtc().toIso8601String();
    } else if (data is Enum) {
      return data.name;
    }

    if (data.runtimeType.toString().contains('Timestamp')) {
      try {
        return ((data as dynamic).toDate() as DateTime).toUtc().toIso8601String();
      } catch (e) {
        return data.toString();
      }
    }
    return data;
  }

  Future<http.Response> _send(String method, Uri uri, Object? body) async {
    final headers = await SessionAuth.headers();

    switch (method) {
      case 'GET':
        return sharedHttp
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 12));
      case 'POST':
        return sharedHttp
            .post(uri, headers: headers, body: jsonEncode(body))
            .timeout(const Duration(seconds: 15));
      case 'PUT':
        return sharedHttp
            .put(uri, headers: headers, body: jsonEncode(body))
            .timeout(const Duration(seconds: 12));
      case 'PATCH':
        return sharedHttp
            .patch(uri, headers: headers, body: jsonEncode(body))
            .timeout(const Duration(seconds: 12));
      case 'DELETE':
        return sharedHttp
            .delete(uri, headers: headers)
            .timeout(const Duration(seconds: 8));
      default:
        throw Exception('Invalid HTTP method');
    }
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String endpoint, {
    Map<String, dynamic>? body,
    int retries = 2,
  }) async {
    final Object? sanitizedBody = body != null ? _sanitizeData(body) : null;

    for (int i = 0; i <= retries; i++) {
      try {
        final uri = Uri.parse('$_baseUrl$endpoint');
        var response = await _send(method, uri, sanitizedBody);

        // Expired/missing JWT: renew it silently from the Firebase session and replay once.
        if (response.statusCode == 401 &&
            await SessionAuth.renewedAfterUnauthorized()) {
          response = await _send(method, uri, sanitizedBody);
        }

        if (response.statusCode >= 200 && response.statusCode < 300) {
          final decoded = jsonDecode(response.body);
          return decoded is Map<String, dynamic>
              ? decoded
              : {'success': true, 'data': decoded};
        } else {
          
          
          logger.e('⛔ [API ${response.statusCode}] $method $endpoint');
          logger.e('⛔ [SERVER BODY] ${response.body}');
          return {
            'success': false,
            'error': 'Status: ${response.statusCode}',
            'statusCode': response.statusCode,
            'body': response.body,
          };
        }
      } catch (e) {
        if (i == retries) {
          logger.e('⛔ ❌ API Error ($endpoint): $e');
          return {'success': false, 'error': e.toString()};
        }
        await Future.delayed(Duration(milliseconds: 500 * (i + 1)));
      }
    }
    return {'success': false, 'error': 'Max retries'};
  }

  Future<Map<String, dynamic>> createOrUpdateUser(
      Map<String, dynamic> userData) async {
    return await _request('POST', '/api/users', body: userData);
  }

  Future<Map<String, dynamic>?> getUser(String uid) async {
    final res = await _request('GET', '/api/users/$uid');
    return res['notFound'] == true ? null : res['user'];
  }

  Future<bool> updateUser(String uid, Map<String, dynamic> updates) async {
    final res = await _request('PATCH', '/api/users/$uid', body: updates);
    return res['success'] == true;
  }

  Future<bool> deleteUser(String uid) async {
    final res = await _request('DELETE', '/api/users/$uid');
    return res['success'] == true;
  }

  Future<Map<String, dynamic>?> getUserAccountStatus(String uid) async {
    final res = await _request('GET', '/api/users/$uid/status');
    return res['success'] != false ? res['status'] : null;
  }

  Future<List<Map<String, dynamic>>> getDriverPendingRequests(
      String driverId) async {
    final res =
        await _request('GET', '/api/drivers/$driverId/pending-requests');
    return res['success'] == true
        ? List<Map<String, dynamic>>.from(res['requests'] ?? [])
        : [];
  }

  /// [days] trims the window server-side (Baghdad days, today included); null = full history.
  Future<List<Map<String, dynamic>>> getUserTrips(String userId,
      {int limit = 50, int? days}) async {
    final res = await _request('GET',
        '/api/trips/history/$userId?limit=$limit${days != null ? '&days=$days' : ''}');
    return res['success'] == true
        ? List<Map<String, dynamic>>.from(res['trips'] ?? [])
        : [];
  }

  /// Driver earnings (today / last 7 days / this month, Baghdad time). Null when the call failed.
  Future<Map<String, dynamic>?> getDriverEarnings(String driverId) async {
    final res = await _request('GET', '/api/trips/earnings/$driverId');
    return res['success'] == true ? res : null;
  }

  Future<bool> updateDriverStatus(String driverId, bool isOnline,
      {double? lat, double? lng}) async {
    final res = await _request('POST', '/api/drivers/$driverId/status', body: {
      'isOnline': isOnline,
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
    });
    return res['success'] == true;
  }

  Future<bool> createTransaction(Map<String, dynamic> transactionData) async {
    final res =
        await _request('POST', '/api/transactions', body: transactionData);
    return res['success'] == true;
  }

  Future<List<Map<String, dynamic>>> getUserTransactions(String userId) async {
    final res = await _request('GET', '/api/transactions/$userId');
    return List<Map<String, dynamic>>.from(res['transactions'] ?? []);
  }

  Future<bool> submitRating(Map<String, dynamic> ratingData) async {
    final res = await _request('POST', '/api/ratings', body: ratingData);
    return res['success'] == true;
  }

  Future<Map<String, dynamic>> getUserRatings(String userId) async {
    return await _request('GET', '/api/ratings/$userId');
  }

  /// Rolling last-6-months star breakdown for a Captain — see
  /// GET /api/captain/ratings/breakdown/:driverId (server.js).
  Future<Map<String, dynamic>> getCaptainRatingsBreakdown(
      String driverId) async {
    return await _request(
        'GET', '/api/captain/ratings/breakdown/$driverId');
  }

  /// NEW: trip report from rider/driver/admin - POST /api/reports (server.js).
  Future<bool> submitReport({
    required String tripId,
    String? tripCode,
    required String userId,
    required String userType,
    required String reportText,
    String? category,
  }) async {
    final res = await _request('POST', '/api/reports', body: {
      'category': category,
      'tripId': tripId,
      'tripCode': tripCode,
      'userId': userId,
      'userType': userType,
      'reportText': reportText,
    });
    return res['success'] == true;
  }

  /// NEW: unified ratings for any user (driver/rider) - GET /api/ratings/unified/:userId
  Future<Map<String, dynamic>> getUnifiedRatings(String userId, {int months = 0}) async {
    final path = '/api/ratings/unified/$userId${months > 0 ? '?months=$months' : ''}';
    logger.w('[RatingService] -> GET $path'); // TRACE: if this never logger.ws, the screen is not calling the API
    final res = await _request('GET', path);
    logger.w('[RatingService] <- total=${res['total']} avg=${res['average']} keys=${res.keys.toList()}');
    return res;
  }

  Future<bool> sendNotification(Map<String, dynamic> notificationData) async {
    final res =
        await _request('POST', '/api/notifications', body: notificationData);
    return res['success'] == true;
  }

  Future<Map<String, dynamic>?> getAppSettings() async {
    try {
      final res = await _request('GET', '/api/settings');

      if (res.containsKey('baseFare') || res.containsKey('id')) {
        return res;
      }

      return _getDefaultSettings();
    } catch (e) {
      logger.w('⚠️ Settings fetch failed, using defaults');
      return _getDefaultSettings();
    }
  }

  Map<String, dynamic> _getDefaultSettings() {
    return {
      'id': 'pricing',
      'baseFare': 2000,
      'perKmRate': 400,
      'minimumFare': 2000,
      'maximumFare': 100000,
      'plusTripSurcharge': 500,
      'roundTripPercentage': 50,
      'additionalStopCost': 500,
      'waitingMinuteCost': 100,
      'driverDebtLimitIqD': 15000,
      'rushHourExtraFee': 1500,
      'urgentModeExtraFee': 2000,
      'adminCommissionPercentageBelow': 5,
      'adminCommissionPercentageAbove': 10,
      'commissionThresholdIqD': 5000,
      'adminCommissionMinIqD': 250,
      'adminCommissionMaxIqD': 2500,
      'autoRushEnabled': false,
      'autoRushThreshold': 5,
      'supportedGovernorates': ['البصرة'],
      'unsupportedGovernorates': [],
      'governorateRates': {},
      'isActive': true,
      'maxCancellationsBeforeBan': 3,
      'banDurationHours': 5,
    };
  }

  Future<bool> updateAppSettings(Map<String, dynamic> settings) async {
    final res = await _request('PUT', '/api/settings', body: settings);
    return res['success'] == true;
  }

  Future<bool> saveToCollection(
      String collection, Map<String, dynamic> data) async {
    final res =
        await _request('POST', '/api/collections/$collection', body: data);
    return res['success'] == true;
  }

  Future<Map<String, dynamic>> redeemVoucher(String code, String userId) async {
    try {
      final uri = Uri.parse('$_baseUrl/api/vouchers/redeem');
      final headers = await SessionAuth.headers();

      final response = await sharedHttp
          .post(
            uri,
            headers: headers,
            body: jsonEncode(
                {'code': code.toUpperCase().trim(), 'userId': userId}),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        return decoded is Map<String, dynamic> ? decoded : {'data': decoded};
      } else if (response.statusCode == 404) {
        return {'success': false, 'error': 'الكود غير صالح أو مستخدم مسبقاً'};
      } else {
        final error = jsonDecode(response.body)['error'] ?? 'خطأ في الخادم';
        return {'success': false, 'error': error};
      }
    } catch (e) {
      logger.e('❌ Voucher redeem error: $e');
      return {'success': false, 'error': 'فشل الاتصال بالخادم'};
    }
  }

  Future<Map<String, dynamic>> validateDiscountCode(
      String code, double tripAmount, String userId) async {
    return await _request('POST', '/api/discount-codes/validate', body: {
      'code': code,
      'tripAmount': tripAmount,
      'userId': userId,
    });
  }

  Future<Map<String, dynamic>> applyDiscountCode({
    required String code,
    required String userId,
    required String tripId,
    required double discountAmount,
  }) async {
    return await _request('POST', '/api/discount-codes/apply', body: {
      'code': code,
      'userId': userId,
      'tripId': tripId,
      'discountAmount': discountAmount,
    });
  }

  Future<Map<String, dynamic>> request(
    String method,
    String endpoint, {
    Map<String, dynamic>? body,
  }) async {
    return await _request(method, endpoint, body: body);
  }

  Object? _convertTimestamps(Object? value) {
    if (value is Map) {
      return value.map((k, v) => MapEntry(k, _convertTimestamps(v)));
    } else if (value is List) {
      return value.map(_convertTimestamps).toList();
    } else if (value.runtimeType.toString() == 'Timestamp') {
      return value.toString().contains('seconds=')
          ? DateTime.fromMillisecondsSinceEpoch(
                  (value as dynamic).millisecondsSinceEpoch)
              .toIso8601String()
          : value.toString();
    }
    return value;
  }

  @override
  void onClose() {
    _healthTimer?.cancel();
    super.onClose();
  }
}
