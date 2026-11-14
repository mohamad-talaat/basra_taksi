import 'dart:async';
import 'dart:io';
import 'package:basra_taksi/main.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'vps_image_service.dart';
import '../config/backend_config.dart';

class ImageUploadService extends GetxService {
  static ImageUploadService get to => Get.find<ImageUploadService>();

  final ImagePicker _picker = ImagePicker();
  final RxBool isUploading = false.obs;
  final RxDouble uploadProgress = 0.0.obs;

  VpsImageService get _vpsService => VpsImageService.to;

  static final customCacheManager = CacheManager(
    Config(
      'basra_taksi_images',
      stalePeriod: const Duration(days: 30),
      maxNrOfCacheObjects: 200,
      repo: JsonCacheInfoRepository(databaseName: 'basra_taksi_images'),
      fileService: HttpFileService(),
    ),
  );

  Future<File?> pickImageFromGallery() async {
    try {
      final XFile? image = await _picker.pickImage(
          source: ImageSource.gallery, imageQuality: 70);
      return image != null ? File(image.path) : null;
    } catch (e) {
      return null;
    }
  }

  Future<File?> takePhotoWithCamera() async {
    try {
      final XFile? image =
          await _picker.pickImage(source: ImageSource.camera, imageQuality: 70);
      return image != null ? File(image.path) : null;
    } catch (e) {
      return null;
    }
  }

  Future<void> deleteOldImage(String? oldImageUrl) async {
    if (oldImageUrl == null || oldImageUrl.isEmpty) return;

    try {
      await customCacheManager.removeFile(oldImageUrl);
      await CachedNetworkImage.evictFromCache(oldImageUrl);

      if (oldImageUrl.contains(BackendConfig.backendUrl) ||
          oldImageUrl.startsWith('http://5.9.160.113')) {
        await _vpsService.deleteImage(oldImageUrl);
      }
    } catch (e) {
      logger.w('⚠️ Delete failed: $e');
    }
  }

  Future<String?> uploadImage({
    required File imageFile,
    required String folder,
    String? userId,
    String? fileName,
    String? oldImageUrl,
  }) async {
    isUploading.value = true;

    try {
      uploadProgress.value = 0.3;

      if (!BackendConfig.isBackendEnabled) {
        logger.w('❌ Backend disabled!');
        return null;
      }

      final vpsUrl = await _vpsService.uploadImage(
        imageFile: imageFile,
        userId: userId ?? 'unknown',
        type: folder,
        oldImageUrl: oldImageUrl,
      );

      if (vpsUrl != null) {
        uploadProgress.value = 1.0;
        logger.w('✅ VPS Upload Success: $vpsUrl');
        if (oldImageUrl != null) deleteOldImage(oldImageUrl);
        return vpsUrl;
      }

      logger.w('❌ VPS Upload Failed');
      return null;
    } catch (e) {
      logger.w('❌ Upload error: $e');
      return null;
    } finally {
      isUploading.value = false;
      uploadProgress.value = 0.0;
    }
  }

  Future<void> precacheMultipleImages(List<String> imageUrls) async {
    for (final url in imageUrls) {
      if (url.isNotEmpty && url.startsWith('http')) {
        _precacheImage(url);
      }
    }
  }

  void _precacheImage(String imageUrl) {
    try {
      customCacheManager.downloadFile(imageUrl);
    } catch (e) {
      logger.w('⚠️ precache: $e');
    }
  }
}
