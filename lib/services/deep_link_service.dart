import 'dart:async';
import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:latlong2/latlong.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/services/location_service.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/utils/safe_log.dart';

class DeepLinkService extends GetxService {
  static DeepLinkService get to => Get.find();

  static void saveToStorageStatic(Uri uri) {
    try {
      final storage = GetStorage();
      LatLng? location;
      String source = 'Link';

      final host = uri.host;
      final isGoogleMaps = host.contains('google.com') ||
          host.contains('maps.google') ||
          host.contains('goo.gl') ||
          host.contains('maps.app.goo.gl');

      if (isGoogleMaps) {
        if (uri.queryParameters.containsKey('q')) {
          location = _parseCoords(uri.queryParameters['q']!);
        } else if (uri.queryParameters.containsKey('ll')) {
          location = _parseCoords(uri.queryParameters['ll']!);
        } else if (uri.path.contains('@')) {
          final coords = uri.path.split('@').last.split(',');
          if (coords.length >= 2) {
            location = LatLng(double.parse(coords[0]), double.parse(coords[1]));
          }
        }
        source = 'Google Maps';
      } else if (uri.scheme == 'geo') {
        final coords = uri.path.split(',');
        if (coords.length >= 2) {
          location = LatLng(double.parse(coords[0]), double.parse(coords[1]));
          source = 'Geo Link';
        }
      } else if (uri.scheme == 'taksi' || host.contains('taksi-elbasra.app')) {
        final lat = uri.queryParameters['lat'];
        final lng = uri.queryParameters['lng'];
        if (lat != null && lng != null) {
          location = LatLng(double.parse(lat), double.parse(lng));
          source = 'App Link';
        }
      }

      if (location != null) {
        storage.write('pending_destination', {
          'lat': location.latitude,
          'lng': location.longitude,
          'source': source,
          'timestamp': DateTime.now().millisecondsSinceEpoch,
        });
      }
    } catch (err) { logSwallowed('deep_link_service.saveToStorageStatic', err); }
  }

  static LatLng? _parseCoords(String text) {
    try {
      final cleaned = text.replaceAll(' ', '').replaceAll('+', '');
      final parts = cleaned.split(',');
      if (parts.length >= 2) {
        return LatLng(double.parse(parts[0]), double.parse(parts[1]));
      }
    } catch (err) { logSwallowed('deep_link_service._parseCoords', err); }
    return null;
  }

  final _appLinks = AppLinks();
  StreamSubscription? _linkSubscription;
  final GetStorage _storage = GetStorage();

  LatLng? _pendingLocation;
  String? _pendingSource;

  // 🛡️ app_links replays the cold-start URI as the FIRST event on
  // uriLinkStream (in addition to getInitialLink()). Without this guard,
  // that replay fires _handleDeepLink → _openLocationInApp → its own
  // Get.offAllNamed(RIDER_HOME) call *while SplashView is independently
  // deciding its own route*, racing the Navigator and leaving it stuck
  // (matches the reported socket-reconnect-loop-then-frozen-splash symptom).
  Uri? _initialUriToSkip;

  @override
  void onInit() {
    super.onInit();
    // 🛡️ Never let deep-link bootstrapping block or crash service
    // registration — DeepLinkService is put() early in main(), before
    // AppBindings has registered AuthController and friends. Any failure
    // here must stay contained so the rest of the boot sequence (and the
    // Future returned to main()) is never blocked.
    try {
      _initDeepLinks();
    } catch (e) {
      logger.w('⚠️ [DeepLinkService] فشل تهيئة الروابط العميقة: $e');
    }
  }

  void _initDeepLinks() {
    // Fire-and-forget: _checkInitialLink is async but intentionally not
    // awaited here so onInit() (and therefore Get.put()) returns
    // immediately and never stalls app boot / main().
    _checkInitialLink();
    _listenToLinks();
  }

  Future<void> _checkInitialLink() async {
    try {
      final uri = await _appLinks.getInitialLink();
      if (uri != null) {
        logger.i('🔗 Initial link detected (cold start): $uri');
        _initialUriToSkip = uri;
        _saveInitialLinkToStorage(uri);
      }
    } catch (e) {
      logger.w('❌ خطأ في قراءة الرابط الأولي: $e');
    }
  }

