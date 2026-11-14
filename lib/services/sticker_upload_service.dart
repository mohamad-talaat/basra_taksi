import 'dart:async';
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/utils/ui/unified_toast.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

class StickerUploadService extends GetxService {
  static StickerUploadService get to => Get.find();

  final RxBool isUploading = false.obs;
  final RxDouble progress = 0.0.obs;
  final RxString statusText = ''.obs;
  final RxBool uploadDone = false.obs;
  final RxBool uploadFailed = false.obs;

  Future<void> uploadVideo(String filePath, String driverId) async {
    if (isUploading.value) return;
    isUploading.value = true;
    uploadDone.value = false;
    uploadFailed.value = false;
    progress.value = 0.10;
    statusText.value = 'جاري الرفع...';

    try {
      final request = http.MultipartRequest(
          'POST',
          Uri.parse(
              '${BackendConfig.backendUrl}/api/drivers/$driverId/sticker-upload-video'));

      request.headers.addAll({
        'x-api-key': BackendConfig.apiSecret.toString().trim(),
        'Accept': 'application/json',
      });

      request.files.add(await http.MultipartFile.fromPath('video', filePath));

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final videoUrl = data['videoUrl'];

        final submitRes = await http.post(
          Uri.parse(
              '${BackendConfig.backendUrl}/api/drivers/$driverId/sticker-submit'),
          headers: {
            'Content-Type': 'application/json',
            'x-api-key': BackendConfig.apiSecret.toString().trim(),
          },
          body: jsonEncode({'imageUrl': videoUrl, 'mediaType': 'video'}),
        );

        if (submitRes.statusCode == 200) {
          progress.value = 1.0;
          uploadDone.value = true;
          UnifiedToast.success('✅ تم الرفع والحفظ بنجاح');
        } else {
          throw 'فشل في الحفظ النهائي: ${submitRes.statusCode}';
        }
      } else {
        logger.w("Server Error Detail: ${response.body}");
        throw 'فشل السيرفر في استلام الفيديو (${response.statusCode})';
      }
    } catch (e) {
      uploadFailed.value = true;
      logger.w("❌ Upload Exception: $e");
      UnifiedToast.error('❌ خطأ في الرفع: $e');
    } finally {
      isUploading.value = false;
      statusText.value = '';
    }
  }
}
