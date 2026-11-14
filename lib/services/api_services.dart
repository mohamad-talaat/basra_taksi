import 'dart:convert';
import 'dart:async';
import 'package:basra_taksi/config/backend_config.dart';
import 'package:http/http.dart' as http;
import 'package:get/get.dart';

class ApiService extends GetxService {
  static ApiService get to => Get.find();

  final String baseUrl = BackendConfig.backendUrl;
  final String apiKey = BackendConfig.apiSecret;

  Future<dynamic> request(String path,
      {String method = 'GET', Map<String, dynamic>? body}) async {
    try {
      final uri = Uri.parse('$baseUrl$path');
      final headers = {
        'Content-Type': 'application/json',
        'x-api-key': apiKey.toString().trim(),
      };

      late http.Response response;
      if (method == 'POST') {
        response = await http
            .post(uri, headers: headers, body: jsonEncode(body))
            .timeout(10.seconds);
      } else if (method == 'PATCH') {
        response = await http
            .patch(uri, headers: headers, body: jsonEncode(body))
            .timeout(10.seconds);
      } else {
        response = await http.get(uri, headers: headers).timeout(10.seconds);
      }
      return _handleResponse(response);
    } on TimeoutException {
      _error("السيرفر بطيء، جرب تاني");
    } on Exception catch (e) {
      _error("مشكلة في الاتصال: $e");
    }
    return null;
  }

  dynamic _handleResponse(http.Response res) {
    final data = jsonDecode(res.body);
    if (res.statusCode >= 200 && res.statusCode < 300) return data;

    if (res.statusCode == 403) {
      Get.offAllNamed('/banned_screen', arguments: data['reason']);
      return null;
    }

    _error(data['error'] ?? "خطأ غير معروف");
    return null;
  }

  void _error(String msg) =>
      Get.snackbar("تنبيه", msg, snackPosition: SnackPosition.BOTTOM);
}
