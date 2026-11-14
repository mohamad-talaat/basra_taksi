import 'package:get/get.dart';
import 'package:basra_taksi/models/driver_profile_model.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:basra_taksi/services/image_service.dart';

class DriverProfileService extends GetxService {
  static DriverProfileService get to => Get.find();

  final _api = UnifiedApiService.to;
  final ImageUploadService _imageUploadService = Get.find<ImageUploadService>();

  Future<Map<String, dynamic>?> _getUser(String id) => _api.getUser(id);
  Future<bool> _patch(String id, Map<String, dynamic> d) => _api.updateUser(id, d);

  
  Future<DriverProfileModel?> getDriverProfile(String driverId) async {
    try {
      final d = await _getUser(driverId);
      if (d == null) return null;
      return DriverProfileModel.fromMap(d, driverId);
    } catch (e) {
      logger.w('getDriverProfile: $e');
      return null;
    }
  }

  Future<bool> createDriverProfile(DriverProfileModel profile) async {
    try {
      final res = await _api.createOrUpdateUser({
        ...profile.toMap(),
        'uid': profile.driverId,
        '_id': profile.driverId,
        'id': profile.driverId,
      });
      return res['success'] == true;
    } catch (e) {
      logger.w('createDriverProfile: $e');
      return false;
    }
  }

