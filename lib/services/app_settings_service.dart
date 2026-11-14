import 'dart:async';
import 'package:basra_taksi/main.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../models/app_settings_model.dart';
import '../services/unified_api_service.dart';
import '../utils/ui/iraqi_currency_helper.dart';

class AppSettingsService extends GetxService {
  static AppSettingsService get to => Get.find();

  final _api = UnifiedApiService.to;

  final Rx<AppSettingsModel?> currentSettings = Rx<AppSettingsModel?>(null);
  final RxBool isUpdating = false.obs;
  final RxBool isSettingsLoaded = false.obs;
  final RxBool isLoading = true.obs;

  Timer? _settingsPollingTimer;

  @override
  void onInit() {
    super.onInit();
    _loadSettings();
    _startPolling();
  }

  Future<void> _loadSettings() async {
    try {
      final settings = await _api.getAppSettings();
      if (settings != null) {
        currentSettings.value = AppSettingsModel.fromMap(settings);
        isSettingsLoaded.value = true;
        isLoading.value = false;
        logger.w('✅ Settings loaded successfully');
      } else {
        currentSettings.value = _getDefaultSettings();
        isSettingsLoaded.value = true;
        isLoading.value = false;
        logger.w('⚠️ Using default settings');
      }
    } catch (e) {
      logger.w('❌ Error loading settings: $e');
      currentSettings.value = _getDefaultSettings();
      isSettingsLoaded.value = true;
      isLoading.value = false;
    }
  }

  AppSettingsModel _getDefaultSettings() {
    return AppSettingsModel(
      id: 'pricing',
      baseFare: 0,
      perKmRate: 750,
      minimumFare: 1500,
      maximumFare: 100000,
      plusTripSurcharge: 500,
      roundTripPercentage: 50,
      additionalStopCost: 0,
      waitingMinuteCost: 100,
      driverDebtLimitIqD: 50000,
      rushHourExtraFee: 1500,
      urgentModeExtraFee: 2000,
      adminCommissionPercentageBelow: 10,
      adminCommissionPercentageAbove: 8,
      commissionThresholdIqD: 10000,
      adminCommissionMinIqD: 500,
      adminCommissionMaxIqD: 5000,
      autoRushEnabled: false,
      autoRushThreshold: 5,
      supportedGovernorates: const ['البصرة'],
      unsupportedGovernorates: const [],
      governorateRates: const {},
      isActive: true,
      lastUpdated: DateTime.now(),
      updatedBy: 'system',
    );
  }

