import 'package:basra_taksi/main.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'map_singleton_service.dart';

class MapPreloadHelper {
  static const String _preloadKey = 'map_basra_preloaded';
  static const String _preloadDateKey = 'map_basra_preload_date';
  static const String _userDeclinedKey = 'map_preload_declined';

  static Future<bool> isMapPreloaded() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_preloadKey) ?? false;
  }

  static Future<bool> hasUserDeclined() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_userDeclinedKey) ?? false;
  }

  static Future<void> preloadAfterLogin(BuildContext context) async {
    final isPreloaded = await isMapPreloaded();

    if (isPreloaded) {
      return;
    }

    preloadSilently();
  }

  static Future<void> _showPreloadDialog(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    if (!context.mounted) return;

    final shouldDownload = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.map, color: Colors.blue, size: 30),
            SizedBox(width: 10),
            Expanded(
              child: Text('تحميل خريطة البصرة', style: TextStyle(fontSize: 18)),
            ),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '🚀 هل تريد تحميل خريطة البصرة للعمل بدون إنترنت؟',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 15),
            Text('✅ المزايا:', style: TextStyle(fontWeight: FontWeight.bold)),
            Text('• خريطة أسرع وأسلس'),
            Text('• توفير استهلاك الباقة'),
            Text('• يعمل بدون إنترنت'),
            SizedBox(height: 10),
            Text('⚠️ الحجم: ~150-200 MB',
                style: TextStyle(color: Colors.orange, fontSize: 12)),
            Text('⏱️ الوقت: 5-10 دقائق',
                style: TextStyle(color: Colors.grey, fontSize: 12)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await prefs.setBool(_userDeclinedKey, true);
             if (!context.mounted) return; Navigator.of(context).pop(false);
            },
            child: const Text('لاحقاً', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(Icons.download),
            label: const Text('تحميل الآن'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blue,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );

    if (shouldDownload != true || !context.mounted) return;

    final progressNotifier = ValueNotifier<double>(0.0);
    final statusNotifier = ValueNotifier<String>('جاري التحضير...');

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.download, color: Colors.blue),
              SizedBox(width: 10),
              Text('تحميل الخريطة...'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ValueListenableBuilder<double>(
                valueListenable: progressNotifier,
                builder: (context, progress, _) {
                  return Column(
                    children: [
                      LinearProgressIndicator(value: progress),
                      const SizedBox(height: 10),
                      Text(
                        '${(progress * 100).toInt()}%',
                        style: const TextStyle(
                            fontSize: 24, fontWeight: FontWeight.bold),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              ValueListenableBuilder<String>(
                valueListenable: statusNotifier,
                builder: (context, status, _) => Text(
                  status,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      await MapService.to.preloadBasraArea(
        useMapTiler: false,
        onProgress: (current, total) {
          if (total > 0) {
            final progress = current / total;
            progressNotifier.value = progress;
            statusNotifier.value = 'تم تحميل $current من $total';
          }
        },
      );

      await prefs.setBool(_preloadKey, true);
      await prefs.setString(
        _preloadDateKey,
        DateTime.now().toIso8601String(),
      );

      if (context.mounted) {
        Navigator.of(context).pop();
        Get.snackbar(
          '✅ نجاح',
          'تم تحميل خريطة البصرة بنجاح',
          backgroundColor: Colors.green,
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    } catch (e) {
      if (context.mounted) {
        Navigator.of(context).pop();
        Get.snackbar(
          '❌ خطأ',
          'فشل تحميل الخريطة: $e',
          backgroundColor: Colors.red,
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    }
  }

  static Future<void> preloadSilently() async {
    final isPreloaded = await isMapPreloaded();
    if (isPreloaded) return;

    try {
      logger.d('🔇 بدء تحميل صامت للخريطة في الخلفية...');

      int progressPercent = 0;
      await MapService.to.preloadBasraArea(
        useMapTiler: false,
        onProgress: (current, total) {
          final newPercent = ((current / total) * 100).toInt();

          if (newPercent != progressPercent && newPercent % 10 == 0) {
            logger.d('🔇 تحميل صامت: $newPercent% ($current/$total)');
            progressPercent = newPercent;
          }
        },
      );

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_preloadKey, true);
      await prefs.setString(_preloadDateKey, DateTime.now().toIso8601String());

      logger.d('✅ تم التحميل الصامت بنجاح! 🎉');
    } catch (e, stack) {
      logger.d('❌ فشل التحميل الصامت: $e');
      logger.d('Stack: $stack');
    }
  }

  static Future<void> resetPreloadStatus() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_preloadKey);
    await prefs.remove(_preloadDateKey);
    await prefs.remove(_userDeclinedKey);
    await MapService.to.clearCache();
    logger.d('🗑️ تم إعادة تعيين حالة التحميل');
  }

  static Future<Map<String, dynamic>> getPreloadInfo() async {
    final prefs = await SharedPreferences.getInstance();
    final isPreloaded = prefs.getBool(_preloadKey) ?? false;
    final hasDeclined = prefs.getBool(_userDeclinedKey) ?? false;
    final dateStr = prefs.getString(_preloadDateKey);
    final cacheStats = await MapService.to.getCacheStats();

    return {
      'isPreloaded': isPreloaded,
      'hasDeclined': hasDeclined,
      'preloadDate': dateStr != null ? DateTime.parse(dateStr) : null,
      'cacheSize': cacheStats['size'],
      'tileCount': cacheStats['tiles'],
    };
  }
}
