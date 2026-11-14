enum UserType { rider, driver, admin }

enum DriverStatus { pending, approved, rejected, suspended }

enum VehicleType { car, motorcycle, van, truck }

class UserModel {
  final String id;
  final String name;
  final String phone;
  final String? phoneNumber;
  final String email;
  final String? profileImage;
  final UserType userType;
  late final double balance;
  final DateTime createdAt;
  final bool isActive;
  final bool isVerified;
  final bool isApproved;
  final DateTime? approvedAt;
  final String? approvedBy;
  final bool isRejected;
  final DateTime? rejectedAt;
  final String? rejectedBy;
  final String? rejectionReason;
  final bool isProfileComplete;
  final String? fcmToken;
  final bool? isBanned;
  final bool? isBlocked;
  final bool? isSuspended;

  final String? vehicleYear;
  final String? plateNumber;
  final String? provinceCode;
  final String? plateLetter;
  final String? nationalId;
  final String? nationalIdImage;
  final String? drivingLicense;
  final String? drivingLicenseImage;
  final String? vehicleLicense;
  final String? vehicleLicenseImage;
  final VehicleType? vehicleType;
  final String? vehicleModel;
  final String? vehicleColor;
  final String? vehicleImage;
  final String? insuranceImage;
  final String? backgroundCheckImage;
  final DriverStatus? driverStatus;
  final bool? isOnline;
  final bool? isAvailable;
  final String? currentLocation;
  final double? currentLatitude;
  final double? currentLongitude;
  final int? totalTrips;
  final double? totalEarnings;
  final double? rating;
  final int? ratingCount;
  final String? emergencyContact;
  final String? emergencyContactName;
  final List<String>? workingAreas;
  final String? provinceName;

  final String? riderType;
  final List<String>? favoriteLocations;
  final double? totalSpent;
  bool? isEditing = true;
  final Map<String, dynamic>? additionalData;

  UserModel({
    required this.id,
    required this.name,
    required this.phone,
    this.isEditing,
    this.isBanned,
    this.isBlocked,
    this.isSuspended,
    this.phoneNumber,
    required this.email,
    this.profileImage,
    required this.userType,
    this.balance = 0.0,
    required this.createdAt,
    this.isActive = true,
    this.isVerified = false,
    this.isApproved = false,
    this.approvedAt,
    this.approvedBy,
    this.isRejected = false,
    this.rejectedAt,
    this.rejectedBy,
    this.rejectionReason,
    this.isProfileComplete = false,
    this.fcmToken,
    this.vehicleYear,
    this.plateNumber,
    this.provinceCode,
    this.plateLetter,
    this.nationalId,
    this.nationalIdImage,
    this.drivingLicense,
    this.drivingLicenseImage,
    this.vehicleLicense,
    this.vehicleLicenseImage,
    this.vehicleType,
    this.vehicleModel,
    this.vehicleColor,
    this.vehicleImage,
    this.insuranceImage,
    this.backgroundCheckImage,
    this.driverStatus,
    this.isOnline,
    this.isAvailable,
    this.currentLocation,
    this.currentLatitude,
    this.currentLongitude,
    this.totalTrips,
    this.totalEarnings,
    this.rating,
    this.ratingCount,
    this.emergencyContact,
    this.emergencyContactName,
    this.workingAreas,
    this.provinceName,
    this.riderType,
    this.favoriteLocations,
    this.totalSpent,
    this.additionalData,
  });

