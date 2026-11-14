class AppSettingsModel {
  final String id;
  final double baseFare;
  final double perKmRate;
  final double minimumFare;
  final double maximumFare;
  final List<String> supportedGovernorates;
  final List<String> unsupportedGovernorates;
  final Map<String, double> governorateRates;
  final bool isActive;
  final DateTime lastUpdated;
  final String updatedBy;

  final double plusTripSurcharge;
  final double additionalStopCost;
  final double waitingMinuteCost;
  final double roundTripPercentage;

  final int adminCommissionMinIqD;
  final int adminCommissionMaxIqD;
  final int rushHourExtraFee;
  final bool autoRushEnabled;
  final int autoRushThreshold;
  final int driverDebtLimitIqD;
  final int urgentModeExtraFee;
  final int commissionThresholdIqD;
  final double adminCommissionPercentageBelow;
  final double adminCommissionPercentageAbove;
  final int maxCancellationsBeforeBan;
  final int banDurationHours;
  final List<Map<String, dynamic>> multiStopRates; 

  AppSettingsModel({
    required this.id,
    required this.baseFare,
    required this.perKmRate,
    required this.minimumFare,
    required this.maximumFare,
    required this.supportedGovernorates,
    required this.unsupportedGovernorates,
    required this.governorateRates,
    required this.isActive,
    required this.lastUpdated,
    required this.updatedBy,
    required this.plusTripSurcharge,
    required this.additionalStopCost,
    required this.waitingMinuteCost,
    required this.roundTripPercentage,
    required this.commissionThresholdIqD,
    required this.adminCommissionPercentageBelow,
    required this.adminCommissionPercentageAbove,
    required this.adminCommissionMinIqD,
    required this.adminCommissionMaxIqD,
    required this.rushHourExtraFee,
    required this.autoRushEnabled,
    required this.autoRushThreshold,
    required this.driverDebtLimitIqD,
    required this.urgentModeExtraFee,
    this.maxCancellationsBeforeBan = 3,
    this.banDurationHours = 5,
    this.multiStopRates = const [],
  });
  factory AppSettingsModel.fromMap(Map<String, dynamic> map) {
    DateTime parseLastUpdated(dynamic value) {
      if (value == null) return DateTime.now();
      if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
      if (value is Map && value['\$date'] != null) {
        return DateTime.parse(value['\$date']);
      }
      return DateTime.now();
    }

    double getDouble(String key1, String key2, double fallback) {
      return (map[key1] as num?)?.toDouble() ??
          (map[key2] as num?)?.toDouble() ??
          fallback;
    }

    return AppSettingsModel(
      id: map['id'] ?? map['_id'] ?? 'pricing',
      baseFare: (map['baseFare'] as num?)?.toDouble() ?? 0,
      perKmRate: getDouble('pricePerKm', 'perKmRate', 750),
      minimumFare: (map['minimumFare'] as num?)?.toDouble() ?? 1500,
      maximumFare: (map['maximumFare'] as num?)?.toDouble() ?? 100000,
      supportedGovernorates:
          List<String>.from(map['supportedGovernorates'] ?? ['البصرة']),
      unsupportedGovernorates:
          List<String>.from(map['unsupportedGovernorates'] ?? []),
      governorateRates: Map<String, double>.from(map['governorateRates'] ?? {}),
      isActive: map['isActive'] ?? true,
      lastUpdated: parseLastUpdated(map['lastUpdated']),
      updatedBy: map['updatedBy'] ?? 'system',
      plusTripSurcharge: getDouble('plusTripFee', 'plusTripSurcharge', 500),
      additionalStopCost:
          getDouble('additionalStopFee', 'additionalStopCost', 500),
      waitingMinuteCost:
          getDouble('waitingTimeFeePerMinute', 'waitingMinuteCost', 100),
      roundTripPercentage:
          (map['roundTripPercentage'] as num?)?.toDouble() ?? 50,
      commissionThresholdIqD:
          (map['commissionThresholdIqD'] as num?)?.toInt() ?? 10000,
      adminCommissionPercentageBelow:
          (map['adminCommissionPercentageBelow'] as num?)?.toDouble() ?? 10,
      adminCommissionPercentageAbove:
          (map['adminCommissionPercentageAbove'] as num?)?.toDouble() ?? 8,
      adminCommissionMinIqD:
          (map['adminCommissionMinIqD'] as num?)?.toInt() ?? 500,
      adminCommissionMaxIqD:
          (map['adminCommissionMaxIqD'] as num?)?.toInt() ?? 5000,
      rushHourExtraFee: (map['rushHourExtraFee'] as num?)?.toInt() ?? 1500,
      autoRushEnabled: map['autoRushEnabled'] == true,
      autoRushThreshold: (map['autoRushThreshold'] as num?)?.toInt() ?? 5,
      driverDebtLimitIqD: (map['driverDebtLimitIqD'] as num?)?.toInt() ?? 50000,
      urgentModeExtraFee: (map['urgentModeExtraFee'] as num?)?.toInt() ?? 2000,
      maxCancellationsBeforeBan:
          int.tryParse(map['maxCancellationsBeforeBan']?.toString() ?? '3') ??
              3,
      banDurationHours:
          int.tryParse(map['banDurationHours']?.toString() ?? '5') ?? 5,
      multiStopRates: (map['multiStopRates'] as List<dynamic>? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList(),
    );
  }
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'baseFare': baseFare,
      'perKmRate': perKmRate,
      'minimumFare': minimumFare,
      'maximumFare': maximumFare,
      'supportedGovernorates': supportedGovernorates,
      'unsupportedGovernorates': unsupportedGovernorates,
      'governorateRates': governorateRates,
      'isActive': isActive,
      'lastUpdated': lastUpdated.toIso8601String(),
      'updatedBy': updatedBy,
      'plusTripSurcharge': plusTripSurcharge,
      'additionalStopCost': additionalStopCost,
      'waitingMinuteCost': waitingMinuteCost,
      'roundTripPercentage': roundTripPercentage,
      'commissionThresholdIqD': commissionThresholdIqD,
      'adminCommissionPercentageBelow': adminCommissionPercentageBelow,
      'adminCommissionPercentageAbove': adminCommissionPercentageAbove,
      'adminCommissionMinIqD': adminCommissionMinIqD,
      'adminCommissionMaxIqD': adminCommissionMaxIqD,
      'rushHourExtraFee': rushHourExtraFee,
      'autoRushEnabled': autoRushEnabled,
      'autoRushThreshold': autoRushThreshold,
      'driverDebtLimitIqD': driverDebtLimitIqD,
      'urgentModeExtraFee': urgentModeExtraFee,
      'maxCancellationsBeforeBan': maxCancellationsBeforeBan,
      'banDurationHours': banDurationHours,
      'multiStopRates': multiStopRates,
    };
  }

  AppSettingsModel copyWith({
    String? id,
    double? baseFare,
    double? perKmRate,
    double? minimumFare,
    double? maximumFare,
    List<String>? supportedGovernorates,
    List<String>? unsupportedGovernorates,
    Map<String, double>? governorateRates,
    bool? isActive,
    DateTime? lastUpdated,
    String? updatedBy,
    double? plusTripSurcharge,
    double? additionalStopCost,
    double? waitingMinuteCost,
    double? roundTripPercentage,
    int? commissionThresholdIqD,
    double? adminCommissionPercentageBelow,
    double? adminCommissionPercentageAbove,
    int? adminCommissionMinIqD,
    int? adminCommissionMaxIqD,
    int? rushHourExtraFee,
    bool? autoRushEnabled,
    int? autoRushThreshold,
    int? driverDebtLimitIqD,
    int? urgentModeExtraFee,
    int? maxCancellationsBeforeBan,
    int? banDurationHours,
    List<Map<String, dynamic>>? multiStopRates,
  }) {
    return AppSettingsModel(
      id: id ?? this.id,
      baseFare: baseFare ?? this.baseFare,
      perKmRate: perKmRate ?? this.perKmRate,
      minimumFare: minimumFare ?? this.minimumFare,
      maximumFare: maximumFare ?? this.maximumFare,
      supportedGovernorates: supportedGovernorates ?? this.supportedGovernorates,
      unsupportedGovernorates: unsupportedGovernorates ?? this.unsupportedGovernorates,
      governorateRates: governorateRates ?? this.governorateRates,
      isActive: isActive ?? this.isActive,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      updatedBy: updatedBy ?? this.updatedBy,
      plusTripSurcharge: plusTripSurcharge ?? this.plusTripSurcharge,
      additionalStopCost: additionalStopCost ?? this.additionalStopCost,
      waitingMinuteCost: waitingMinuteCost ?? this.waitingMinuteCost,
      roundTripPercentage: roundTripPercentage ?? this.roundTripPercentage,
      commissionThresholdIqD: commissionThresholdIqD ?? this.commissionThresholdIqD,
      adminCommissionPercentageBelow: adminCommissionPercentageBelow ?? this.adminCommissionPercentageBelow,
      adminCommissionPercentageAbove: adminCommissionPercentageAbove ?? this.adminCommissionPercentageAbove,
      adminCommissionMinIqD: adminCommissionMinIqD ?? this.adminCommissionMinIqD,
      adminCommissionMaxIqD: adminCommissionMaxIqD ?? this.adminCommissionMaxIqD,
      rushHourExtraFee: rushHourExtraFee ?? this.rushHourExtraFee,
      autoRushEnabled: autoRushEnabled ?? this.autoRushEnabled,
      autoRushThreshold: autoRushThreshold ?? this.autoRushThreshold,
      driverDebtLimitIqD: driverDebtLimitIqD ?? this.driverDebtLimitIqD,
      urgentModeExtraFee: urgentModeExtraFee ?? this.urgentModeExtraFee,
      maxCancellationsBeforeBan: maxCancellationsBeforeBan ?? this.maxCancellationsBeforeBan,
      banDurationHours: banDurationHours ?? this.banDurationHours,
      multiStopRates: multiStopRates ?? this.multiStopRates,
    );
  }

  double calculateFare(double distanceKm, String? governorate) {
    double fare = distanceKm * perKmRate;

    if (governorate != null && governorateRates.containsKey(governorate)) {
      fare = distanceKm * governorateRates[governorate]!;
    }

    if (fare < minimumFare) fare = minimumFare;
    if (fare > maximumFare) fare = maximumFare;

    return fare;
  }

  int calculateAdminCommission(double tripFare) {
    double percentage;
    if (tripFare < commissionThresholdIqD) {
      percentage = adminCommissionPercentageBelow;
    } else {
      percentage = adminCommissionPercentageAbove;
    }
    final commission = (tripFare * (percentage / 100)).round();

    if (commission < adminCommissionMinIqD) return adminCommissionMinIqD;
    if (commission > adminCommissionMaxIqD) return adminCommissionMaxIqD;
    return commission;
  }

  bool isGovernorateSupported(String governorate) {
    return supportedGovernorates.contains(governorate) &&
        !unsupportedGovernorates.contains(governorate);
  }

  List<String> addSupportedGovernorate(String governorate) {
    List<String> updated = List.from(supportedGovernorates);
    if (!updated.contains(governorate)) {
      updated.add(governorate);
    }
    unsupportedGovernorates.remove(governorate);
    return updated;
  }

  List<String> removeSupportedGovernorate(String governorate) {
    List<String> updated = List.from(supportedGovernorates);
    updated.remove(governorate);
    return updated;
  }

  List<String> addUnsupportedGovernorate(String governorate) {
    List<String> updated = List.from(unsupportedGovernorates);
    if (!updated.contains(governorate)) {
      updated.add(governorate);
    }
    supportedGovernorates.remove(governorate);
    return updated;
  }

  List<String> removeUnsupportedGovernorate(String governorate) {
    List<String> updated = List.from(unsupportedGovernorates);
    updated.remove(governorate);
    return updated;
  }
}

class IraqiGovernorates {
  static const List<String> allGovernorates = [
    'البصرة',
    'بغداد',
    'الموصل',
    'أربيل',
    'السليمانية',
    'دهوك',
    'كركوك',
    'الأنبار',
    'بابل',
    'النجف',
    'كربلاء',
    'واسط',
    'ميسان',
    'ذي قار',
    'القادسية',
    'الديوانية',
    'صلاح الدين',
    'ديالى',
    'النجف الأشرف',
  ];

  static const List<String> defaultSupported = [
    'البصرة',
    'بغداد',
    'الموصل',
    'أربيل',
    'السليمانية',
    'دهوك',
  ];

  static const List<String> defaultUnsupported = [
    'كركوك',
    'الأنبار',
    'بابل',
    'النجف',
    'كربلاء',
    'واسط',
    'ميسان',
    'ذي قار',
    'القادسية',
    'الديوانية',
    'صلاح الدين',
    'ديالى',
  ];
}
