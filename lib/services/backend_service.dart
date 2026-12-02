import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:basra_taksi/services/backend_adapter.dart';
import 'package:basra_taksi/services/auth/secure_session_service.dart';
import 'package:basra_taksi/services/auth/session_auth.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;
import 'package:basra_taksi/services/shared_http_client.dart';
import '../config/backend_config.dart';
import '../main.dart';
import '../routes/app_routes.dart';
import 'package:basra_taksi/utils/safe_log.dart';

class BackendService {
  static final BackendService _instance = BackendService._();
  factory BackendService() => _instance;
  BackendService._();

  
  static bool _isHandling401 = false;

  
  
  
  static Future<void> _handleUnauthorized() async {
    if (_isHandling401) return;
    _isHandling401 = true;
    try {
      await SecureSessionService.clearAll();
      await GetStorage().erase();
    } catch (err) { logSwallowed('backend_service._handleUnauthorized', err); }
    _isHandling401 = false;

    if (Get.context != null) {
      Get.offAllNamed(AppRoutes.USER_TYPE_SELECTION);
      Get.snackbar(
        'انتهت الجلسة',
        'يرجى تسجيل الدخول مرة أخرى',
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 4),
      );
    }
  }

  
  
  static void _guard(http.Response response) {
    if (response.statusCode == 401) throw const _UnauthorizedException();
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'x-api-key': BackendConfig.apiSecret.toString().trim(),
      };

  Future<Map<String, String>> get _authHeaders => SessionAuth.headers();

  Future<bool> updateFcmToken(String fcmToken) async {
    return await _retry(() async {
      final headers = await _authHeaders;
      final response = await sharedHttp
          .patch(
            Uri.parse('${BackendConfig.backendUrl}/api/auth/fcm'),
            headers: headers,
            body: jsonEncode({'fcmToken': fcmToken}),
          )
          .timeout(const Duration(seconds: 8));
      return response.statusCode == 200;
    }, fallback: false);
  }

  Future<bool> checkHealth() async {
    try {
      final response = await sharedHttp
          .get(Uri.parse('${BackendConfig.backendUrl}/health'),
              headers: _headers)
          .timeout(const Duration(seconds: 3));
      return response.statusCode == 200;
    } catch (e) {
      logger.e('❌ Server Health Check Failed: $e');
      return false;
    }
  }

  /// Like [getUser] but tells a definitive 404 apart from a failure (network, 401, 5xx).
  /// Callers must never treat [UserLookupStatus.unavailable] as "account does not exist":
  /// re-creating the account over a failed lookup is what used to wipe real profiles.
  /// It also never triggers the session-wipe of [_handleUnauthorized].
  Future<UserLookup> lookupUser(String uid) async {
    try {
      return await _withSilentRenewal(() async {
        final response = await sharedHttp
            .get(
              Uri.parse('${BackendConfig.backendUrl}/api/users/$uid'),
              headers: await _authHeaders,
            )
            .timeout(const Duration(seconds: 10));
        _guard(response);
        if (response.statusCode == 404) {
          return const UserLookup(UserLookupStatus.notFound);
        }
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body)['user'];
          if (data is Map) {
            return UserLookup(
              UserLookupStatus.found,
              _process(Map<String, dynamic>.from(data)) as Map<String, dynamic>,
            );
          }
        }
        return const UserLookup(UserLookupStatus.unavailable);
      });
    } catch (e) {
      logger.w('lookupUser failed: $e');
      return const UserLookup(UserLookupStatus.unavailable);
    }
  }

  Future<Map<String, dynamic>?> getUser(String uid) async {
    return await _retry(() async {
      final response = await sharedHttp.get(
        Uri.parse('${BackendConfig.backendUrl}/api/users/$uid'),
        headers: await _authHeaders,
      );
      _guard(response);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body)['user'];
        return _process(data) as Map<String, dynamic>?;
      }
      return null;
    });
  }

  Future<bool> saveUser(Map<String, dynamic> data) async {
    final uid = data['uid'] ?? data['id'];
    if (uid == null) throw Exception('uid مطلوب');
    return await _retry(() async {
      data['id'] = uid;
      final clean = _clean(data);
      final response = await sharedHttp
          .post(
            Uri.parse('${BackendConfig.backendUrl}/api/users'),
            headers: await _authHeaders,
            body: jsonEncode(clean),
          )
          .timeout(const Duration(seconds: 10));
      _guard(response);
      return response.statusCode >= 200 && response.statusCode < 300;
    }, fallback: false);
  }

  Future<bool> updateUser(String uid, Map<String, dynamic> updates) async {
    return await _retry(() async {
      final clean = _clean(updates);
      final response = await sharedHttp
          .patch(
            Uri.parse('${BackendConfig.backendUrl}/api/users/$uid'),
            headers: await _authHeaders,
            body: jsonEncode(clean),
          )
          .timeout(const Duration(seconds: 8));
      _guard(response);
      return response.statusCode == 200;
    }, fallback: false);
  }

  Future<bool> updateUserLocation(String uid, double lat, double lng) async {
    return await updateUser(uid, {
      'lastLocation': {'lat': lat, 'lng': lng},
      'lastSeen': DateTime.now().toIso8601String(),
    });
  }

  Future<Map<String, dynamic>?> getTrip(String tripId) async {
    return await getDocument('trips', tripId);
  }

  Future<Map<String, dynamic>> createTrip(Map<String, dynamic> data) async {
    return await _retry(() async {
      final clean = _clean(data);
      final response = await sharedHttp
          .post(
            Uri.parse('${BackendConfig.backendUrl}/api/trips'),
            headers: await _authHeaders,
            body: jsonEncode(clean),
          )
          .timeout(const Duration(seconds: 10));
      _guard(response);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return jsonDecode(response.body);
      }
      return {'success': false, 'error': 'Server error ${response.statusCode}'};
    }, fallback: {'success': false, 'error': 'Connection failed'});
  }


  Future<Map<String, dynamic>?> getDocument(
      String collection, String docId) async {
    if (collection == 'users') return await getUser(docId);
    return await _retry(() async {
      final response = await sharedHttp.get(
        Uri.parse(
            '${BackendConfig.backendUrl}/api/collections/$collection/$docId'),
        headers: await _authHeaders,
      );
      _guard(response);
      if (response.statusCode == 200) {
        final doc = jsonDecode(response.body)['document'];
        return _process(doc) as Map<String, dynamic>?;
      }
      return null;
    });
  }

  Future<List<Map<String, dynamic>>> getCollection(String collection) async {
    return await _retry(() async {
      final response = await sharedHttp.get(
        Uri.parse('${BackendConfig.backendUrl}/api/collections/$collection'),
        headers: await _authHeaders,
      );
      _guard(response);
      if (response.statusCode == 200) {
        final List docs = jsonDecode(response.body)['documents'] ?? [];
        return docs.map((d) => _process(d) as Map<String, dynamic>).toList();
      }
      return [];
    }, fallback: []);
  }

  Future<bool> updateDocument(
      String collection, String docId, Map<String, dynamic> updates) async {
    if (collection == 'users') return await updateUser(docId, updates);

    try {
      final clean = _clean(updates);
      final response = await sharedHttp
          .patch(
            Uri.parse(
                '${BackendConfig.backendUrl}/api/collections/$collection/$docId'),
            headers: await _authHeaders,
            body: jsonEncode(clean),
          )
          .timeout(const Duration(seconds: 8));

      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (e) {
      logger.e('❌ خطأ updateDocument: $e');
      return false;
    }
  }

  Future<bool> saveToCollection(String coll, Map<String, dynamic> data) async {
    return await _retry(() async {
      final cleanData = _clean(data);
      final response = await sharedHttp.post(
        Uri.parse('${BackendConfig.backendUrl}/api/collections/$coll'),
        headers: await _authHeaders,
        body: jsonEncode(cleanData),
      );
      _guard(response);
      return response.statusCode >= 200 && response.statusCode < 300;
    }, fallback: false);
  }

  Future<bool> saveTrip(Map<String, dynamic> data) =>
      saveToCollection('trips', data);
  Future<bool> saveTransaction(Map<String, dynamic> data) =>
      saveToCollection('transactions', data);
  Future<bool> saveRating(Map<String, dynamic> data) =>
      saveToCollection('ratings', data);
  Future<bool> saveNotification(Map<String, dynamic> data) =>
      saveToCollection('notifications', data);
  Future<bool> saveSettings(Map<String, dynamic> data) =>
      saveToCollection('app_settings', data);

  dynamic _process(dynamic data) {
    if (data is Map<String, dynamic>) {
      final processed = <String, dynamic>{};
      data.forEach((k, v) {
        if (v is String &&
            (k.toLowerCase().contains('date') ||
                k.toLowerCase().contains('at'))) {
          processed[k] = Timestamp.tryParse(v) ?? v;
        } else {
          processed[k] = _process(v);
        }
      });
      return processed;
    } else if (data is List) {
      return data.map((i) => _process(i)).toList();
    }
    return data;
  }

  Map<String, dynamic> _clean(Map<String, dynamic> data) {
    final result = <String, dynamic>{};
    data.forEach((k, v) {
      if (v == null) return;
      if (v is DateTime) {
        result[k] = v.toUtc().toIso8601String();
      } else if (v is Timestamp) {
        result[k] = v.toDate().toUtc().toIso8601String();
      } else if (v is Map) {
        result[k] = _clean(Map<String, dynamic>.from(v));
      } else if (v is List) {
        result[k] = v
            .map((i) => i is Map ? _clean(Map<String, dynamic>.from(i)) : i)
            .toList();
      } else if (v is FieldValue) {
        result[k] = v.value;
      } else {
        result[k] = v;
      }
    });
    return result;
  }

  Future<bool> deleteUser(String uid) async {
    try {
      final response = await sharedHttp.delete(
        Uri.parse('${BackendConfig.backendUrl}/api/users/$uid'),
        headers: await SessionAuth.headers(json: false),
      ).timeout(const Duration(seconds: 5));

      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (e) {
      logger.e('❌ فشل الحذف: $e');
      return false;
    }
  }

  /// Account self-deletion. Needs a FRESH Firebase ID token: the server only accepts this
  /// destructive action after a recent sign-in (auth_time).
  Future<({int status, bool reauthRequired})> deleteAccount(String uid, String idToken) async {
    try {
      final response = await sharedHttp.delete(
        Uri.parse('${BackendConfig.backendUrl}/api/users/$uid'),
        headers: {
          'x-api-key': BackendConfig.apiSecret.toString().trim(),
          'Authorization': 'Bearer $idToken',
        },
      ).timeout(const Duration(seconds: 20));

      var reauthRequired = false;
      if (response.statusCode == 401) {
        try {
          reauthRequired = jsonDecode(response.body)['code'] == 'REAUTH_REQUIRED';
        } catch (err) { logSwallowed('backend_service.deleteAccount', err); }
      }
      return (status: response.statusCode, reauthRequired: reauthRequired);
    } catch (e) {
      logger.e('Account deletion request failed: $e');
      return (status: 0, reauthRequired: false);
    }
  }

  /// Runs [fn]; on a 401 it renews the JWT silently and replays [fn] once. The session is only
  /// declared lost when the renewal itself proves it (no Firebase user / identity refused).
  Future<T> _withSilentRenewal<T>(Future<T> Function() fn) async {
    try {
      return await fn();
    } on _UnauthorizedException {
      final outcome = await SessionAuth.ensureSession(force: true);
      if (outcome == SessionRenewal.renewed) {
        try {
          return await fn();
        } on _UnauthorizedException {
          // The identity was just proven (fresh JWT). A 401 on this one request must never wipe the
          // session: it would kick the driver to login when a trip card fetches rider data.
          throw const _UnauthorizedException(sessionLost: false);
        }
      }
      if (outcome.sessionLost) rethrow;
      throw const _UnauthorizedException(sessionLost: false);
    }
  }

  Future<T> _retry<T>(Future<T> Function() fn, {T? fallback}) async {
    try {
      return await _withSilentRenewal(fn);
    } on _UnauthorizedException catch (e) {
      if (e.sessionLost) unawaited(_handleUnauthorized());
      if (fallback != null) return fallback;
      
      return _emptyFor<T>(fallback);
    } on SocketException catch (e) {
      logger.e(
          '🚨 Connection Refused: تأكد أن السيرفر يعمل والبورت 3000 مفتوح. الخطأ: $e');
      if (fallback != null) return fallback;
      rethrow;
    } catch (e) {
      logger.e('❌ Backend Error: $e');
      if (fallback != null) return fallback;
      rethrow;
    }
  }

  T _emptyFor<T>(T? fallback) {
    if (fallback != null) return fallback;
    
    if (T == bool) return false as T;
    if (T == String) return '' as T;
    return null as T;
  }

  Future<List<Map<String, dynamic>>> queryCollection(String collection,
      {Map<String, dynamic>? filters, int? limit}) async {
    return await _retry(() async {
      final response = await sharedHttp.post(
        Uri.parse(
            '${BackendConfig.backendUrl}/api/collections/$collection/query'),
        headers: await _authHeaders,
        body: jsonEncode({'filters': filters, 'limit': limit}),
      );
      _guard(response);
      if (response.statusCode == 200) {
        final List docs = jsonDecode(response.body)['documents'] ?? [];
        return docs.map((d) => _process(d) as Map<String, dynamic>).toList();
      }
      return [];
    }, fallback: []);
  }

  Future<bool> deleteDocument(String collection, String docId) async {
    if (collection == 'users') return await deleteUser(docId);

    try {
      final response = await sharedHttp.delete(
        Uri.parse(
            '${BackendConfig.backendUrl}/api/collections/$collection/$docId'),
        headers: await SessionAuth.headers(json: false),
      ).timeout(const Duration(seconds: 5));

      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (e) {
      logger.e('❌ خطأ deleteDocument: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>?> activateRushMode(String tripId) async {
    return await _retry(() async {
      final response = await sharedHttp
          .post(
            Uri.parse('${BackendConfig.backendUrl}/api/trips/activate-rush'),
            headers: await _authHeaders,
            body: jsonEncode({'tripId': tripId}),
          )
          .timeout(const Duration(seconds: 8));
      _guard(response);
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      throw Exception('Failed to activate rush mode: ${response.statusCode}');
    });
  }

  Future<Map<String, dynamic>?> updateTripDestination({
    required String tripId,
    required Map<String, dynamic> newDestination,
    List<Map<String, dynamic>>? additionalStops,
    double? estimatedFare,
    double? estimatedDistance,
    int? estimatedDuration,
    int? newWaitingTime,
    double? mainDistanceKm,
  }) async {
    return await _retry(() async {
      final response = await sharedHttp
          .post(
            Uri.parse(
                '${BackendConfig.backendUrl}/api/trips/update-destination'),
            headers: await _authHeaders,
            body: jsonEncode({
              'tripId': tripId,
              'newDestination': newDestination,
              'additionalStops': additionalStops,
              'estimatedFare': estimatedFare,
              'estimatedDistance': estimatedDistance,
              'estimatedDuration': estimatedDuration,
              if (mainDistanceKm != null) 'mainDistanceKm': mainDistanceKm,
              if (newWaitingTime != null) 'newWaitingTime': newWaitingTime,
            }),
          )
          .timeout(const Duration(seconds: 8));
      _guard(response);
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      throw Exception('Failed to update destination: ${response.statusCode}');
    });
  }

  /// Live-tracking link for the rider's own trip (the server creates or reuses an unguessable token).
  /// Returns null on any failure so callers can fall back to the screenshot share.
  Future<String?> createTripShareLink(String tripId) async {
    try {
      final response = await sharedHttp
          .post(
            Uri.parse('${BackendConfig.backendUrl}/api/trips/$tripId/share'),
            headers: await _authHeaders,
          )
          .timeout(const Duration(seconds: 8));
      _guard(response);
      if (response.statusCode == 200) {
        final url = jsonDecode(response.body)['url'];
        if (url is String && url.startsWith('https://')) return url;
      }
    } catch (e) {
      logSwallowed('backend_service.createTripShareLink', e);
    }
    return null;
  }

  Future<Map<String, dynamic>?> approveDriverChanges({
    required String tripId,
    required bool approved,
  }) async {
    return await _retry(() async {
      final response = await sharedHttp
          .post(
            Uri.parse(
                '${BackendConfig.backendUrl}/api/trips/driver-approve-changes'),
            headers: await _authHeaders,
            body: jsonEncode({
              'tripId': tripId,
              'approved': approved,
            }),
          )
          .timeout(const Duration(seconds: 8));
      _guard(response);
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      throw Exception('Failed to process approval: ${response.statusCode}');
    });
  }
}


enum UserLookupStatus { found, notFound, unavailable }

class UserLookup {
  final UserLookupStatus status;
  final Map<String, dynamic>? data;

  const UserLookup(this.status, [this.data]);
}

class _UnauthorizedException implements Exception {
  /// False when renewal failed for a transient reason: the account must stay signed in.
  final bool sessionLost;

  const _UnauthorizedException({this.sessionLost = true});
}





























































































































































































 























































































































































































































































