  void _saveInitialLinkToStorage(Uri uri) {
    try {
      LatLng? location;
      String source = 'Link';

      if (_isGoogleMapsLink(uri)) {
        location = _extractGoogleMapsLocation(uri);
        source = 'Google Maps';
      } else if (_isGeoLink(uri)) {
        final coords = uri.path.split(',');
        if (coords.length >= 2) {
          location = LatLng(double.parse(coords[0]), double.parse(coords[1]));
          source = 'Geo Link';
        }
      } else if (_isAppLink(uri)) {
        final lat = uri.queryParameters['lat'];
        final lng = uri.queryParameters['lng'];
        if (lat != null && lng != null) {
          location = LatLng(double.parse(lat), double.parse(lng));
          source = 'App Link';
        }
      }

      if (location != null) {
        _storage.write('pending_destination', {
          'lat': location.latitude,
          'lng': location.longitude,
          'source': source,
          'timestamp': DateTime.now().millisecondsSinceEpoch,
        });
        logger.i('💾 Cold start deep link saved: $location from $source');
      } else {
        logger.w('⚠️ Could not extract location from initial link: $uri');
      }
    } catch (e) {
      logger.w('❌ خطأ في حفظ الرابط الأولي: $e');
    }
  }

  LatLng? _extractGoogleMapsLocation(Uri uri) {
    try {
      if (uri.queryParameters.containsKey('q')) {
        return _parseCoordinates(uri.queryParameters['q']!);
      } else if (uri.queryParameters.containsKey('ll')) {
        return _parseCoordinates(uri.queryParameters['ll']!);
      } else if (uri.path.contains('@')) {
        final coords = uri.path.split('@').last.split(',');
        if (coords.length >= 2) {
          return LatLng(double.parse(coords[0]), double.parse(coords[1]));
        }
      } else if (uri.query.isNotEmpty) {
        final parts = uri.query.split('=');
        if (parts.length > 1 && parts[0] == 'q') {
          return _parseCoordinates(parts[1]);
        }
      }
    } catch (err) { logSwallowed('deep_link_service._extractGoogleMapsLocation', err); }
    return null;
  }

  void _listenToLinks() {
    _linkSubscription = _appLinks.uriLinkStream.listen(
      (uri) {
        logger.i('🔗 New link received: $uri');
        _handleDeepLink(uri);
      },
      onError: (e) {
        logger.w('❌ خطأ في Deep Link: $e');
      },
    );
  }

