import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/map_services/map_singleton_service.dart';
import 'package:basra_taksi/services/map_services/map_tile_preloader.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Thin facade over [MapTilePreloader]. The warm-up is fully silent (no
/// dialogs, no snackbars): it starts from [MapService] a while after launch.
class MapPreloadHelper {
  static const String _preloadDateKey = 'map_basra_preload_date';

  static Future<bool> isMapPreloaded() => MapTilePreloader.isDone();

  /// Idempotent trigger kept for screens that mix in `MapPreloadMixin`.
  static Future<void> preloadAfterLogin(BuildContext context) async {
    if (!Get.isRegistered<MapService>()) return;
    MapService.to.startBackgroundPreload();
  }

  static Future<void> resetPreloadStatus() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(MapTilePreloader.doneKey);
    await prefs.remove(_preloadDateKey);
    await MapService.to.clearCache();
    logger.d('Map preload state reset');
  }

  static Future<Map<String, dynamic>> getPreloadInfo() async {
    final cacheStats = await MapService.to.getCacheStats();
    return {
      'isPreloaded': await MapTilePreloader.isDone(),
      'cacheSize': cacheStats['size'],
      'tileCount': cacheStats['tiles'],
    };
  }
}
