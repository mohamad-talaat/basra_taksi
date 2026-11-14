import 'package:basra_taksi/main.dart';
import '../../services/unified_api_service.dart';

class TripRatingService {
  static final _api = UnifiedApiService.to;

  /// ⚠️ RELIABILITY FIX (2026-08-15): this used to be ONE try-catch around
  /// three independent steps (update trip fields, submit the actual rating
  /// document, update the user's aggregate stats), with a silent
  /// `catch (_) {}` at the end. If step 1 (updateTrip) ever threw for ANY
  /// reason, steps 2 and 3 -- including the actual rating submission --
  /// never ran at all, and NOTHING was logged, so this could fail 100% of
  /// the time with zero visibility. This is exactly how a duplicate,
  /// legacy submission path elsewhere (trip_rating_view.dart's old
  /// BackendAdapter.collection('ratings').add(...) call, now removed) ended
  /// up being the ONLY thing actually persisting ratings, with the wrong
  /// field shape (no 'ratedBy'), while this -- the correct, up-to-date
  /// path -- silently did nothing.
  /// Each step now has its own try-catch and logs clearly on failure, so a
  /// problem in one step can't silently block the others, and failures are
  /// actually visible in logcat instead of vanishing.
  static Future<void> submitRating({
    required String tripId,
    required int rating,
    required String comment,
    required bool isDriver,
    required String userId,
    String? reason, // preset reason chosen in the rating UI -> stored as tags
  }) async {
    final field = isDriver ? 'driverRating' : 'riderRating';
    final commentField = isDriver ? 'driverComment' : 'riderComment';

    try {
      await _api.updateTrip(tripId, {
        field: rating,
        commentField: comment,
        'ratedAt': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      logger.w('⚠️ [TripRatingService] updateTrip failed (trip fields not '
          'updated, but continuing to submit the rating itself): $e');
    }

    try {
      final ok = await _api.submitRating({
        'id': '${tripId}_${isDriver ? 'driver' : 'rider'}_rating',
        'tripId': tripId,
        'ratedUserId': userId,
        'ratingValue': rating,
        'comment': comment,
        if (reason != null && reason.isNotEmpty) 'tags': [reason],
        'ratedBy': isDriver ? 'driver' : 'rider',
        'createdAt': DateTime.now().toIso8601String(),
      });
      if (!ok) {
        logger.w('⚠️ [TripRatingService] submitRating returned success=false '
            'for trip $tripId');
      }
    } catch (e) {
      logger.w('❌ [TripRatingService] submitRating threw: $e');
    }

    try {
      final user = await _api.getUser(userId);
      if (user != null) {
        final totalRating = (user['totalRating'] ?? 0) + rating;
        final ratingCount = (user['ratingCount'] ?? 0) + 1;
        final avgRating =
            double.parse((totalRating / ratingCount).toStringAsFixed(1));

        await _api.updateUser(userId, {
          'totalRating': totalRating,
          'ratingCount': ratingCount,
          'rating': avgRating,
        });
      }
    } catch (e) {
      logger.w('⚠️ [TripRatingService] updating user aggregate stats '
          'failed: $e');
    }
  }
}
