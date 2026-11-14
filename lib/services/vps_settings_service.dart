import 'dart:async';
import 'dart:convert';
import 'package:basra_taksi/main.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import '../config/backend_config.dart';
import '../models/app_settings_model.dart';

class VpsSettingsService extends GetxService {
  static VpsSettingsService to = Get.find<VpsSettingsService>();

  String get _baseUrl => BackendConfig.backendUrl;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'x-api-key': BackendConfig.apiSecret,
      };

  final isVPSHealthy = true.obs;
  Timer? _healthCheckTimer;

  AppSettingsModel? _cachedSettings;
  DateTime? _lastFetch;
  static const _cacheDuration = Duration(minutes: 3);

  @override
  void onInit() {
    super.onInit();
    _startHealthCheck();
  }

  void _startHealthCheck() {
    _healthCheckTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      isVPSHealthy.value = await _checkHealth();
    });
  }

  Future<bool> _checkHealth() async {
    if (_baseUrl.isEmpty) return false;
    try {
      final response = await http
          .get(Uri.parse('$_baseUrl/health'))
          .timeout(const Duration(seconds: 3));
      return response.statusCode == 200;
    } catch (e) {
      logger.w('⚠️ VPS Health Check Failed: $e');
      return false;
    }
  }

  Future<AppSettingsModel?> getSettings() async {
    if (_cachedSettings != null &&
        _lastFetch != null &&
        DateTime.now().difference(_lastFetch!) < _cacheDuration) {
      logger.w('💾 Using cached settings');
      return _cachedSettings;
    }

    try {
      final response = await http
          .get(Uri.parse('$_baseUrl/api/settings'), headers: _headers)
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        _cachedSettings = AppSettingsModel.fromMap(data);
        _lastFetch = DateTime.now();
        isVPSHealthy.value = true;
        logger.w('✅ VPS: Settings loaded');
        return _cachedSettings;
      }
    } catch (e) {
      logger.w('❌ VPS settings fetch failed: $e');
      isVPSHealthy.value = false;
    }

    return _cachedSettings;
  }

  Future<bool> updateSettings(Map<String, dynamic> updates) async {
    try {
      final response = await http
          .put(
            Uri.parse('$_baseUrl/api/settings'),
            headers: _headers,
            body: json.encode(updates),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        _invalidateCache();
        logger.w('✅ VPS: Settings updated');
        return true;
      }
      logger
          .w('❌ VPS update returned ${response.statusCode}: ${response.body}');
      return false;
    } catch (e) {
      logger.w('❌ VPS settings update failed: $e');
      return false;
    }
  }

  Stream<AppSettingsModel?> watchSettings() async* {
    while (true) {
      yield await getSettings();
      await Future.delayed(const Duration(seconds: 30));
    }
  }

  void _invalidateCache() {
    _cachedSettings = null;
    _lastFetch = null;
  }

  @override
  void onClose() {
    _healthCheckTimer?.cancel();
    super.onClose();
  }
}
