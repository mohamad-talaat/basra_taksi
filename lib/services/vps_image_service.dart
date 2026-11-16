import 'dart:io';
import 'package:basra_taksi/main.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:get/get.dart';
import '../config/backend_config.dart';
import 'auth/session_auth.dart';
import 'package:http_parser/http_parser.dart';

class VpsImageService extends GetxService {
  static VpsImageService get to => Get.find();

  final String _baseUrl = BackendConfig.backendUrl;

  Future<String?> uploadImage({
    required File imageFile,
    required String userId,
    required String type,
    String? oldImageUrl,
  }) async {
    try {
      final uri =
          Uri.parse('$_baseUrl/api/images/upload?userId=$userId&type=$type');
      final request = http.MultipartRequest('POST', uri);

      request.headers.addAll({
        ...await SessionAuth.headers(json: false),
        'Accept': 'application/json',
      });

      final extension = imageFile.path.split('.').last.toLowerCase();
      request.files.add(await http.MultipartFile.fromPath(
        'image',
        imageFile.path,
        contentType:
            MediaType('image', extension == 'jpg' ? 'jpeg' : extension),
      ));

      request.fields['userId'] = userId;
      request.fields['type'] = type;

      final response =
          await request.send().timeout(const Duration(seconds: 30));
      final responseData = await response.stream.bytesToString();

      if (response.statusCode == 200) {
        return jsonDecode(responseData)['url'];
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  Future<bool> deleteImage(String imageUrl) async {
    try {
      if (imageUrl.isEmpty) return false;

      final response = await http
          .post(
            Uri.parse('$_baseUrl/api/images/delete'),
            headers: await SessionAuth.headers(),
            body: jsonEncode({'url': imageUrl}),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        if (kDebugMode) logger.w('🗑️ Image deleted: $imageUrl');
        return true;
      }
      return false;
    } catch (e) {
      if (kDebugMode) logger.w('⚠️ Delete error: $e');
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> listUserImages(String userId) async {
    try {
      final response = await http
          .get(
            Uri.parse('$_baseUrl/api/images/list/$userId'),
            headers: await SessionAuth.headers(json: false),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body);
        return List<Map<String, dynamic>>.from(json['images'] ?? []);
      }
      return [];
    } catch (e) {
      if (kDebugMode) logger.w('❌ List images error: $e');
      return [];
    }
  }

  Future<String?> migrateFromFirebase({
    required String firebaseUrl,
    required String userId,
    required String type,
  }) async {
    try {
      final response = await http.get(Uri.parse(firebaseUrl));
      if (response.statusCode != 200) return null;

      final tempFile = File(
          '${Directory.systemTemp.path}/migrate_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await tempFile.writeAsBytes(response.bodyBytes);

      final newUrl = await uploadImage(
        imageFile: tempFile,
        userId: userId,
        type: type,
      );

      await tempFile.delete().catchError((error) {
        logger.e("Error loading image: $error");
  throw error;
      });

      return newUrl;
    } catch (e) {
      if (kDebugMode) logger.w('❌ Migration error: $e');
      return null;
    }
  }
}