  void _startPolling() {
    _settingsPollingTimer?.cancel();
    _settingsPollingTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _loadSettings();
    });
  }

  double calculateTotalFare({
    required double distanceKm,
    bool isPlusTrip = false,
    bool isRoundTrip = false,
    int waitingTimeMinutes = 0,
    int additionalStopsCount = 0,
    List<double>? stopDistancesKm,
  }) {
    if (currentSettings.value == null) return 2000.0;
    final settings = currentSettings.value!;
    final double minFare = settings.minimumFare;
    final double rate = settings.perKmRate;

    logger.w(
        '📊 [FARE_PARAMS] rate=$rate | minFare=$minFare | mainDist=$distanceKm | stops=$stopDistancesKm | stopsCount=$additionalStopsCount');

    if (distanceKm.isNaN || distanceKm.isInfinite || distanceKm < 0)
      return minFare;

    double routeFare = distanceKm * rate;

    if (additionalStopsCount > 0 &&
        stopDistancesKm != null &&
        stopDistancesKm.isNotEmpty) {
      final multiStopRates = settings.multiStopRates;
      for (int i = 0; i < stopDistancesKm.length; i++) {
        final stopNumber = i + 2;
        final segmentDist = stopDistancesKm[i];
        final rateEntry = multiStopRates.firstWhere(
          (r) => (r['stopNumber'] as int?) == stopNumber,
          orElse: () => <String, dynamic>{},
        );
        final stopPerKm = (rateEntry['perKmRate'] as num?)?.toDouble() ?? rate;
        final discountPct =
            (rateEntry['discountPct'] as num?)?.toDouble() ?? 0.0;
        double segFare = segmentDist * stopPerKm;
        if (discountPct > 0) segFare *= (1 - discountPct / 100);
        routeFare += segFare;
        logger.w(
            '📍 [FARE_STOP_$stopNumber] ${segmentDist.toStringAsFixed(2)} km × $stopPerKm - $discountPct% = ${segFare.toStringAsFixed(0)} → routeFare=${routeFare.toStringAsFixed(0)}');
      }
    }

    if (routeFare < minFare) routeFare = minFare;

    if (isRoundTrip) {
      routeFare += routeFare * (settings.roundTripPercentage / 100.0);
    }

    double extras = 0;
    if (isPlusTrip) extras += settings.plusTripSurcharge;
    extras += waitingTimeMinutes * settings.waitingMinuteCost;

    if (additionalStopsCount > 0 && settings.additionalStopCost > 0) {
      final flatStopFee = additionalStopsCount * settings.additionalStopCost;
      extras += flatStopFee;
      logger.w(
          '🛑 [FARE_STOPS_FLAT] $additionalStopsCount × ${settings.additionalStopCost} = $flatStopFee د.ع (flat fee)');
    }

    final total = routeFare + extras;
    final rounded = IraqiCurrencyHelper.roundUpTo250(total);
    final result = rounded >= minFare ? rounded : minFare;

    logger.w(
        '💰 [FARE_RESULT] route=${routeFare.toStringAsFixed(0)} + extras=${extras.toStringAsFixed(0)} → rounded=${rounded.toStringAsFixed(0)} → final=${result.toStringAsFixed(0)} د.ع');
    return result;
  }

  int calculateCommission(double tripFare) {
    if (currentSettings.value == null) {
      int c = (tripFare * 0.10).round();
      c = (c / 250).round() * 250;
      return c.clamp(500, 5000);
    }
    final settings = currentSettings.value!;
    final double pct = tripFare >= settings.commissionThresholdIqD
        ? settings.adminCommissionPercentageAbove
        : settings.adminCommissionPercentageBelow;
    int commission = (tripFare * (pct / 100.0)).round();
    commission = ((commission / 250).round() * 250);
    return commission.clamp(
        settings.adminCommissionMinIqD, settings.adminCommissionMaxIqD);
  }

  Future<bool> updateSettings({
    double? baseFare,
    double? perKmRate,
    double? minimumFare,
    double? maximumFare,
    List<String>? supportedGovernorates,
    List<String>? unsupportedGovernorates,
    Map<String, double>? governorateRates,
    bool? isActive,
    String? updatedBy,
  }) async {
    try {
      isUpdating.value = true;
      if (currentSettings.value == null) throw Exception('الإعدادات غير محملة');

      final updatedSettings = currentSettings.value!.copyWith(
        baseFare: baseFare,
        perKmRate: perKmRate,
        minimumFare: minimumFare,
        maximumFare: maximumFare,
        supportedGovernorates: supportedGovernorates,
        unsupportedGovernorates: unsupportedGovernorates,
        governorateRates: governorateRates,
        isActive: isActive,
        lastUpdated: DateTime.now(),
        updatedBy: updatedBy ?? 'admin',
      );

      final success = await _api.updateAppSettings(updatedSettings.toMap());
      if (success) {
        Future.microtask(() {
          if (Get.context != null) {
            Get.snackbar('تم التحديث', 'تم تحديث إعدادات التطبيق بنجاح',
                snackPosition: SnackPosition.BOTTOM,
                backgroundColor: Colors.green,
                colorText: Colors.white);
          }
        });
      } else {
        throw Exception('فشل التحديث');
      }
      return success;
    } catch (e) {
      Future.microtask(() {
        if (Get.context != null) {
          Get.snackbar('خطأ', 'تعذر تحديث الإعدادات',
              snackPosition: SnackPosition.BOTTOM,
              backgroundColor: Colors.red,
              colorText: Colors.white);
        }
      });
      return false;
    } finally {
      isUpdating.value = false;
    }
  }

  int get driverDebtLimitIqD =>
      currentSettings.value?.driverDebtLimitIqD ?? 15000;
  int get rushHourExtraFee => currentSettings.value?.rushHourExtraFee ?? 1500;
  int get urgentModeExtraFee =>
      currentSettings.value?.urgentModeExtraFee ?? 2000;
  bool get isAutoRushEnabled => currentSettings.value?.autoRushEnabled ?? false;
  int get autoRushThreshold => currentSettings.value?.autoRushThreshold ?? 1;

  bool isGovernorateSupported(String governorate) {
    if (currentSettings.value == null) return true;
    return currentSettings.value!.isGovernorateSupported(governorate);
  }

  List<String> getSupportedGovernorates() {
    if (currentSettings.value == null)
      return IraqiGovernorates.defaultSupported;
    return currentSettings.value!.supportedGovernorates;
  }

  @override
  void onClose() {
    _settingsPollingTimer?.cancel();
    super.onClose();
  }
}
