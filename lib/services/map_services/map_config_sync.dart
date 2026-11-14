import 'dart:async';
import 'dart:convert';
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/models/map_config_model.dart';
import 'package:basra_taksi/services/map_services/map_singleton_service.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;

class MapConfigSync {
  static Timer? _pollTimer;
  static bool _isInitialized = false;

  static String get _url =>
      '${BackendConfig.backendUrl}/api/rider-types/config/map_configuration';

  static Map<String, String> get _headers => {
        'x-api-key': BackendConfig.apiSecret,
      };

  static Future<void> initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;

    await _fetchAndApply();

    _pollTimer =
        Timer.periodic(const Duration(minutes: 5), (_) => _fetchAndApply());
    logger.i('✅ Map config sync started (VPS polling)');
  }

  static Future<void> _fetchAndApply() async {
    try {
      final res = await http
          .get(Uri.parse(_url), headers: _headers)
          .timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;

        final raw = body['data'];
        final configData = raw is Map ? Map<String, dynamic>.from(raw) : body;

        final config = MapApiConfiguration.fromJson(configData);
        _applyConfiguration(config);
      }
    } catch (e) {
      logger.w('⚠️ Map config fetch failed (using current): $e');
    }
  }

  static void _applyConfiguration(MapApiConfiguration config) {
    MapTilerKeyManager.updateConfiguration(
      apiKeys: config.apiKeys,
      mapTilerUrl: config.mapTilerUrl,
      osmUrl: config.osmUrl,
      maxFails: config.maxFailsBeforeSwitch,
      autoSwitch: config.autoSwitchEnabled,
      activeIndex: config.activeKeyIndex,
    );

    if (Get.isRegistered<MapService>()) {
      MapService.to.forceMapUpdate();
    }
  }

  static void dispose() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _isInitialized = false;
  }
}
