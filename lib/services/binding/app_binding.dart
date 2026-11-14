import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/auth/user_management_service.dart';
import 'package:basra_taksi/services/chat_service/communication_service.dart';
import 'package:basra_taksi/services/chat_service/sound_service.dart';
import 'package:basra_taksi/services/vps_settings_service.dart';
import 'package:basra_taksi/services/image_service.dart';
import 'package:basra_taksi/services/sticker_upload_service.dart';
import 'package:get/get.dart';
import '../../core/location/unified_location_service.dart';
import '../../services/core_trip_service.dart';
import '../../services/socket_location_service.dart';
import '../../services/location_service.dart';
import '../../core/network/smart_sync_engine.dart';
import '../../services/app_settings_service.dart';
import '../../services/notification/notification_service.dart';
import '../../controllers/auth_controller.dart';
import '../../services/trip_services/vps_trip_handler.dart';
import '../../services/unified_api_service.dart';

class AppBindings extends Bindings {
  @override
  void dependencies() {
    logger.w('🚀 [BINDINGS] بدء تحميل Dependencies بالترتيب الصحيح...');

    Get.put(UnifiedApiService(), permanent: true);
    Get.put(LocationService(), permanent: true);
    Get.put(SocketLocationService(), permanent: true);
    Get.put(SmartSyncEngine(), permanent: true);
    logger.w('✅ Level 0: Core Infrastructure loaded');

    Get.put(ImageUploadService(), permanent: true);
    Get.put(AuthController(), permanent: true);
    Get.put(StickerUploadService(), permanent: true);
    logger.w('✅ Level 1: Auth & Image Service loaded');

    Get.put(MyMapController(), permanent: true);
    logger.w('✅ Level 2: Map Controller loaded');

    Get.put(CoreTripService(), permanent: true);
    Get.put(UnifiedLocationService(), permanent: true);

    Get.put(VpsTripHandler(), permanent: true);
    logger.w('✅ Level 3: Location & Trip Services loaded');

    Get.put(AppSettingsService(), permanent: true);
    Get.put(SoundService(), permanent: true);
    Get.put(NotificationService(), permanent: true);
    Get.put(CommunicationService(), permanent: true);

    Get.put(VpsSettingsService(), permanent: true);
    logger.w('✅ Level 4: App Services loaded');

    Get.put(TripController());
    Get.put(DriverController());
    Get.put(UserManagementService());
    logger.w('✅ Level 5: Feature Controllers loaded');

    logger.w('🎉 [BINDINGS] تم تحميل جميع Dependencies بنجاح!');
  }
}