  void _handleDeepLink(Uri uri) {
    // Cold-start replay guard — see _initialUriToSkip above. Only the very
    // first stream event can be the replay, so we clear it immediately
    // regardless of match to never suppress a real subsequent link.
    final skipReplay = _initialUriToSkip != null;
    final isReplay = skipReplay && uri.toString() == _initialUriToSkip.toString();
    _initialUriToSkip = null;
    if (isReplay) {
      logger.i('🔗 تجاهل تكرار رابط بدء التشغيل البارد (يُعالج بالفعل عبر التخزين): $uri');
      return;
    }

    logger.i('📎 Processing Deep Link: $uri');

    final lastLink = _storage.read('last_processed_link');
    final now = DateTime.now().millisecondsSinceEpoch;

    if (lastLink == uri.toString()) {
      final lastTime = _storage.read('last_link_time') ?? 0;
      if (now - lastTime < 2000) {
        logger.w('⚠️ تجاهل الرابط المكرر');
        return;
      }
    }

    _storage.write('last_processed_link', uri.toString());
    _storage.write('last_link_time', now);

    if (_isGoogleMapsLink(uri)) {
      _handleGoogleMapsLink(uri);
    } else if (_isGeoLink(uri)) {
      _handleGeoLink(uri);
    } else if (_isAppLink(uri)) {
      _handleAppLink(uri);
    } else {
      logger.w('⚠️ رابط غير مدعوم: $uri');
      Get.snackbar(
        'رابط غير مدعوم',
        'هذا الرابط لا يمكن فتحه في التطبيق',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  bool _isGoogleMapsLink(Uri uri) {
    return uri.host.contains('google.com') ||
        uri.host.contains('maps.google') ||
        uri.host.contains('goo.gl') ||
        uri.host.contains('maps.app.goo.gl');
  }

  bool _isGeoLink(Uri uri) {
    return uri.scheme == 'geo';
  }

  bool _isAppLink(Uri uri) {
    return uri.scheme == 'taksi' || uri.host.contains('taksi-elbasra.app');
  }

  void _handleGoogleMapsLink(Uri uri) {
    try {
      LatLng? location;

      if (uri.queryParameters.containsKey('q')) {
        final q = uri.queryParameters['q']!;
        location = _parseCoordinates(q);
      } else if (uri.queryParameters.containsKey('ll')) {
        final ll = uri.queryParameters['ll']!;
        location = _parseCoordinates(ll);
      } else if (uri.path.contains('@')) {
        final coords = uri.path.split('@').last.split(',');
        if (coords.length >= 2) {
          location = LatLng(
            double.parse(coords[0]),
            double.parse(coords[1]),
          );
        }
      } else if (uri.query.isNotEmpty) {
        final parts = uri.query.split('=');
        if (parts.length > 1 && parts[0] == 'q') {
          location = _parseCoordinates(parts[1]);
        }
      }

      if (location != null) {
        _openLocationInApp(location, 'Google Maps');
      } else {
        Get.snackbar(
          'خطأ',
          'لا يمكن قراءة الموقع من الرابط',
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      logger.w('❌ خطأ في معالجة رابط Google Maps: $e');
      Get.snackbar(
        'خطأ',
        'رابط غير صحيح',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  void _handleGeoLink(Uri uri) {
    try {
      final coords = uri.path.split(',');
      if (coords.length >= 2) {
        final location = LatLng(
          double.parse(coords[0]),
          double.parse(coords[1]),
        );
        _openLocationInApp(location, 'Geo Link');
      }
    } catch (e) {
      logger.w('❌ خطأ في معالجة Geo Link: $e');
    }
  }

  void _handleAppLink(Uri uri) {
    try {
      if (uri.path.contains('location') || uri.host == 'location') {
        final lat = uri.queryParameters['lat'];
        final lng = uri.queryParameters['lng'];

        if (lat != null && lng != null) {
          final location = LatLng(
            double.parse(lat),
            double.parse(lng),
          );
          _openLocationInApp(location, 'App Link');
        }
      }
    } catch (e) {
      logger.w('❌ خطأ في معالجة App Link: $e');
    }
  }

  LatLng? _parseCoordinates(String text) {
    try {
      final cleaned = text
          .replaceAll(' ', '')
          .replaceAll('+', '')
          .replaceAll('(', '')
          .replaceAll(')', '');
      final parts = cleaned.split(',');

      if (parts.length >= 2) {
        return LatLng(
          double.parse(parts[0]),
          double.parse(parts[1]),
        );
      }
    } catch (e) {
      logger.w('❌ خطأ في parse coordinates: $e');
    }
    return null;
  }

  void _openLocationInApp(LatLng location, String source) {
    logger.i(
        '✅ Opening location from $source: ${location.latitude}, ${location.longitude}');

    // Always persist first — this is the safe fallback in all cases.
    _storage.write('pending_destination', {
      'lat': location.latitude,
      'lng': location.longitude,
      'source': source,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
    _pendingLocation = location;
    _pendingSource = source;

    // Guard: AuthController may not be registered yet during a cold-start
    // deep-link race condition. The data is already saved above; the home
    // screen calls applyPendingLocationIfExists() after everything loads.
    if (!Get.isRegistered<AuthController>()) {
      logger.w('⚠️ AuthController not ready — deep link deferred to storage');
      return;
    }

    try {
      final authController = Get.find<AuthController>();

      authController.loadLoginState().then((_) {
        final userId = authController.currentUser.value?.id;
        final hasUser = authController.currentUser.value != null;
        final userType = authController.currentUser.value?.userType;

        logger.i(
            '🔐 User check AFTER reload: userId=$userId, hasUser=$hasUser, userType=$userType');

        if (userId == null || userId.isEmpty || !hasUser) {
          logger.i('🔐 User not logged in (userId=$userId, hasUser=$hasUser)');
          WidgetsBinding.instance.addPostFrameCallback(
              (_) => Get.offAllNamed(AppRoutes.USER_TYPE_SELECTION));
          return;
        }

        if (userType == UserType.driver) {
          logger.w('⚠️ Deep Link blocked: User is a DRIVER, not RIDER');
          _clearPendingLocation();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _showDriverBlockedDialog(authController);
          });
          return;
        }

        var savedType = _storage.read('selected_rider_type');
        if (savedType == null || savedType.isEmpty) {
          savedType = 'regularTaxi';
          _storage.write('selected_rider_type', savedType);
          authController.updateUserRiderType(savedType);
          logger.i('🚕 Auto-selected first service type: $savedType');
        }

        logger.i(
            '🎯 User is RIDER and logged in (userId=$userId), navigating to home');
        WidgetsBinding.instance.addPostFrameCallback(
            (_) => _navigateToHomeWithLocation(location, source, savedType));
      });
    } catch (e) {
      logger.w('❌ خطأ في معالجة Deep Link: $e');
    }
  }

  void _navigateToHomeWithLocation(
      LatLng location, String source, String typeString) {
    RiderType riderType;
    try {
      riderType = RiderType.values.firstWhere(
        (e) => e.name == typeString,
        orElse: () => RiderType.regularTaxi,
      );
    } catch (_) {
      riderType = RiderType.regularTaxi;
    }

    if (Get.currentRoute != AppRoutes.RIDER_HOME) {
      Get.offAllNamed(
        AppRoutes.RIDER_HOME,
        arguments: {'type': riderType, 'fromDeepLink': true},
      );
      // Wait for RIDER_HOME to finish building + MapController to register,
      // then apply the location.  Uses a poll so we don't hardcode a delay.
      _waitForMapThenApply(location, source);
      return;
    }

    // Already on home screen — apply immediately.
    _applyLocationToMap(location, source);
  }

  void _waitForMapThenApply(LatLng location, String source) {
    int attempts = 0;
    const maxAttempts = 20; // 20 × 300 ms = 6 s
    void poll(Duration _) {
      attempts++;
      if (Get.isRegistered<MyMapController>()) {
        _applyLocationToMap(location, source);
        return;
      }
      if (attempts < maxAttempts) {
        Future.delayed(const Duration(milliseconds: 300), () => poll(Duration.zero));
      } else {
        logger.w('⚠️ Deep link: MapController not ready after $maxAttempts attempts');
      }
    }
    WidgetsBinding.instance.addPostFrameCallback(poll);
  }

  Future<void> _applyLocationToMap(LatLng location, String source) async {
    if (!Get.isRegistered<MyMapController>()) {
      logger.w('⚠️ MapController not ready yet');
      return;
    }

    try {
      final mapController = Get.find<MyMapController>();

      // 🛡️ Root cause of the cold-start "stuck ordering" bug: GPS cold
      // fixes can legitimately take up to ~30s (see LocationService's own
      // timeLimit), but this used to only wait 5s before giving up on the
      // pickup point AND silently dropping the destination too — leaving
      // the user with a destination pin but no way to ever confirm a
      // pickup, so the booking sheet never fully appears.
      //
      // Fix: actively kick off a fresh location fetch instead of passively
      // hoping some other flow resolves it, wait long enough to cover a
      // realistic cold GPS fix, and — critically — always apply the
      // destination regardless of whether pickup resolved in time. If
      // pickup is still missing we keep listening in the background and
      // apply it automatically the moment it becomes available.
      LatLng? currentLocation = mapController.currentLocation.value;

      if (currentLocation == null && Get.isRegistered<LocationService>()) {
        // ⚡ Await the active fetch directly instead of passively polling
        // mapController.currentLocation on a 500ms tick — the poll was
        // strictly slower than just awaiting the same future it depends on.
        currentLocation = await LocationService.to
            .getCurrentLocation()
            .timeout(const Duration(seconds: 3), onTimeout: () => null);
        if (currentLocation != null) {
          mapController.currentLocation.value ??= currentLocation;
        }
      }

      currentLocation ??= mapController.currentLocation.value;

      // Always persist/apply the destination — never lose it just because
      // GPS is slow. This matches what the pin already looks like on the
      // map for the person waiting.
      mapController.selectedLocation.value = location;
      mapController.isDestinationConfirmed.value = true;

      if (currentLocation == null) {
        logger.w(
            '⚠️ Current location not available after 3s — destination applied, pickup will auto-fill once GPS resolves');
        // Keep the destination but don't give up on pickup entirely: listen
        // for the first real GPS fix and apply it automatically so the
        // user doesn't have to manually retry the deep link.
        late final Worker pickupWorker;
        pickupWorker = ever<LatLng?>(mapController.currentLocation, (loc) {
          if (loc == null || mapController.isPickupConfirmed.value) return;
          _applyPickupOnly(mapController, loc, source);
          pickupWorker.dispose();
        });
        return;
      }

      await _applyPickupOnly(mapController, currentLocation, source);

      logger.i('✅✅✅ Deep Link Location Applied Successfully!');
      logger.i('  Pickup confirmed: ${mapController.isPickupConfirmed.value}');
      logger.i(
          '  Destination confirmed: ${mapController.isDestinationConfirmed.value}');
    } catch (e) {
      logger.e('❌ خطأ في تطبيق الموقع من Deep Link: $e');
    }
  }

  /// Resolves and confirms the pickup side once a current-location fix is
  /// available, independent of whether that happened immediately or after
  /// GPS caught up in the background.
  Future<void> _applyPickupOnly(
      MyMapController mapController, LatLng currentLocation, String source) async {
    try {
      mapController.pickupLocation.value = currentLocation;
      mapController.isPickupConfirmed.value = true;
      final pickupAddress =
          await LocationService.to.getAddressFromLocation(currentLocation);
      mapController.pickupAddress.value = pickupAddress;

      final destination = mapController.selectedLocation.value;
      if (destination != null) {
        final destAddress =
            await LocationService.to.getAddressFromLocation(destination);
        mapController.selectedAddress.value = destAddress;

        await mapController.confirmPickupLocation(currentLocation, pickupAddress);
        await mapController.confirmDestinationLocation(destination, destAddress);

        mapController.currentStep.value = 'none';
        if (!mapController.actionHistory.contains('destination_confirmed')) {
          mapController.actionHistory.add('destination_confirmed');
        }

        await Future.delayed(const Duration(milliseconds: 400));
        mapController.pickupLocation.refresh();
        mapController.selectedLocation.refresh();
        mapController.isPickupConfirmed.refresh();
        mapController.isDestinationConfirmed.refresh();
        mapController.currentStep.refresh();
      }

      _clearPendingLocation();
    } catch (e) {
      logger.e('❌ خطأ في تطبيق نقطة الانطلاق من Deep Link: $e');
    }
  }

  /// Shared "you're logged in as a driver" dialog. Shown both from the
  /// live deep-link stream path AND from the cold-start deferred path
  /// (applyPendingLocationIfExists) — previously the cold-start path just
  /// silently dropped the pending location with no explanation, leaving
  /// the driver with no idea why clicking the rider link did nothing.
  void _showDriverBlockedDialog(AuthController authController) {
    if (Get.isDialogOpen == true) return;
    Get.dialog(
      AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.info_outline, color: Colors.orange, size: 28),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'يرجى إنشاء حساب راكب',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: const Text(
          'حسابك الحالي مسجل كسائق.\n\nلحجز رحلة، يرجى تسجيل الخروج وإنشاء حساب راكب جديد.',
          style: TextStyle(fontSize: 16, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: const Text('إلغاء', style: TextStyle(fontSize: 16)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.orange,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            onPressed: () async {
              Get.back();
              await authController.signOut();
              Get.offAllNamed(AppRoutes.USER_TYPE_SELECTION);
            },
            child: const Text('تسجيل الخروج',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
      barrierDismissible: false,
    );
  }

  void applyPendingLocationIfExists() {
    final savedData = _storage.read('pending_destination');
    if (savedData == null) {
      logger.i('✅ No pending location found');
      return;
    }

    final timestamp = savedData['timestamp'] as int?;
    if (timestamp != null) {
      final age = DateTime.now().millisecondsSinceEpoch - timestamp;
      if (age > 300000) {
        logger.i('⏰ Pending location too old, ignoring');
        _clearPendingLocation();
        return;
      }
    }

    if (!Get.isRegistered<AuthController>()) {
      logger.w('⚠️ applyPendingLocationIfExists: AuthController not ready, skipping');
      return;
    }

    try {
      final authController = Get.find<AuthController>();
      final userType = authController.currentUser.value?.userType;

      if (userType == UserType.driver) {
        logger.w('⚠️ Cannot apply pending location: User is a DRIVER');
        _clearPendingLocation();
        // 🛡️ Was previously a silent no-op on cold start, unlike the
        // live-link path which shows this dialog. Show the same explanation
        // here so a driver who cold-starts the app via a rider geo link
        // gets clear feedback instead of the app just doing nothing.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _showDriverBlockedDialog(authController);
        });
        return;
      }

      final location = LatLng(
          (savedData['lat'] as num).toDouble(),
          (savedData['lng'] as num).toDouble());
      final source = savedData['source'] ?? 'Link';
      logger.i('🔄 Applying pending location directly to map: $location');

      _applyLocationToMap(location, source);
    } catch (e) {
      logger.w('❌ applyPendingLocationIfExists error: $e');
    }
  }

  void _clearPendingLocation() {
    _pendingLocation = null;
    _pendingSource = null;
    _storage.remove('pending_destination');
    logger.i('🧹 Cleared pending location');
  }

  @override
  void onClose() {
    _linkSubscription?.cancel();
    super.onClose();
  }
}
