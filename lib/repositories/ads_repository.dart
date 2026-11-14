import 'dart:convert';
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/models/ad_model.dart';
import 'package:http/http.dart' as http;

class AdsRepository {
  static const Duration _timeout = Duration(seconds: 8);

  /// Active ads only (the server filters `expires_at > now`; expired ones are dropped again here).
  Future<List<AdModel>> fetchActiveAds() async {
    final response = await http.get(
      Uri.parse('${BackendConfig.backendUrl}/api/ads/active'),
      headers: {'x-api-key': BackendConfig.apiSecret.trim()},
    ).timeout(_timeout);

    if (response.statusCode != 200) {
      throw Exception('Ads request failed (${response.statusCode})');
    }

    final body = jsonDecode(response.body);
    final rawAds = body is Map ? body['ads'] : null;
    if (rawAds is! List) return const [];

    final receivedAt = DateTime.now();
    return rawAds
        .whereType<Map>()
        .map((e) => AdModel.fromJson(
              Map<String, dynamic>.from(e),
              receivedAt: receivedAt,
            ))
        .where((ad) => !ad.isExpired)
        .toList();
  }
}
