import 'package:basra_taksi/services/backend_service.dart';
import 'package:get/get.dart';
import 'package:logger/logger.dart';
import 'package:basra_taksi/models/user_model.dart';

class UserManagementService extends GetxService {
  final BackendService _backend = BackendService();
  final Logger _logger = Logger();

  final Rx<UserModel?> currentRider = Rx<UserModel?>(null);
  final Rx<UserModel?> currentDriver = Rx<UserModel?>(null);
  final RxBool isLoading = false.obs;

  Future<UserModel?> createRider({
    required String id,
    required String name,
    required String phone,
    required String email,
    String? profileImage,
    String? fcmToken,
  }) async {
    try {
      isLoading.value = true;

      final rider = UserModel(
        id: id,
        name: name,
        phone: phone,
        email: email,
        profileImage: profileImage,
        createdAt: DateTime.now(),
        fcmToken: fcmToken,
        userType: UserType.rider,
      );

      final riderData = rider.toMap();
      riderData['uid'] = id;
      riderData['userType'] = 'rider';

      final success = await _backend.saveUser(riderData);

      if (success) {
        currentRider.value = rider;
        return rider;
      }

      _logger.e('فشل إنشاء الراكب على VPS');
      return null;
    } catch (e) {
      _logger.e('خطأ في إنشاء راكب: $e');
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<UserModel?> getRider(String riderId) async {
    try {
      final data = await _backend.getUser(riderId);

      if (data != null && data['userType'] == 'rider') {
        final rider = UserModel.fromMap(data);
        currentRider.value = rider;
        return rider;
      }
      return null;
    } catch (e) {
      _logger.e('خطأ في جلب بيانات راكب: $e');
      return null;
    }
  }

  Future<UserModel?> createDriver({
    required String id,
    required String name,
    required String phone,
    required String email,
    String? profileImage,
    String? fcmToken,
  }) async {
    try {
      isLoading.value = true;

      final driver = UserModel(
        id: id,
        name: name,
        phone: phone,
        email: email,
        profileImage: profileImage,
        createdAt: DateTime.now(),
        fcmToken: fcmToken,
        driverStatus: DriverStatus.pending,
        userType: UserType.driver,
      );

      final driverData = driver.toMap();
      driverData['uid'] = id;
      driverData['userType'] = 'driver';

      final success = await _backend.saveUser(driverData);

      if (success) {
        currentDriver.value = driver;
        return driver;
      }

      _logger.e('فشل إنشاء السائق على VPS');
      return null;
    } catch (e) {
      _logger.e('خطأ في إنشاء سائق: $e');
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<UserModel?> getDriver(String driverId) async {
    try {
      final data = await _backend.getUser(driverId);

      if (data != null && data['userType'] == UserType.driver.name) {
        final driver = UserModel.fromMap(data);
        currentDriver.value = driver;
        return driver;
      }
      return null;
    } catch (e) {
      _logger.e('خطأ في جلب بيانات سائق: $e');
      return null;
    }
  }

  Future<bool> updateDriver(String driverId, Map<String, dynamic> data) async {
    try {
      final success = await _backend.updateUser(driverId, data);
      if (success) {
        _logger.i('تم تحديث بيانات السائق: $driverId');
      }
      return success;
    } catch (e) {
      _logger.e('خطأ في تحديث بيانات السائق: $e');
      return false;
    }
  }

  Future<bool> updateRider(String riderId, Map<String, dynamic> data) async {
    try {
      final success = await _backend.updateUser(riderId, data);
      if (success) {
        _logger.i('تم تحديث بيانات الراكب: $riderId');
      }
      return success;
    } catch (e) {
      _logger.e('خطأ في تحديث بيانات الراكب: $e');
      return false;
    }
  }
}