  Future<bool> updateDriverProfile(DriverProfileModel profile) async {
    try {
      return await _patch(profile.driverId, {
        ...profile.toMap(),
        'updatedAt': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      logger.w('updateDriverProfile: $e');
      return false;
    }
  }

  
  Future<String?> uploadCarPhoto(dynamic imageFile) async {
    try {
      return await _imageUploadService.uploadImage(
        imageFile: imageFile,
        folder: 'driver_profiles/car_photos',
        fileName: 'car_${DateTime.now().millisecondsSinceEpoch}',
      );
    } catch (e) {
      logger.w('uploadCarPhoto: $e');
      return null;
    }
  }

  Future<String?> uploadLicensePhoto(dynamic imageFile) async {
    try {
      return await _imageUploadService.uploadImage(
        imageFile: imageFile,
        folder: 'driver_profiles/license_photos',
        fileName: 'license_${DateTime.now().millisecondsSinceEpoch}',
      );
    } catch (e) {
      logger.w('uploadLicensePhoto: $e');
      return null;
    }
  }

  
  Future<bool> isProfileComplete(String userId) async {
    try {
      final d = await _getUser(userId);
      if (d == null) return false;
      if (d['isProfileComplete'] == true) return true;
      const req = [
        'name', 'phone', 'vehicleModel', 'vehicleColor', 'provinceCode',
        'provinceName', 'vehicleYear', 'profileImage', 'nationalIdImage',
        'drivingLicenseImage', 'vehicleImage', 'emergencyContact',
      ];
      for (final f in req) {
        if (d[f] == null || d[f] == '') return false;
      }
      return d['isVerified'] == true && d['isActive'] == true;
    } catch (e) {
      logger.w('isProfileComplete: $e');
      return false;
    }
  }

  Future<bool> isDriverApproved(String userId) async {
    try {
      final d = await _getUser(userId);
      return d?['isApproved'] == true;
    } catch (e) {
      logger.w('isDriverApproved: $e');
      return false;
    }
  }

  Future<bool> canReceiveRequests(String userId) async {
    try {
      final d = await _getUser(userId);
      if (d == null) return false;
      return d['isOnline'] == true &&
          d['isAvailable'] == true &&
          d['isActive'] == true &&
          d['isApproved'] == true &&
          d['isProfileComplete'] == true;
    } catch (e) {
      logger.w('canReceiveRequests: $e');
      return false;
    }
  }

  Future<bool> isProfileApproved(String driverId) => isDriverApproved(driverId);

  Future<String> getProfileStatus(String driverId) async {
    try {
      final p = await getDriverProfile(driverId);
      return p?.profileStatus ?? 'غير موجود';
    } catch (e) {
      return 'خطأ';
    }
  }

  
  Future<List<String>> getMissingFields(String userId) async {
    try {
      final d = await _getUser(userId);
      if (d == null || d['isProfileComplete'] == true) return [];
      const fieldNames = {
        'name': 'الاسم الكامل',
        'phone': 'رقم الهاتف',
        'vehicleModel': 'موديل السيارة',
        'vehicleColor': 'لون السيارة',
        'plateNumber': 'رقم اللوحة',
        'vehicleYear': 'سنة السيارة',
        'profileImage': 'الصورة الشخصية',
        'nationalIdImage': 'صورة الهوية',
        'drivingLicenseImage': 'صورة الاجازة',
        'vehicleImage': 'صورة السيارة',
        'emergencyContact': 'جهة اتصال الطوارئ',
      };
      return fieldNames.entries
          .where((e) => d[e.key] == null || d[e.key] == '')
          .map((e) => e.value)
          .toList();
    } catch (e) {
      logger.w('getMissingFields: $e');
      return [];
    }
  }

  Future<double> getProfileCompletionPercentage(String userId) async {
    try {
      final d = await _getUser(userId);
      if (d == null) return 0.0;
      if (d['isProfileComplete'] == true) return 100.0;
      const fields = [
        'name', 'phone', 'vehicleModel', 'vehicleColor', 'plateNumber', 'vehicleYear',
        'profileImage', 'nationalIdImage', 'drivingLicenseImage', 'vehicleImage',
        'emergencyContact', 'isVerified', 'isActive',
      ];
      final done = fields.where((f) {
        final v = d[f];
        if (v == null || v == '') return false;
        if (f == 'isVerified' || f == 'isActive') return v == true;
        return true;
      }).length;
      return (done / fields.length) * 100;
    } catch (e) {
      return 0.0;
    }
  }

  
  Future<void> updateProfileCompletion(String userId, Map<String, dynamic> data) async {
    final defaults = {
      'isProfileComplete': false,
      'isRejected': false,
      'isApproved': false,
      'isVerified': false,
      'isActive': true,
      'userType': 'driver',
      'balance': 0.0,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    await _patch(userId, {...defaults, ...data});
  }

  Future<void> markProfileComplete(String userId) async {
    await _patch(userId, {
      'isProfileComplete': true,
      'isRejected': false,
      'rejectionReason': null,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  
  Future<bool> approveDriver(String userId, String adminId) async {
    try {
      return await _patch(userId, {
        'isApproved': true,
        'approvedAt': DateTime.now().toIso8601String(),
        'approvedBy': adminId,
        'isRejected': false,
        'rejectionReason': null,
        'status': 'approved',
        'updatedAt': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      logger.w('approveDriver: $e');
      return false;
    }
  }

  Future<bool> rejectDriver(String userId, String adminId, String reason) async {
    try {
      return await _patch(userId, {
        'isRejected': true,
        'rejectionReason': reason,
        'rejectedAt': DateTime.now().toIso8601String(),
        'rejectedBy': adminId,
        'isApproved': false,
        'status': 'rejected',
        'updatedAt': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      logger.w('rejectDriver: $e');
      return false;
    }
  }

  Future<bool> approveDriverProfile(String driverId, String adminId) =>
      approveDriver(driverId, adminId);

  Future<bool> rejectDriverProfile(String driverId, String adminId, String reason) =>
      rejectDriver(driverId, adminId, reason);

  
  Future<List<Map<String, dynamic>>> getPendingDrivers() => _query(
      {'isProfileComplete': true, 'isApproved': false, 'isRejected': false});

  Future<List<Map<String, dynamic>>> getApprovedDrivers() => _query({'isApproved': true});

  Future<List<Map<String, dynamic>>> getRejectedDrivers() => _query({'isRejected': true});

  Future<List<DriverProfileModel>> getPendingProfiles() async {
    final list = await getPendingDrivers();
    return list.map((d) => DriverProfileModel.fromMap(d, d['uid'] ?? d['_id'] ?? '')).toList();
  }

  Future<List<DriverProfileModel>> getApprovedProfiles() async {
    final list = await getApprovedDrivers();
    return list.map((d) => DriverProfileModel.fromMap(d, d['uid'] ?? d['_id'] ?? '')).toList();
  }

  Future<List<Map<String, dynamic>>> _query(Map<String, dynamic> extra) async {
    try {
      final res = await _api.request('POST', '/api/collections/users/query',
          body: {'filters': {'userType': 'driver', ...extra}, 'limit': 200});
      if (res['documents'] is List) {
        return List<Map<String, dynamic>>.from(res['documents']);
      }
      return [];
    } catch (e) {
      logger.w('_query: $e');
      return [];
    }
  }
}
 