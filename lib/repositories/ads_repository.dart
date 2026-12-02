import 'dart:convert';
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/models/ad_model.dart';
import 'package:basra_taksi/services/auth/session_auth.dart';
import 'package:http/http.dart' as http;

class AdsRepository {
  static const Duration _timeout = Duration(seconds: 8);

  /// Active ads only (the server filters `expires_at > now`; expired ones are dropped again here).
  /// Pass [audience] as `'rider'` or `'driver'` to filter ads for that role.
  Future<List<AdModel>> fetchActiveAds({String? audience}) async {
    final baseUri = Uri.parse('${BackendConfig.backendUrl}/api/ads/active');
    final uri = (audience == 'rider' || audience == 'driver')
        ? baseUri.replace(queryParameters: {'audience': audience})
        : baseUri;

    final response = await http.get(
      uri,
      headers: await SessionAuth.headers(json: false),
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
        .where((ad) => !ad.isExpired && ad.isVisibleTo(audience))
        .toList()
      // Oldest published first (also correct against an older server that returned newest first).
      ..sort((a, b) {
        final byTime = a.createdAt.compareTo(b.createdAt);
        return byTime != 0 ? byTime : a.id.compareTo(b.id);
      });
  }
}
