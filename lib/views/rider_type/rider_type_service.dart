import 'dart:convert';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/services/auth/session_auth.dart';
import 'package:basra_taksi/views/rider_type/rider_types_config.dart';
import 'package:http/http.dart' as http;

class RiderTypeService {
  static Future<List<RiderTypeConfig>> fetchConfigs() async {
    try {
      final response = await http.get(
        Uri.parse('${BackendConfig.backendUrl}/api/rider-types'),
        headers: await SessionAuth.headers(json: false),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final List<dynamic> configs = data['configs'] ?? [];
        return configs
            .map((c) => RiderTypeConfig.fromMap(Map<String, dynamic>.from(c)))
            .toList();
      }

      logger.w('Failed to fetch rider types: ${response.statusCode}');
      return defaultRiderTypeConfigs;
    } catch (e) {
      logger.e('Error fetching rider type configs: $e');
      return defaultRiderTypeConfigs;
    }
  }

  static Future<void> saveConfigs(List<RiderTypeConfig> configs) async {
    try {
      final response = await http
          .post(
            Uri.parse(
                '${BackendConfig.backendUrl}/api/collections/app_settings'),
            headers: {
              'Content-Type': 'application/json',
              'x-api-key': BackendConfig.apiSecret.toString().trim(),
            },
            body: jsonEncode({
              'id': 'rider_types',
              'settingKey': 'rider_types',
              'data': {
                'configs': configs.map((c) => c.toMap()).toList(),
              },
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        throw Exception('Failed to save: ${response.statusCode}');
      }
    } catch (e) {
      throw Exception('Failed to save configs: $e');
    }
  }
}
