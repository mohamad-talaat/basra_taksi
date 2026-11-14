import 'package:basra_taksi/main.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/services/unified_api_service.dart';

/// Single source of truth for ratings (driver / rider). Consumes GET /api/ratings/unified/:userId.
class SharedRatingController extends GetxController {
  static SharedRatingController get to =>
      Get.isRegistered<SharedRatingController>()
          ? Get.find<SharedRatingController>()
          : Get.put(SharedRatingController(), permanent: true);

  final isLoading = false.obs;
  final error = RxnString();
  final average = 0.0.obs;
  final total = 0.obs;
  final breakdown = <Map<String, dynamic>>[].obs;
  final ratings = <Map<String, dynamic>>[].obs;
  final tags = <Map<String, dynamic>>[].obs;

  /// Star row currently tapped on the screen (null = no filter). Comments are filtered by this.
  final selectedStar = RxnInt();
  void toggleStar(int star) =>
      selectedStar.value = selectedStar.value == star ? null : star;
  void clearFilter() => selectedStar.value = null;

  /// Returns the raw response so existing screens can keep their rendering code.
  Future<Map<String, dynamic>> load(String userId, {int months = 0}) async {
    isLoading.value = true;
    error.value = null;
    try {
      final res =
          await UnifiedApiService.to.getUnifiedRatings(userId, months: months);
      if (res['success'] == true) {
        average.value = (res['average'] as num?)?.toDouble() ?? 0;
        total.value = (res['total'] as num?)?.toInt() ?? 0;
        breakdown.assignAll(List<Map<String, dynamic>>.from(
            (res['breakdown'] as List?) ?? const []));
        ratings.assignAll(List<Map<String, dynamic>>.from(
            (res['ratings'] as List?) ?? const []));
        tags.assignAll(List<Map<String, dynamic>>.from(
            (res['tags'] as List?) ?? const []));
        selectedStar.value = null; // reset filter on every reload
      } else {
        error.value = 'load failed';
      }
      return res;
    } catch (e) {
      logger.w('[SharedRating] load($userId) failed: $e');
      error.value = e.toString();
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }
}
