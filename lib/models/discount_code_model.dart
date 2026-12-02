import 'package:basra_taksi/services/backend_adapter.dart';
import 'package:basra_taksi/utils/safe_log.dart';

class DiscountCodeModel {
  final String id;
  final String code;
  final double discountAmount;
  final double minimumAmount;
  final int maxUses;
  final int currentUses;
  final DateTime expiryDate;
  final bool isActive;
  final DateTime createdAt;
  final String createdBy;
  final String? description;
  final List<String> applicableUserIds;

  DiscountCodeModel({
    required this.id,
    required this.code,
    required this.discountAmount,
    required this.minimumAmount,
    required this.maxUses,
    this.currentUses = 0,
    required this.expiryDate,
    this.isActive = true,
    required this.createdAt,
    required this.createdBy,
    this.description,
    this.applicableUserIds = const [],
  });

  static DateTime _parseDate(dynamic value, DateTime fallback) {
    if (value == null) return fallback;
    if (value is DateTime) return value;

    try {
      if (value.runtimeType.toString().contains('Timestamp')) {
        return (value as dynamic).toDate();
      }
    } catch (err) { logSwallowed('discount_code_model._parseDate', err); }

    if (value is String) {
      return DateTime.tryParse(value) ?? fallback;
    }
    return fallback;
  }

  factory DiscountCodeModel.fromMap(Map<String, dynamic> map, String id) {
    return DiscountCodeModel(
      id: id,
      code: map['code'] ?? '',
      discountAmount: (map['discountAmount'] ?? 0.0).toDouble(),
      minimumAmount: (map['minimumAmount'] ?? 0.0).toDouble(),
      maxUses: map['maxUses'] ?? 1,
      currentUses: map['currentUses'] ?? 0,
      expiryDate: _parseDate(map['expiryDate'] ?? map['expiryDate'],
          DateTime.now().add(const Duration(days: 30))),
      isActive: map['isActive'] ?? true,
      createdAt: _parseDate(map['createdAt'], DateTime.now()),
      createdBy: map['createdBy'] ?? '',
      description: map['description'],
      applicableUserIds: List<String>.from(map['applicableUserIds'] ?? []),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'code': code,
      'discountAmount': discountAmount,
      'minimumAmount': minimumAmount,
      'maxUses': maxUses,
      'currentUses': currentUses,
      'expiryDate': Timestamp.fromDate(expiryDate),
      'isActive': isActive,
      'createdAt': Timestamp.fromDate(createdAt),
      'createdBy': createdBy,
      'description': description,
      'applicableUserIds': applicableUserIds,
    };
  }

  DiscountCodeModel copyWith({
    String? id,
    String? code,
    double? discountAmount,
    double? minimumAmount,
    int? maxUses,
    int? currentUses,
    DateTime? expiryDate,
    bool? isActive,
    DateTime? createdAt,
    String? createdBy,
    String? description,
    List<String>? applicableUserIds,
  }) {
    return DiscountCodeModel(
      id: id ?? this.id,
      code: code ?? this.code,
      discountAmount: discountAmount ?? this.discountAmount,
      minimumAmount: minimumAmount ?? this.minimumAmount,
      maxUses: maxUses ?? this.maxUses,
      currentUses: currentUses ?? this.currentUses,
      expiryDate: expiryDate ?? this.expiryDate,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      createdBy: createdBy ?? this.createdBy,
      description: description ?? this.description,
      applicableUserIds: applicableUserIds ?? this.applicableUserIds,
    );
  }

  double calculateDiscount(double originalAmount) {
    return discountAmount;
  }

  bool get isValid {
    if (!isActive) return false;
    if (currentUses >= maxUses) return false;
    if (DateTime.now().isAfter(expiryDate)) return false;
    return true;
  }

  bool canBeUsedBy(String userId) {
    if (!isValid) return false;
    if (applicableUserIds.isNotEmpty && !applicableUserIds.contains(userId)) {
      return false;
    }
    return true;
  }

  @override
  String toString() {
    return 'DiscountCodeModel(id: $id, code: $code, discountAmount: $discountAmount, isValid: $isValid)';
  }
}
