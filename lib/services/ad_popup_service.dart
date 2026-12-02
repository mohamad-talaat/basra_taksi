


import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/models/ad_model.dart';
import 'package:basra_taksi/repositories/ads_repository.dart';
import 'package:basra_taksi/widgets/ad_popup_dialog.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

/// Shows the 24h popup ads on the home (map) screens of registered, active users only —
/// oldest ad first, the next one right after the previous is closed with `X`, and never twice
/// per ad id on this device, so the person is never nagged on every launch or navigation.
class AdPopupService {
  AdPopupService._();

  static const String _shownStorageKey = 'shown_popup_ads';
  static const Duration _imageLoadTimeout = Duration(seconds: 6);

  static final GetStorage _storage = GetStorage();
  static final AdsRepository _repository = AdsRepository();

  static bool _isBusy = false;
  static bool _queueCancelled = false;
  static BuildContext? _dialogContext;

  /// Never throws: a failing ad must not get in the way of the home screen.
  /// [audience] should be `'rider'` or `'driver'`.
  /// [canShow] is checked right before each dialog opens (e.g. a driver with a live request,
  /// or one still waiting for approval).
  static Future<void> showIfAvailable(
    BuildContext context, {
    String? audience,
    bool Function()? canShow,
  }) async {
    if (_isBusy || !_isEligibleUser(audience)) return;
    _isBusy = true;
    _queueCancelled = false;
    try {
      final shown = _readShownAds();
      final queue = await _unseenAds(shown, audience: audience);

      for (final ad in queue) {
        if (_queueCancelled) return;
        if (ad.isExpired) continue;
        if (!_isReadyToShow(context, audience, canShow)) return;

        // A broken image is skipped for this session only; the rest of the queue still shows.
        if (!await _preloadImage(context, ad.imageUrl)) continue;
        if (_queueCancelled || !_isReadyToShow(context, audience, canShow)) return;

        // Persist before showing: even a crash right after must not repeat the same ad.
        shown[ad.id] = ad.expiresAt.millisecondsSinceEpoch;
        await _storage.write(_shownStorageKey, shown);
        if (!context.mounted) return;

        final closedWithX = await showDialog<bool>(
              context: context,
              barrierColor: context.palette.textSecondary,
              builder: (dialogContext) {
                _dialogContext = dialogContext;
                return AdPopupDialog(ad: ad);
              },
            ) ??
            true;
        _dialogContext = null;

        // The link was opened (the user left the app): do not stack the rest on top of the return.
        if (!closedWithX) return;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    } catch (e) {
      logger.w('Ad popup skipped: $e');
    } finally {
      _dialogContext = null;
      _isBusy = false;
    }
  }

  /// Lets time-critical UI (a new ride request) take over the screen.
  static void closeIfOpen() {
    _queueCancelled = true;
    final dialogContext = _dialogContext;
    if (dialogContext == null || !dialogContext.mounted) return;
    if (ModalRoute.of(dialogContext)?.isCurrent != true) return;
    Navigator.of(dialogContext).pop();
  }

  /// Ads are for signed-in, active users who completed registration — never on the login,
  /// profile-completion or approval-pending screens.
  static bool _isEligibleUser(String? audience) {
    if (!Get.isRegistered<AuthController>()) return false;
    final auth = Get.find<AuthController>();
    final user = auth.currentUser.value;
    if (!auth.isLoggedIn.value || user == null) return false;
    if ((user.isBanned ?? false) || (user.isSuspended ?? false)) return false;
    if (audience == 'driver') return user.isDriver && user.isApproved;
    if (audience == 'rider') {
      return user.isRider &&
          user.name.trim().isNotEmpty &&
          user.phone.trim().isNotEmpty;
    }
    return true;
  }

  static bool _isReadyToShow(
    BuildContext context,
    String? audience,
    bool Function()? canShow,
  ) {
    if (!context.mounted || !_isEligibleUser(audience)) return false;
    // Another dialog / page is on top (update prompt, permissions, ...): try next launch.
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    return canShow?.call() ?? true;
  }

  /// Oldest published first (the repository sorts ascending).
  static Future<List<AdModel>> _unseenAds(
    Map<String, int> shown, {
    String? audience,
  }) async {
    final ads = await _repository.fetchActiveAds(audience: audience);
    return ads.where((ad) => !shown.containsKey(ad.id)).toList();
  }

  /// Entries of ads that have already expired are dropped so the list cannot grow forever.
  static Map<String, int> _readShownAds() {
    final raw = _storage.read(_shownStorageKey);
    if (raw is! Map) return {};

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return {
      for (final entry in raw.entries)
        if (entry.value is int && (entry.value as int) > nowMs)
          entry.key.toString(): entry.value as int,
    };
  }

  /// Returns false when the image cannot be loaded, so a blank card is never shown.
  static Future<bool> _preloadImage(BuildContext context, String url) async {
    var failed = false;
    try {
      await precacheImage(
        CachedNetworkImageProvider(url),
        context,
        onError: (error, _) {
          failed = true;
          logger.w('Ad image failed to load: $error');
        },
      ).timeout(_imageLoadTimeout);
    } catch (e) {
      logger.w('Ad image preload timed out: $e');
      return false;
    }
    return !failed;
  }
}
