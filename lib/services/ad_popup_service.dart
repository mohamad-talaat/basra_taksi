


import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/models/ad_model.dart';
import 'package:basra_taksi/repositories/ads_repository.dart';
import 'package:basra_taksi/widgets/ad_popup_dialog.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';

/// Shows the 24h popup ad on the home screens — at most once per ad id on this device,
/// so the person is never nagged on every launch or navigation.
class AdPopupService {
  AdPopupService._();

  static const String _shownStorageKey = 'shown_popup_ads';
  static const Duration _imageLoadTimeout = Duration(seconds: 6);

  static final GetStorage _storage = GetStorage();
  static final AdsRepository _repository = AdsRepository();

  static bool _isBusy = false;
  static BuildContext? _dialogContext;

  /// Never throws: a failing ad must not get in the way of the home screen.
  /// [audience] should be `'rider'` or `'driver'`.
  /// [canShow] is checked right before the dialog opens (e.g. a driver with a live request).
  static Future<void> showIfAvailable(
    BuildContext context, {
    String? audience,
    bool Function()? canShow,
  }) async {
    if (_isBusy) return;
    _isBusy = true;
    try {
      final shown = _readShownAds();
      final ad = await _nextUnseenAd(shown, audience: audience);
      if (ad == null || !context.mounted || !_isReadyToShow(context, canShow)) {
        return;
      }

      if (!await _preloadImage(context, ad.imageUrl)) return;
      if (!context.mounted || !_isReadyToShow(context, canShow)) return;

      // Persist before showing: even a crash right after must not repeat the same ad.
      shown[ad.id] = ad.expiresAt.millisecondsSinceEpoch;
      await _storage.write(_shownStorageKey, shown);
      if (!context.mounted) return;

      await showDialog<void>(
        context: context,
        barrierColor: Colors.black54,
        builder: (dialogContext) {
          _dialogContext = dialogContext;
          return AdPopupDialog(ad: ad);
        },
      );
    } catch (e) {
      logger.w('Ad popup skipped: $e');
    } finally {
      _dialogContext = null;
      _isBusy = false;
    }
  }

  /// Lets time-critical UI (a new ride request) take over the screen.
  static void closeIfOpen() {
    final dialogContext = _dialogContext;
    if (dialogContext == null || !dialogContext.mounted) return;
    if (ModalRoute.of(dialogContext)?.isCurrent != true) return;
    Navigator.of(dialogContext).pop();
  }

  static bool _isReadyToShow(BuildContext context, bool Function()? canShow) {
    if (!context.mounted) return false;
    // Another dialog / page is on top (update prompt, permissions, ...): try next launch.
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    return canShow?.call() ?? true;
  }

  static Future<AdModel?> _nextUnseenAd(
    Map<String, int> shown, {
    String? audience,
  }) async {
    final ads = await _repository.fetchActiveAds(audience: audience);

    return ads.where((ad) => !shown.containsKey(ad.id)).firstOrNull;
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