  factory UserModel.fromMap(Map<String, dynamic> map) {
    final additionalDataMap = (map['additionalData'] is Map)
        ? Map<String, dynamic>.from(map['additionalData'])
        : <String, dynamic>{};

    String? find(String key, [List<String>? aliases]) {
      if (map[key]?.toString().isNotEmpty == true) return map[key].toString();
      if (additionalDataMap[key]?.toString().isNotEmpty == true) {
        return additionalDataMap[key].toString();
      }
      if (aliases != null) {
        for (var alias in aliases) {
          if (map[alias]?.toString().isNotEmpty == true) {
            return map[alias].toString();
          }
          if (additionalDataMap[alias]?.toString().isNotEmpty == true) {
            return additionalDataMap[alias].toString();
          }
        }
      }
      return null;
    }

    double toDouble(dynamic val) {
      if (val is num) return val.toDouble();
      if (val is String) return double.tryParse(val) ?? 0.0;
      return 0.0;
    }

    DateTime parseDate(dynamic val) {
      if (val == null) return DateTime.now();
      if (val is Map && val.containsKey('\$date')) {
        return DateTime.parse(val['\$date']);
      }
      if (val is String) return DateTime.tryParse(val) ?? DateTime.now();
      if (val is DateTime) return val;
      return DateTime.now();
    }

    String? pCode = find('provinceCode');
    String? pLetter = find('plateLetter');

    String? pNum =
        find('plateNumber', ['vehiclePlateNumber', 'carPlateNumber']);
    if (pNum != null && pNum.trim().isEmpty) pNum = null;

    if (pNum == null && pCode != null) {
      pNum = pCode;
    }

    return UserModel(
      id: find('uid', ['id', '_id']) ?? '',
      name: find('name') ?? '',
      phone: find('phone') ?? '',
      phoneNumber: find('phoneNumber'),
      email: find('email') ?? '',
      profileImage:
          find('profileImage', ['profilePicture', 'avatar', 'userImage']),
      userType: UserType.values.firstWhere(
        (e) => e.name == (find('userType')?.toLowerCase() ?? 'rider'),
        orElse: () => UserType.rider,
      ),
      plateNumber: pNum,
      provinceCode: pCode,
      plateLetter: pLetter,
      provinceName: find('provinceName') ,
      vehicleModel: find('vehicleModel', ['carModel']),
      vehicleColor: find('vehicleColor', ['carColor']),
      vehicleYear: find('vehicleYear'),
      vehicleImage: find('vehicleImage', ['carImage', 'image']),
      vehicleType: VehicleType.values.cast<VehicleType?>().firstWhere(
            (e) => e?.name == (find('vehicleType', ['carType'])?.toLowerCase()),
            orElse: () => VehicleType.car,
          ),
      balance: toDouble(map['balance']),
      createdAt: parseDate(map['createdAt']),
      isActive: map['isActive'] ?? true,
      isVerified: map['isVerified'] ?? false,
      isEditing: map['isEditing'] ?? true,
      isBanned: map['isBanned'] ?? false,
      isBlocked: map['isBlocked'] ?? false,
      isSuspended: map['isSuspended'] ?? false,
      isApproved: map['isApproved'] ?? false,
      approvedAt:
          map['approvedAt'] != null ? parseDate(map['approvedAt']) : null,
      approvedBy: find('approvedBy'),
      isRejected: map['isRejected'] ?? false,
      rejectedAt:
          map['rejectedAt'] != null ? parseDate(map['rejectedAt']) : null,
      rejectedBy: find('rejectedBy'),
      rejectionReason: find('rejectionReason'),
      isProfileComplete: map['isProfileComplete'] ?? false,
      fcmToken: find('fcmToken'),
      nationalId: find('nationalId'),
      nationalIdImage:
          find('nationalIdImage', ['nationalIdImageFront', 'idCardImage']),
      drivingLicense: find('drivingLicense'),
      drivingLicenseImage: find(
          'drivingLicenseImage', ['drivingLicenseImageFront', 'licenseImage']),
      vehicleLicense: find('vehicleLicense'),
      vehicleLicenseImage:
          find('vehicleLicenseImage', ['vehicleRegistrationImageFront']),
      insuranceImage: find('insuranceImage'),
      backgroundCheckImage: find('backgroundCheckImage'),
      driverStatus: DriverStatus.values.cast<DriverStatus?>().firstWhere(
            (e) => e?.name == (find('driverStatus')?.toLowerCase()),
            orElse: () => DriverStatus.pending,
          ),
      isOnline: map['isOnline'] ?? additionalDataMap['isOnline'] ?? false,
      isAvailable:
          map['isAvailable'] ?? additionalDataMap['isAvailable'] ?? false,
      currentLocation: find('currentLocation'),
      currentLatitude: toDouble(map['currentLatitude'] ??
          map['currentLat'] ??
          additionalDataMap['currentLat']),
      currentLongitude: toDouble(map['currentLongitude'] ??
          map['currentLng'] ??
          additionalDataMap['currentLng']),
      totalTrips: int.tryParse(map['totalTrips']?.toString() ?? '0'),
      totalEarnings: toDouble(map['totalEarnings']),
      rating: toDouble(map['rating'] ?? map['averageRating']),
      ratingCount: int.tryParse(map['ratingCount']?.toString() ?? '0'),
      emergencyContact: find('emergencyContact'),
      emergencyContactName: find('emergencyContactName'),
      workingAreas: map['workingAreas'] != null
          ? List<String>.from(map['workingAreas'])
          : null,
      riderType: find('riderType'),
      favoriteLocations: map['favoriteLocations'] != null
          ? List<String>.from(map['favoriteLocations'])
          : null,
      totalSpent: toDouble(map['totalSpent']),
      additionalData: additionalDataMap.isNotEmpty ? additionalDataMap : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'uid': id,
      'name': name,
      'phone': phone,
      'phoneNumber': phoneNumber,
      'email': email,
      'profileImage': profileImage,
      'userType': userType.name,
      'balance': balance,
      'vehicleYear': vehicleYear,
      'plateNumber': plateNumber,
      'createdAt': createdAt.toIso8601String(),
      'isActive': isActive,
      'isVerified': isVerified,
      'isEditing': isEditing,
      'isBanned': isBanned,
      'isBlocked': isBlocked,
      'isSuspended': isSuspended,
      'isApproved': isApproved,
      'approvedAt': approvedAt?.toIso8601String(),
      'approvedBy': approvedBy,
      'isRejected': isRejected,
      'rejectedAt': rejectedAt?.toIso8601String(),
      'rejectedBy': rejectedBy,
      'rejectionReason': rejectionReason,
      'isProfileComplete': isProfileComplete,
      'fcmToken': fcmToken,
      'nationalId': nationalId,
      'nationalIdImage': nationalIdImage,
      'drivingLicense': drivingLicense,
      'drivingLicenseImage': drivingLicenseImage,
      'vehicleLicense': vehicleLicense,
      'vehicleLicenseImage': vehicleLicenseImage,
      'vehicleType': vehicleType?.name,
      'vehicleModel': vehicleModel,
      'vehicleColor': vehicleColor,
      'plateLetter': plateLetter,
      'vehicleImage': vehicleImage,
      'insuranceImage': insuranceImage,
      'backgroundCheckImage': backgroundCheckImage,
      'driverStatus': driverStatus?.name,
      'isOnline': isOnline,
      'isAvailable': isAvailable,
      'currentLocation': currentLocation,
      'currentLatitude': currentLatitude,
      'currentLongitude': currentLongitude,
      'totalTrips': totalTrips,
      'totalEarnings': totalEarnings,
      'rating': rating,
      'ratingCount': ratingCount,
      'emergencyContact': emergencyContact,
      'emergencyContactName': emergencyContactName,
      'workingAreas': workingAreas,
      'provinceCode': provinceCode,
      'provinceName': provinceName,
      'riderType': riderType,
      'favoriteLocations': favoriteLocations,
      'totalSpent': totalSpent,
      'additionalData': additionalData,
    };
  }

