import 'dart:io';
import 'package:basra_taksi/utils/ui/image_error_handler.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:get/get.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/widgets/app_card.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/utils/ui/province_helper.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:screenshot/screenshot.dart';
import 'package:basra_taksi/services/notification/notification_service.dart';
import 'package:basra_taksi/services/backend_service.dart';
import 'package:basra_taksi/services/unified_location_tracker.dart';
import 'package:basra_taksi/views/common/chat_badge_button.dart';
import 'package:basra_taksi/views/shared/widgets/rush_fare_indicator.dart';
import 'package:basra_taksi/views/shared/widgets/trip_detail_row.dart';

import '../../utils/ui/iraqi_currency_helper.dart';

enum NavigationApp { googleMaps, waze }

class _SheetShell extends StatelessWidget {
  const _SheetShell({required this.child, this.padding, this.maxHeight});

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? maxHeight;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      constraints:
          maxHeight == null ? null : BoxConstraints(maxHeight: maxHeight!),
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: child,
    );
  }
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 4,
      decoration: BoxDecoration(
        color: context.palette.border,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

class TripTrackingSharedWidgets {
  static Widget buildUserInfoSectionExpanded({
    required UserModel? user,
    required String userType,
    required TripModel trip,
    required VoidCallback onChatPressed,
    required VoidCallback onCallPressed,
  }) {
    return Row(
      children: [
        ImageErrorHandler.buildUserImage(
          imageUrl: user?.profileImage,
          size: 60,
          isDriver: userType == UserType.driver.name,
          forceAppLogoForRider: userType == 'rider',
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                user?.name ??
                    (userType == UserType.driver.name ? 'السائق' : 'الراكب'),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(Icons.star, color: Colors.amber, size: 12),
                  const SizedBox(width: 4),
                  Text(
                    user?.rating != null && user!.rating! > 0
                        ? user.rating!.toStringAsFixed(1)
                        : 'جديد',
                    style: const TextStyle(
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        ChatBadgeButton(
          tripId: trip.id,
          onPressed: onChatPressed,
          color: Colors.blue,
        ),
        const SizedBox(width: 4),
        buildSmallActionButton(
          icon: Icons.phone,
          label: 'اتصال',
          color: Colors.green,
          onPressed: onCallPressed,
        ),
      ],
    );
  }

  static void showNavigationOptions(TripModel trip) {
    Get.bottomSheet(
      SafeArea(
        child: _SheetShell(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              const _SheetHandle(),
              const SizedBox(height: 12),
              const Text(
                'اختر تطبيق الملاحة',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.map, color: Colors.blue, size: 32),
                title: const Text('خرائط جوجل'),
                subtitle: const Text('فتح المسار في خرائط جوجل'),
                onTap: () {
                  Get.back();
                  _showDestinationOptions(trip, NavigationApp.googleMaps);
                },
              ),
              ListTile(
                leading:
                    const Icon(Icons.navigation, color: Colors.cyan, size: 32),
                title: const Text('Waze'),
                subtitle: const Text('فتح المسار في Waze'),
                onTap: () {
                  Get.back();
                  _showDestinationOptions(trip, NavigationApp.waze);
                },
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  static void _showDestinationOptions(TripModel trip, NavigationApp app) {
    final context = Get.context!;
    Get.bottomSheet(
      SafeArea(
        child: _SheetShell(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              const _SheetHandle(),
              const SizedBox(height: 12),
              const Text(
                'تحديد المسار إلى...',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.flag, color: Colors.green, size: 28),
                title: const Text('الانطلاق'),
                subtitle: Text(
                  trip.pickupLocation.address,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: context.palette.textSecondary),
                ),
                onTap: () {
                  Get.back();
                  if (app == NavigationApp.googleMaps) {
                    openGoogleMaps(trip, isPickup: true);
                  } else {
                    openWaze(trip, isPickup: true);
                  }
                },
              ),
              ListTile(
                leading:
                    const Icon(Icons.pin_drop, color: Colors.red, size: 28),
                title: const Text('الوصول'),
                subtitle: Text(
                  trip.destinationLocation.address,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: context.palette.textSecondary),
                ),
                onTap: () {
                  Get.back();
                  if (app == NavigationApp.googleMaps) {
                    openGoogleMaps(trip, isPickup: false);
                  } else {
                    openWaze(trip, isPickup: false);
                  }
                },
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  static Future<void> openGoogleMaps(TripModel trip,
      {bool isPickup = false}) async {
    final destLat = isPickup
        ? trip.pickupLocation.latLng.latitude
        : trip.destinationLocation.latLng.latitude;
    final destLng = isPickup
        ? trip.pickupLocation.latLng.longitude
        : trip.destinationLocation.latLng.longitude;

    String url;
    try {
      final loc = Get.find<UnifiedLocationTracker>().currentLocation.value;
      if (loc != null) {
        url =
            'https://www.google.com/maps/dir/?api=1&origin=${loc.latitude},${loc.longitude}&destination=$destLat,$destLng&travelmode=driving';
      } else {
        url =
            'https://www.google.com/maps/dir/?api=1&destination=$destLat,$destLng&travelmode=driving';
      }
    } catch (_) {
      url =
          'https://www.google.com/maps/dir/?api=1&destination=$destLat,$destLng&travelmode=driving';
    }

    if (await canLaunchUrl(Uri.parse(url))) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } else {
      Get.snackbar('خطأ', 'تعذر فتح خرائط جوجل',
          snackPosition: SnackPosition.TOP);
    }
  }

  static Future<void> openWaze(TripModel trip, {bool isPickup = false}) async {
    final destLat = isPickup
        ? trip.pickupLocation.latLng.latitude
        : trip.destinationLocation.latLng.latitude;
    final destLng = isPickup
        ? trip.pickupLocation.latLng.longitude
        : trip.destinationLocation.latLng.longitude;

    final url = 'https://waze.com/ul?ll=$destLat,$destLng&navigate=yes';

    if (await canLaunchUrl(Uri.parse(url))) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } else {
      Get.snackbar('خطأ', 'تعذر فتح Waze', snackPosition: SnackPosition.TOP);
    }
  }

  static Widget buildVehicleInfo(UserModel? driver) {
    return AppCard(
      padding: EdgeInsets.zero,
      radius: 12,
      elevated: false,
      child: Builder(
        builder: (context) => Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 4.0),
          leading:
              Icon(Icons.directions_car_filled, color: Colors.blue.shade700),
          title: const Text(
            'معلومات السيارة',   
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
          children: [
            Column(
              children: [
                const SizedBox(height: 4),
                buildInfoRow(context: context, icon: Icons.directions_car,
                  label: 'نوع السيارة',
                  value: driver?.vehicleModel ?? 'غير محدد',
                ),
                const SizedBox(height: 8),
                buildInfoRow(context: context, icon: Icons.palette,
                  label: 'اللون',
                  value: driver?.vehicleColor ?? 'غير محدد',
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.confirmation_number,
                        size: 18, color: Colors.blue.shade600),
                    const SizedBox(width: 8),
                    Text(
                      'رقم اللوحة:',
                      style:
                          TextStyle(color: context.palette.textSecondary, fontSize: 13),
                    ),
                    const Spacer(),
                    buildVehiclePlate(context, (driver!.plateNumber != null &&
                              driver.plateNumber!.isNotEmpty)
                          ? driver.plateNumber!
                          : (driver.provinceCode ?? ''),
                      driver.provinceName ?? "بغداد",
                      letter: driver.plateLetter,
                      provinceCode: driver.provinceCode,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        ),
      ),
    );
  }

  static Widget _buildCompactVehicleInfo(BuildContext context, UserModel driver) {
    final plateDigits =
        (driver.plateNumber != null && driver.plateNumber!.isNotEmpty)
            ? driver.plateNumber!
            : (driver.provinceCode ?? "");

    final plateChar = driver.plateLetter ?? "";

    return AppCard(
      padding: const EdgeInsets.all(10),
      radius: 10,
      elevated: false,
      child: Row(
        children: [
          Icon(Icons.directions_car, size: 20, color: Colors.blue.shade700),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${driver.vehicleModel ?? "غير محدد"} - ${driver.vehicleColor ?? "غير محدد"}',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                const SizedBox(height: 4),
                if (plateDigits.isNotEmpty)
                  buildVehiclePlate(context, plateDigits,
                    driver.provinceName ?? "",
                    letter: plateChar,
                    provinceCode: driver.provinceCode,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget buildVehiclePlate(BuildContext context, String plateNumber, String provinceName,
      {String? letter, String? provinceCode}) {
    return Container(
      decoration: BoxDecoration(
        // Real-plate look: always white with black text/border (light & dark mode).
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.black, width: 2),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(color: Colors.black),
        child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.rtl,
        children: [
          Container(
            width: 60,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 2),
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(color: Colors.black, width: 1),
              ),
            ),
            child: Text(
              plateNumber,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Container(
            width: 25,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 2),
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(color: Colors.black, width: 1),
              ),
            ),
            child: Text(
              (letter ?? '').toUpperCase(),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Container(
            width: 60,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  provinceName,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
        ),
      ),
    );
  }

  Widget buildCancellationButton(TripModel trip, {bool isDriver = false}) {
    final canCancel = isDriver
        ? (trip.status == TripStatus.pending ||
            trip.status == TripStatus.accepted ||
            trip.status == TripStatus.driverArrived)
        : (trip.status == TripStatus.pending ||
            trip.status == TripStatus.accepted ||
            trip.status == TripStatus.driverArrived);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TripTrackingSharedWidgets.buildSmallActionButton(
          icon: canCancel ? Icons.cancel_outlined : Icons.help_outline,
          label: canCancel ? 'إلغاء الرحلة' : 'طلب مساعدة',
          color: canCancel
              ? const Color.fromARGB(255, 185, 15, 3)
              : const Color.fromARGB(255, 2, 99, 179),
          onPressed: () {
            if (canCancel) {
              if (isDriver) {
                showDriverCancelReasons(trip);
              } else {
                showRiderCancelReasons(trip);
              }
            } else {
              Get.snackbar(
                'المساعدة',
                'يمكنك التواصل مع خدمة العملاء للمساعدة',
                snackPosition: SnackPosition.BOTTOM,
                backgroundColor: Colors.blue,
                colorText: Colors.white,
              );
            }
          },
        ),
      ],
    );
  }

  void showDriverCancelReasons(TripModel trip) {
    final reasons = [
      'الراكب لا يرد على الهاتف',
      'الموقع بعيد جداً',
      'ظرف طارئ',
      'الراكب طلب الإلغاء',
      'معلومات الراكب غير صحيحة',
      'عطل في السيارة',
      'أسباب أخرى',
    ];

    Get.bottomSheet(
      _SheetShell(
        maxHeight: Get.height * 0.6,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              const _SheetHandle(),
              const SizedBox(height: 12),
              const Text('سبب الإلغاء',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  physics: const BouncingScrollPhysics(),
                  itemCount: reasons.length,
                  itemBuilder: (context, index) {
                    return ListTile(
                      leading: const Icon(Icons.cancel, color: Colors.red),
                      title: Text(reasons[index]),
                      onTap: () async {
                        if (Get.isBottomSheetOpen ?? false) {
                          Get.back();
                        }

                        await Future.delayed(const Duration(milliseconds: 200));

                        final currentTrip = trip;

                        if (currentTrip.status != TripStatus.accepted &&
                            currentTrip.status != TripStatus.driverArrived) {
                          logger.w(
                              '⚠️ لا يمكن إلغاء الرحلة في المرحلة الحالية: ${currentTrip.status}');
                          Get.snackbar(
                            'تنبيه',
                            'لا يمكن إلغاء الرحلة في هذه المرحلة',
                            backgroundColor: Colors.orange,
                            colorText: Colors.white,
                            snackPosition: SnackPosition.TOP,
                          );
                          return;
                        }

                        try {
                          final tripController = Get.find<TripController>();

                          if (Get.isRegistered<DriverController>()) {
                            Get.find<DriverController>().isSelfCancelling =
                                true;
                          }

                          logger.i('🔄 بدء عملية إلغاء الرحلة من السائق...');
                          logger.i(
                              '📌 حالة الرحلة الحالية: ${currentTrip.status.name}');
                          await tripController.cancelTrip(
                              tripId: currentTrip.id,
                              reason: reasons[index],
                              byDriver: true,
                              knownStatus: currentTrip.status.name);
                          logger.i('✅ تم إلغاء الرحلة بنجاح من قبل السائق');
                        } catch (e) {
                          logger.e('❌ خطأ في إلغاء الرحلة: $e');
                          Get.snackbar(
                            'خطأ',
                            'فشل إلغاء الرحلة. يرجى المحاولة مرة أخرى',
                            backgroundColor: Colors.red,
                            colorText: Colors.white,
                            snackPosition: SnackPosition.TOP,
                            duration: const Duration(seconds: 3),
                          );
                        }
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
      isDismissible: true,
      enableDrag: true,
    );
  }

  void showRiderCancelReasons(TripModel trip) {
    final reasons = [
      'السائق بعيد',
      'غيرت رأيي',
      'السائق لا يتحرك نحو نقطة الانطلاق',
      'السائق طلب إلغاء الرحلة',
      'السائق لا يجيب أو غير متوفر',
      'السائق طلب دفعاً نقدياً',
      'أريد تعديل تفاصيل الرحلة',
      'سأستخدم خدمة أخرى',
      'الكابتن لا يملك صورة',
      'لم يظهر رقم السيارة في التطبيق',
      'معلومات السائق غير مطابقة',
      'أسباب أخرى',
    ];

    Get.bottomSheet(
      _SheetShell(
        maxHeight: Get.height * 0.6,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              const _SheetHandle(),
              const SizedBox(height: 12),
              const Text('سبب الإلغاء',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  physics: const BouncingScrollPhysics(),
                  itemCount: reasons.length,
                  itemBuilder: (context, index) {
                    return ListTile(
                      leading: const Icon(Icons.cancel, color: Colors.red),
                      title: Text(reasons[index]),
                      onTap: () async {
                        if (Get.isBottomSheetOpen ?? false) {
                          Get.back();
                        }

                        await Future.delayed(const Duration(milliseconds: 100));

                        try {
                          await tripController.cancelTrip(
                              tripId: trip.id,
                              reason: reasons[index],
                              byDriver: false,
                              knownStatus: trip.status.name);
                          logger.i('✅ تم إلغاء الرحلة بنجاح من قبل الراكب');
                        } catch (e) {
                          logger.e('❌ خطأ في إلغاء الرحلة: $e');
                          Get.snackbar(
                            'خطأ',
                            'فشل إلغاء الرحلة. يرجى المحاولة مرة أخرى',
                            backgroundColor: Colors.red,
                            colorText: Colors.white,
                            snackPosition: SnackPosition.TOP,
                          );
                        }
                      },
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ),
      isDismissible: true,
      enableDrag: true,
    );
  }

  Widget buildExpandableDetails({required BuildContext context, 
    required TripModel trip,
    required ValueNotifier<bool> isExpandedNotifier,
    bool showTripPaths = false,
    bool isDriver = false,
  }) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(top: 8),
        leading:
            Icon(Icons.info_outline, color: Colors.blue.shade700, size: 22),
        title: const Text(
          'تفاصيل إضافية',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        onExpansionChanged: (expanded) {
          isExpandedNotifier.value = expanded;
        },
        children: [
          TripTrackingSharedWidgets.buildDetailRow(
            icon: Icons.straighten,
            label: 'المسافة الكلية',
            value: '${trip.distance.toStringAsFixed(1)} كم',
            color: Colors.blue,
          ),
          const SizedBox(height: 6),
          TripTrackingSharedWidgets.buildDetailRow(
              icon: Icons.access_time,
              label: 'الوقت المتوقع',
              value: '${trip.estimatedDuration.toStringAsFixed(0)} دقيقة',
              color: Colors.orange),
          const SizedBox(height: 6),
          TripTrackingSharedWidgets.buildDetailRow(
              icon: Icons.repeat,
              label: 'نوع الرحلة',
              value: trip.isRoundTrip ? 'رحلة ذهاب وعودة' : 'رحلة ذهاب فقط',
              color: Colors.orange),
          const SizedBox(height: 6),
          RushFareIndicator(trip: trip, isDriver: isDriver),
          if ((trip.discountAmount ?? 0) > 0 &&
              (trip.status == TripStatus.accepted ||
                  trip.status == TripStatus.driverArrived ||
                  trip.status == TripStatus.inProgress)) ...[
            const SizedBox(height: 6),
            Builder(builder: (context) {
              final double origFare =
                  ((trip.originalFare != null && trip.originalFare! > 0)
                      ? trip.originalFare!
                      : trip.fare + (trip.discountAmount ?? 0));
              final double origRounded =
                  IraqiCurrencyHelper.roundUpTo250(origFare);
              final double cashRounded =
                  IraqiCurrencyHelper.roundUpTo250(trip.fare);
              final double walletRounded =
                  IraqiCurrencyHelper.roundUpTo250(trip.discountAmount ?? 0);
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [context.tintOf(Colors.green), context.tintOf(Colors.blue)],
                    begin: AlignmentDirectional.centerStart,
                    end: AlignmentDirectional.centerEnd,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.green.shade300, width: 1.2),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      Icon(Icons.local_offer,
                          color: Colors.green.shade700, size: 14),
                      const SizedBox(width: 5),
                      Text(
                        'كود خصم: ${trip.discountCode ?? ""}',
                        style: TextStyle(
                            fontSize: 11, color: context.palette.textSecondary),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('الأجرة الكلية:',
                            style: TextStyle(
                                fontSize: 12, color: context.palette.textSecondary)),
                        Text(
                          '$origRounded د.ع',
                          style: TextStyle(
                            fontSize: 13,
                            color: context.palette.textDisabled,
                            decoration: TextDecoration.lineThrough,
                            decorationColor: Colors.red.shade400,
                            decorationThickness: 2,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.payments_outlined,
                              size: 13, color: Colors.orange.shade700),
                          const SizedBox(width: 4),
                          Text('تحصيل نقدي من الراكب:',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: context.inkOf(Colors.orange, 800),
                                  fontWeight: FontWeight.w600)),
                        ]),
                        Text('$cashRounded د.ع',
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: context.inkOf(Colors.orange, 800))),
                      ],
                    ),
                    const SizedBox(height: 4),
                    if (isDriver)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.account_balance_wallet,
                                size: 13, color: Colors.blue.shade700),
                            const SizedBox(width: 4),
                            Text('تعويض مضمون لمحفظتك:',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.blue.shade700,
                                    fontWeight: FontWeight.w600)),
                          ]),
                          Text('+ $walletRounded د.ع',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.blue.shade700)),
                        ],
                      ),
                  ],
                ),
              );
            }),
          ],
          if (trip.newFare != null && trip.newFare! < trip.fare) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.green.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.discount, color: Colors.green, size: 15),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'خصم',
                      style:
                          TextStyle(fontSize: 13, color: context.palette.textSecondary),
                    ),
                  ),
                  Text(
                    '${(trip.fare - trip.newFare!).toStringAsFixed(0)} د.ع',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: Colors.green,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (trip.paymentMethod != null) ...[
            const SizedBox(height: 6),
            TripTrackingSharedWidgets.buildDetailRow(
              icon: trip.paymentMethod == 'cash'
                  ? Icons.payments
                  : Icons.credit_card,
              label: 'طريقة الدفع',
              value: trip.paymentMethod == 'cash' ? 'نقداً' : 'إلكتروني',
              color: Colors.purple,
            ),
          ],
          if ((trip.waitingTime) > 0) ...[
            const SizedBox(height: 6),
            TripTrackingSharedWidgets.buildDetailRow(
              icon: Icons.timer,
              label: 'وقت الانتظار',
              value: '${(trip.waitingTime).toStringAsFixed(0)} دقيقة',
              color: Colors.amber.shade700,
            ),
          ],
          const SizedBox(height: 10),
          buildTripPathsDetails(context, trip),
        ],
      ),
    );
  }

  static Widget buildUserInfoSection({required BuildContext context, 
    required UserModel? user,
    required String userType,
    required TripModel trip,
    required VoidCallback onChatPressed,
    required VoidCallback onCallPressed,
  }) {
    return Column(
      children: [
        Row(
          children: [
            ImageErrorHandler.buildUserImage(
              imageUrl: user?.profileImage,
              size: 60,
              isDriver: userType == UserType.driver.name,
              forceAppLogoForRider: userType == 'rider',
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user?.name ??
                        (userType == UserType.driver.name ? 'السائق' : 'الراكب'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
                  ),
                  if (user?.phone != null)
                    Text(
                      user!.phone,
                      style: TextStyle(
                        fontSize: 13,
                        color: context.palette.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            ChatBadgeButton(
              tripId: trip.id,
              onPressed: onChatPressed,
              color: Colors.blue,
            ),
            const SizedBox(width: 4),
            buildSmallActionButton(
              icon: Icons.phone,
              label: 'اتصال',
              color: Colors.green,
              onPressed: onCallPressed,
            ),
          ],
        ),
        if (userType == UserType.driver.name && user != null) ...[
          const SizedBox(height: 12),
          _buildCompactVehicleInfo(context, user),
        ],
      ],
    );
  }

  static Widget buildInfoRow({required BuildContext context, 
    required IconData icon,
    required String label,
    required String value,
    bool isHighlighted = false,
  }) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Colors.blue.shade600),
        const SizedBox(width: 8),
        Text(
          '$label: ',
          style: TextStyle(color: context.palette.textSecondary, fontSize: 13),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              fontWeight: isHighlighted ? FontWeight.bold : FontWeight.normal,
              fontSize: isHighlighted ? 15 : 14,
              color: isHighlighted ? context.inkOf(Colors.blue, 800) : null,
            ),
          ),
        ),
      ],
    );
  }

  static Widget buildSmallActionButton({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onPressed,
    int badgeCount = 0,
    bool showBadge = false,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            IconButton(
              onPressed: onPressed,
              icon: Icon(icon),
              color: color,
              iconSize: 20,
              style: IconButton.styleFrom(
                backgroundColor: color.withValues(alpha: 0.2),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
                padding: const EdgeInsets.all(1),
              ),
            ),
            if (showBadge && badgeCount > 0)
              PositionedDirectional(
                start: 0,
                top: 0,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.red,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 18,
                    minHeight: 18,
                  ),
                  child: Text(
                    badgeCount > 9 ? '9+' : '$badgeCount',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: color,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  static Widget buildTripPathsDetails(BuildContext context, TripModel trip) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 0),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color.fromARGB(255, 184, 164, 13),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withValues(alpha: 0.15),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
        border: Border.all(color: context.palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.flag, size: 18, color: Colors.green.shade700),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'انطلاق: ${trip.pickupLocation.address}',
                  style: TextStyle(fontSize: 12, color: context.palette.textPrimary),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.pin_drop, size: 18, color: Colors.red.shade700),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'وصول: ${trip.destinationLocation.address}',
                  style: TextStyle(fontSize: 12, color: context.palette.textPrimary),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (trip.additionalStops.isNotEmpty)
            ...trip.additionalStops.map((stop) => Padding(
                  padding: const EdgeInsetsDirectional.only(top: 4, end: 26),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.location_on,
                          size: 18, color: Colors.orange),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'وصول ${stop.stopNumber}: ${stop.address}',
                          style: TextStyle(
                              fontSize: 12, color: context.palette.textPrimary),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                )),
        ],
      ),
    );
  }

  static void openChat({
    required TripModel trip,
    required String otherUserId,
    required String otherUserName,
    required String currentUserType,
  }) {
    final notifService = Get.find<NotificationService>();
    notifService.setOpenChatId('chat_${trip.id}');

    Get.toNamed(
      AppRoutes.CHAT,
      arguments: {
        'otherUserId': otherUserId,
        'otherUserName': otherUserName,
        'tripId': trip.id,
        'currentUserType': currentUserType,
      },
    )?.then((_) {
      notifService.setOpenChatId(null);
    });
  }

  static void showCallOptions(String? phoneNumber) {
    if (phoneNumber == null || phoneNumber.isEmpty) {
      Get.snackbar('خطأ', 'رقم الهاتف غير متاح',
          backgroundColor: Colors.red, colorText: Colors.white);
      return;
    }

    Get.bottomSheet(
      SafeArea(
        child: _SheetShell(
          padding: const EdgeInsets.all(16),
          child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.phone, color: Colors.blue),
              title: const Text('الاتصال عبر الهاتف'),
              onTap: () {
                Get.back();
                makePhoneCall(phoneNumber);
              },
            ),
            ListTile(
              leading: Image.asset("assets/images/whatsapp.png",
                  width: 32, height: 32),
              title: const Text('الاتصال عبر واتساب'),
              onTap: () {
                Get.back();
                openWhatsApp(phoneNumber);
              },
            ),
          ],
        ),
        ),
      ),
    );
  }

  static Future<void> makePhoneCall(String? phoneNumber) async {
    if (phoneNumber == null || phoneNumber.isEmpty) {
      Get.snackbar('خطأ', 'رقم الهاتف غير متاح',
          backgroundColor: Colors.red, colorText: Colors.white);
      return;
    }

    final url = 'tel:$phoneNumber';
    if (await canLaunchUrl(Uri.parse(url))) {
      await launchUrl(Uri.parse(url));
    } else {
      Get.snackbar('خطأ', 'تعذر إجراء الاتصال',
          snackPosition: SnackPosition.BOTTOM);
    }
  }

  static Future<void> openWhatsApp(String phone) async {
    String cleanPhone =
        phone.replaceAll(' ', '').replaceAll('+', '').replaceAll('-', '');

    if (!cleanPhone.startsWith('964')) {
      if (cleanPhone.startsWith('0')) {
        cleanPhone = cleanPhone.substring(1);
      }
      cleanPhone = '964$cleanPhone';
    }

    final url = 'https://wa.me/$cleanPhone';
    if (await canLaunchUrl(Uri.parse(url))) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } else {
      Get.snackbar('خطأ', 'تعذر فتح واتساب',
          snackPosition: SnackPosition.BOTTOM);
    }
  }

  static Widget buildDetailRow({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return TripDetailRow(icon: icon, label: label, value: value, color: color);
  }

  static IconData getStatusIcon(TripStatus status) {
    switch (status) {
      case TripStatus.pending:
      case TripStatus.accepted:
        return Icons.directions_car;
      case TripStatus.driverArrived:
        return Icons.location_on;
      case TripStatus.inProgress:
        return Icons.route;
      case TripStatus.completed:
        return Icons.check_circle;
      case TripStatus.cancelled:
        return Icons.cancel;
      default:
        return Icons.info;
    }
  }

  static Color getStatusColor(TripStatus status) {
    switch (status) {
      case TripStatus.accepted:
        return Colors.blue.shade600;
      case TripStatus.driverArrived:
        return Colors.orange.shade600;
      case TripStatus.inProgress:
        return Colors.green.shade600;
      case TripStatus.completed:
        return Colors.green.shade800;
      case TripStatus.cancelled:
        return Colors.red.shade600;
      default:
        return Colors.grey;
    }
  }

  static String getStatusText(TripStatus status) {
    switch (status) {
      case TripStatus.pending:
      case TripStatus.accepted:
        return 'السائق في الطريق إليك';
      case TripStatus.driverArrived:
        return 'السائق وصل!';
      case TripStatus.inProgress:
        return 'في الطريق إلى الوجهة';
      case TripStatus.completed:
        return 'تم الوصول بنجاح';
      case TripStatus.cancelled:
        return 'تم إلغاء الرحلة';
      default:
        return 'جاري التحديث...';
    }
  }

  static String getStatusDescription(TripStatus status) {
    switch (status) {
      case TripStatus.pending:
      case TripStatus.accepted:
        return 'يرجى الانتظار في مكانك';
      case TripStatus.driverArrived:
        return 'السائق ينتظرك الآن';
      case TripStatus.inProgress:
        return 'استرخِ واستمتع بالرحلة';
      case TripStatus.completed:
        return 'شكراً لاستخدامك تطبيقنا';
      case TripStatus.cancelled:
        return 'يمكنك طلب رحلة جديدة';
      default:
        return '';
    }
  }

  static Future<void> callNumber(String phone) async {
    final url = 'tel:$phone';
    if (await canLaunchUrl(Uri.parse(url))) {
      await launchUrl(Uri.parse(url));
    } else {
      Get.snackbar('خطأ', 'تعذر الاتصال بالرقم',
          snackPosition: SnackPosition.BOTTOM);
    }
  }

  static Future<void> shareTripWithScreenshot(
    TripModel trip,
    ScreenshotController screenshotController,
    MapController mapController,
  ) async {
    try {
      Get.dialog(
        const Center(child: CircularProgressIndicator()),
        barrierDismissible: false,
      );

      // Preferred: a live-tracking link (anyone can follow the car on a map). Falls back to the map image.
      final link = await BackendService().createTripShareLink(trip.id);
      if (link != null) {
        Get.back();
        try {
          await Share.share(_buildShareMessage(trip, link: link));
        } catch (e) {
          logger.e('❌ فشل مشاركة رابط الرحلة: $e');
          Get.snackbar('خطأ', 'حدث خطأ أثناء مشاركة الرحلة',
              backgroundColor: Colors.red, colorText: Colors.white);
        }
        return;
      }

      final prevCenter = mapController.camera.center;
      final prevZoom = mapController.camera.zoom;
      await _fitMapBounds(trip, mapController);

      await Future.delayed(const Duration(milliseconds: 200));

      try {
        await mapController.mapEventStream
            .firstWhere((event) => event is MapEventMoveEnd)
            .timeout(const Duration(seconds: 1));
      } catch (_) {
        await Future.delayed(const Duration(milliseconds: 500));
      }

      final imageBytes = await screenshotController.capture(
        delay: const Duration(milliseconds: 900),
      );
      mapController.move(prevCenter, prevZoom);

      Get.back();

      if (imageBytes == null) {
        Get.snackbar(
          'خطأ',
          'تعذر أخذ لقطة الشاشة',
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
        return;
      }

      final directory = await getTemporaryDirectory();
      final imagePath = '${directory.path}/trip_${trip.id}.png';
      final imageFile = File(imagePath);
      await imageFile.writeAsBytes(imageBytes);

      final message = _buildShareMessage(trip);

      await Share.shareXFiles([XFile(imageFile.path)], text: message);

      if (await imageFile.exists()) await imageFile.delete();
    } catch (e) {
      Get.back();
      logger.e('❌ خطأ في مشاركة لقطة الرحلة: $e');
      Get.snackbar(
        'خطأ',
        'حدث خطأ أثناء مشاركة الرحلة',
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  static String _buildShareMessage(TripModel trip, {String? link}) {
    final d = trip.driver;
    final vehicleInfo = d != null
        ? '\nالسيارة: ${d.vehicleModel ?? ""} ${d.vehicleColor ?? ""}'
            '\nاللوحة: ${d.plateNumber ?? ""} ${d.plateLetter ?? ""} ${d.provinceName ?? ""}'
        : '';

    // The live link page shows route + car position only, so the driver's phone is not put in the text.
    if (link != null) {
      return '🚖 تابع رحلتي مباشرة على الخريطة:\n$link\n\n'
          'من: ${trip.pickupLocation.address}\n'
          'إلى: ${trip.destinationLocation.address}\n\n'
          'السائق: ${d?.name ?? 'غير متوفر'}$vehicleInfo';
    }

    return '''
🚖 رحلة تاكسي البصرة

من: ${trip.pickupLocation.address}
إلى: ${trip.destinationLocation.address}

السائق: ${d?.name ?? 'غير متوفر'}
الهاتف: ${d?.phone ?? 'غير متوفر'}$vehicleInfo
التكلفة: ${trip.fare.toStringAsFixed(0)} د.ع

رقم الرحلة: #${trip.id}
''';
  }

  static Future<void> _fitMapBounds(
      TripModel trip, MapController mapController) async {
    final liveDriver = Get.isRegistered<MyMapController>()
        ? Get.find<MyMapController>().driverLocation.value
        : null;
    final points = [
      trip.pickupLocation.latLng,
      trip.destinationLocation.latLng,
      ...trip.additionalStops.map((s) => s.location),
      if (liveDriver != null)
        liveDriver
      else if (trip.driver?.currentLatitude != null &&
          trip.driver?.currentLongitude != null)
        LatLng(trip.driver!.currentLatitude!, trip.driver!.currentLongitude!),
    ];

    if (points.isEmpty) return;

    double minLat = points.first.latitude;
    double maxLat = points.first.latitude;
    double minLng = points.first.longitude;
    double maxLng = points.first.longitude;

    for (final point in points) {
      if (point.latitude < minLat) minLat = point.latitude;
      if (point.latitude > maxLat) maxLat = point.latitude;
      if (point.longitude < minLng) minLng = point.longitude;
      if (point.longitude > maxLng) maxLng = point.longitude;
    }

    final latPadding = (maxLat - minLat) * 0.25;
    final lngPadding = (maxLng - minLng) * 0.25;

    final bounds = LatLngBounds(
      LatLng(minLat - latPadding, minLng - lngPadding),
      LatLng(maxLat + latPadding, maxLng + lngPadding),
    );

    // Only the map is captured (no bottom panel / buttons), so plain symmetric padding keeps every pin inside the image.
    final camera = CameraFit.bounds(
      bounds: bounds,
      padding: const EdgeInsets.fromLTRB(70, 110, 70, 110),
      maxZoom: 16,
    );

    mapController.fitCamera(camera);
  }

  static String getProvinceInfo(UserModel? driver) {
    if (driver?.provinceCode != null) {
      return '${ProvinceHelper.getProvinceName(driver!.provinceCode!)} (${driver.provinceCode})';
    } else if (driver?.provinceName != null) {
      return driver!.provinceName!;
    }
    return 'غير محدد';
  }

  final mapController = Get.find<MyMapController>();
  late final tripController = Get.find<TripController>();
  final authController = Get.find<AuthController>();
  final MapController flutterMapController = MapController();

  void showEnhancedRatingDialog(TripModel trip) {
    double rating = 5.0;
    final commentController = TextEditingController();
    List<String> selectedReasons = [];

    final Map<int, List<String>> ratingReasons = {
      5: ['سلوك جيد', 'الالتزام بالمواعيد', 'نظيفة', 'حافظ على السيارة نظيفة'],
      4: ['جيد', 'مقبول', 'وصلنا بأمان'],
      3: ['متوسط', 'القيادة سريعة', 'تأخر قليلاً'],
      2: ['غير مهذب', 'قيادة خطرة', 'طريق خاطئ', 'سيارة غير نظيفة'],
      1: ['سيء جداً', 'قيادة متهورة', 'غير محترم', 'رفض تشغيل العداد'],
    };

    showDialog(
      context: Get.context!,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final currentReasons = ratingReasons[rating.toInt()] ?? [];

          return AlertDialog(
            title: const Text('قيّم رحلتك'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('كيف كانت تجربتك؟',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (i) {
                      return IconButton(
                        icon: Icon(
                          i < rating ? Icons.star : Icons.star_border,
                          color: Colors.amber,
                          size: 40,
                        ),
                        onPressed: () {
                          setState(() {
                            rating = (i + 1).toDouble();
                            selectedReasons.clear();
                          });
                        },
                      );
                    }),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    getRatingText(rating),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: getRatingColor(rating),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (currentReasons.isNotEmpty) ...[
                    const Text('نقاط جيدة:',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: currentReasons.map((reason) {
                        final isSelected = selectedReasons.contains(reason);
                        return FilterChip(
                          label: Text(reason),
                          selected: isSelected,
                          onSelected: (selected) {
                            setState(() {
                              if (selected) {
                                selectedReasons.add(reason);
                              } else {
                                selectedReasons.remove(reason);
                              }
                            });
                          },
                          selectedColor: Colors.blue.shade100,
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextField(
                    controller: commentController,
                    decoration: const InputDecoration(
                      labelText: 'تعليق (اختياري)',
                      border: OutlineInputBorder(),
                      hintText: 'أخبرنا المزيد عن تجربتك...',
                    ),
                    maxLines: 3,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  Get.offNamed(AppRoutes.RIDER_HOME);
                },
                child: const Text('تخطي'),
              ),
              ElevatedButton(
                onPressed: () async {
                  Navigator.pop(context);

                  String finalComment = commentController.text.trim();
                  if (selectedReasons.isNotEmpty) {
                    finalComment =
                        '${selectedReasons.join(', ')}${finalComment.isNotEmpty ? '\n$finalComment' : ''}';
                  }

                  await tripController.rateTrip(
                    trip.id,
                    rating,
                    finalComment.isEmpty ? null : finalComment,
                  );

                  Get.offNamed(AppRoutes.RIDER_HOME);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.blue,
                ),
                child: const Text('إرسال التقييم'),
              ),
            ],
          );
        },
      ),
    );
  }

  String getRatingText(double rating) {
    if (rating >= 5) return 'جيد جداً';
    if (rating >= 4) return 'جيد';
    if (rating >= 3) return 'مقبول';
    if (rating >= 2) return 'سيء';
    return 'سيء جداً';
  }

  Color getRatingColor(double rating) {
    if (rating >= 4) return Colors.green;
    if (rating >= 3) return Colors.orange;
    return Colors.red;
  }

  IconData getServiceIcon(RiderType? type) {
    if (type == null) return Icons.local_taxi;
    switch (type) {
      case RiderType.regularTaxi:
        return Icons.local_taxi;
      case RiderType.delivery:
        return Icons.restaurant_menu;
      case RiderType.lineService:
        return Icons.route;
      case RiderType.external:
        return Icons.link;
    }
  }

  String getServiceName(RiderType type) {
    switch (type) {
      case RiderType.regularTaxi:
        return 'طلب تاكسي';
      case RiderType.delivery:
        return 'طلب توصيل';
      case RiderType.lineService:
        return 'طلب خط';
      case RiderType.external:
        return 'خدمة خارجية';
    }
  }
}