  UserModel copyWith({
    String? id,
    String? name,
    String? phone,
    String? phoneNumber,
    String? email,
    String? profileImage,
    UserType? userType,
    double? balance,
    DateTime? createdAt,
    String? vehicleYear,
    String? plateNumber,
    bool? isActive,
    bool? isVerified,
    bool? isEditing,
    bool? isBanned,
    bool? isBlocked,
    bool? isSuspended,
    bool? isApproved,
    DateTime? approvedAt,
    String? approvedBy,
    bool? isRejected,
    DateTime? rejectedAt,
    String? rejectedBy,
    String? rejectionReason,
    bool? isProfileComplete,
    String? fcmToken,
    String? nationalId,
    String? nationalIdImage,
    String? drivingLicense,
    String? drivingLicenseImage,
    String? vehicleLicense,
    String? vehicleLicenseImage,
    VehicleType? vehicleType,
    String? vehicleModel,
    String? vehicleColor,
    String? provinceCode,
    String? plateLetter,
    String? vehicleImage,
    String? insuranceImage,
    String? backgroundCheckImage,
    DriverStatus? driverStatus,
    bool? isOnline,
    bool? isAvailable,
    String? currentLocation,
    double? currentLatitude,
    double? currentLongitude,
    int? totalTrips,
    double? totalEarnings,
    double? rating,
    int? ratingCount,
    String? emergencyContact,
    String? emergencyContactName,
    List<String>? workingAreas,
    String? provinceName,
    String? riderType,
    List<String>? favoriteLocations,
    double? totalSpent,
    Map<String, dynamic>? additionalData,
  }) {
    return UserModel(
      id: id ?? this.id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      email: email ?? this.email,
      profileImage: profileImage ?? this.profileImage,
      userType: userType ?? this.userType,
      balance: balance ?? this.balance,
      createdAt: createdAt ?? this.createdAt,
      isActive: isActive ?? this.isActive,
      isVerified: isVerified ?? this.isVerified,
      isEditing: isEditing ?? this.isEditing,
      isBanned: isBanned ?? this.isBanned,
      isBlocked: isBlocked ?? this.isBlocked,
      isSuspended: isSuspended ?? this.isSuspended,
      isApproved: isApproved ?? this.isApproved,
      approvedAt: approvedAt ?? this.approvedAt,
      approvedBy: approvedBy ?? this.approvedBy,
      isRejected: isRejected ?? this.isRejected,
      rejectedAt: rejectedAt ?? this.rejectedAt,
      rejectedBy: rejectedBy ?? this.rejectedBy,
      rejectionReason: rejectionReason ?? this.rejectionReason,
      isProfileComplete: isProfileComplete ?? this.isProfileComplete,
      fcmToken: fcmToken ?? this.fcmToken,
      nationalId: nationalId ?? this.nationalId,
      nationalIdImage: nationalIdImage ?? this.nationalIdImage,
      drivingLicense: drivingLicense ?? this.drivingLicense,
      drivingLicenseImage: drivingLicenseImage ?? this.drivingLicenseImage,
      vehicleLicense: vehicleLicense ?? this.vehicleLicense,
      vehicleLicenseImage: vehicleLicenseImage ?? this.vehicleLicenseImage,
      vehicleType: vehicleType ?? this.vehicleType,
      vehicleModel: vehicleModel ?? this.vehicleModel,
      vehicleColor: vehicleColor ?? this.vehicleColor,
      plateNumber: plateNumber ?? this.plateNumber,
      vehicleYear: vehicleYear ?? this.vehicleYear,
      provinceCode: provinceCode ?? this.provinceCode,
      plateLetter: plateLetter ?? this.plateLetter,
      vehicleImage: vehicleImage ?? this.vehicleImage,
      insuranceImage: insuranceImage ?? this.insuranceImage,
      backgroundCheckImage: backgroundCheckImage ?? this.backgroundCheckImage,
      driverStatus: driverStatus ?? this.driverStatus,
      isOnline: isOnline ?? this.isOnline,
      isAvailable: isAvailable ?? this.isAvailable,
      currentLocation: currentLocation ?? this.currentLocation,
      currentLatitude: currentLatitude ?? this.currentLatitude,
      currentLongitude: currentLongitude ?? this.currentLongitude,
      totalTrips: totalTrips ?? this.totalTrips,
      totalEarnings: totalEarnings ?? this.totalEarnings,
      rating: rating ?? this.rating,
      ratingCount: ratingCount ?? this.ratingCount,
      emergencyContact: emergencyContact ?? this.emergencyContact,
      emergencyContactName: emergencyContactName ?? this.emergencyContactName,
      workingAreas: workingAreas ?? this.workingAreas,
      provinceName: provinceName ?? this.provinceName,
      riderType: riderType ?? this.riderType,
      favoriteLocations: favoriteLocations ?? this.favoriteLocations,
      totalSpent: totalSpent ?? this.totalSpent,
      additionalData: additionalData ?? this.additionalData,
    );
  }

  bool get isDriver => userType == UserType.driver;
  bool get isRider => userType == UserType.rider;

  bool get isDriverProfileComplete {
    if (!isDriver) return false;
    return nationalId?.isNotEmpty == true &&
        nationalIdImage?.isNotEmpty == true &&
        drivingLicense?.isNotEmpty == true &&
        drivingLicenseImage?.isNotEmpty == true &&
        vehicleType != null &&
        vehicleModel?.isNotEmpty == true &&
        vehicleColor?.isNotEmpty == true &&
        plateNumber?.isNotEmpty == true;
  }

  @override
  String toString() => 'UserModel(id: $id, name: $name, userType: $userType)';
}
