import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:basra_taksi/views/rider/rider_wallet_view.dart';

class WalletController extends GetxController {
  static WalletController get to => Get.find();

  final _api = UnifiedApiService.to;
  final AuthController _authController = Get.find<AuthController>();

  final RxBool isLoading = false.obs;
  final RxBool isLoadingTransactions = false.obs;

  final RxList<TransactionModel> transactions = <TransactionModel>[].obs;

  final RxBool hasMoreTransactions = true.obs;
  final int _pageSize = 20;

  @override
  void onInit() {
    super.onInit();
    loadTransactions();
  }

  Future<void> loadTransactions({bool refresh = false}) async {
    if (refresh) {
      transactions.clear();
      hasMoreTransactions.value = true;
    }

    if (isLoadingTransactions.value || !hasMoreTransactions.value) return;

    final userId = _authController.currentUser.value?.id;
    if (userId == null) return;

    isLoadingTransactions.value = true;

    try {
      final result = await _api.getUserTransactions(userId);

      List<TransactionModel> allTransactions = result.map((data) {
        return TransactionModel(
          id: data['id'] ?? data['_id'] ?? '',
          userId: userId,
          amount: (data['amount'] ?? 0.0).toDouble(),
          type: data['type'] ?? 'credit',
          status: data['status'] ?? 'completed',
          description: data['description'] ?? 'معاملة مالية',
          createdAt: DateTime.parse(
              data['createdAt'] ?? DateTime.now().toIso8601String()),
          metadata: data['metadata'],
        );
      }).toList();

      allTransactions.sort((a, b) => b.createdAt.compareTo(a.createdAt));

      if (allTransactions.length > _pageSize) {
        allTransactions = allTransactions.sublist(0, _pageSize);
      }

      if (refresh) {
        transactions.assignAll(allTransactions);
      } else {
        transactions.addAll(allTransactions);
      }

      hasMoreTransactions.value = allTransactions.length == _pageSize;
    } catch (e) {
      Get.snackbar(
        'خطأ',
        'فشل في تحميل العمليات المالية',
        snackPosition: SnackPosition.TOP,
      );
    } finally {
      isLoadingTransactions.value = false;
    }
  }

  Future<void> refreshTransactions() async {
    await loadTransactions(refresh: true);
  }

  Future<void> loadMoreTransactions() async {
    await loadTransactions();
  }

  Future<void> redeemVoucher(String voucherCode) async {
    if (voucherCode.trim().isEmpty) {
      Get.snackbar(
        'خطأ',
        'يرجى إدخال كود الشحن',
        snackPosition: SnackPosition.TOP,
      );
      return;
    }

    final userId = _authController.currentUser.value?.id;
    if (userId == null) return;

    isLoading.value = true;

    try {
      final result =
          await _api.redeemVoucher(voucherCode.toUpperCase(), userId);

      if (result['success'] == true) {
        refreshTransactions();

        final user = await _api.getUser(userId);
        if (user != null && _authController.currentUser.value != null) {
          final newBalance = (user['balance'] ?? 0.0).toDouble();
          _authController.currentUser.value =
              _authController.currentUser.value!.copyWith(
            balance: newBalance,
          );
        }

        Get.snackbar(
          'تم بنجاح ✅',
          result['message'] ?? 'تم شحن رصيدك بنجاح',
          snackPosition: SnackPosition.TOP,
          backgroundColor: Colors.green,
          colorText: Colors.white,
          duration: const Duration(seconds: 3),
        );
      } else {
        throw result['error'] ?? 'فشل في استخدام الكود';
      }
    } catch (e) {
      Get.snackbar(
        'خطأ',
        e.toString(),
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<bool> createTripPayment({
    required String tripId,
    required double amount,
    required String description,
  }) async {
    final userId = _authController.currentUser.value?.id;
    if (userId == null) return false;

    isLoading.value = true;

    try {
      final currentBalance = _authController.currentUser.value?.balance ?? 0.0;

      if (currentBalance < amount) {
        Get.snackbar(
          'رصيد غير كافي',
          'رصيدك الحالي غير كافي لدفع تكلفة الرحلة',
          snackPosition: SnackPosition.TOP,
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
        return false;
      }

      await _api.updateUser(userId, {
        'balance': {'_increment': -amount},
      });

      await _api.createTransaction({
        'userId': userId,
        'amount': -amount,
        'type': 'trip_payment',
        'status': 'completed',
        'description': description,
        'createdAt': DateTime.now().toIso8601String(),
        'metadata': {'tripId': tripId},
      });

      if (_authController.currentUser.value != null) {
        _authController.currentUser.value =
            _authController.currentUser.value!.copyWith(
          balance: currentBalance - amount,
        );
      }

      refreshTransactions();
      return true;
    } catch (e) {
      Get.snackbar(
        'خطأ في الدفع',
        'فشل في دفع تكلفة الرحلة',
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> createRefund({
    required String tripId,
    required double amount,
    required String reason,
  }) async {
    final userId = _authController.currentUser.value?.id;
    if (userId == null) return;

    try {
      await _api.updateUser(userId, {
        'balance': {'_increment': amount},
      });

      await _api.createTransaction({
        'userId': userId,
        'amount': amount,
        'type': 'refund',
        'status': 'completed',
        'description': 'استرداد: $reason',
        'createdAt': DateTime.now().toIso8601String(),
        'metadata': {'tripId': tripId, 'reason': reason},
      });

      if (_authController.currentUser.value != null) {
        final currentBalance = _authController.currentUser.value!.balance;
        _authController.currentUser.value =
            _authController.currentUser.value!.copyWith(
          balance: currentBalance + amount,
        );
      }

      refreshTransactions();

      Get.snackbar(
        'تم الاسترداد',
        'تم إضافة ${amount.toStringAsFixed(2)} د.ع إلى رصيدك',
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.green,
        colorText: Colors.white,
      );
    } catch (e) {
      Get.snackbar(
        'خطأ',
        'فشل في عملية الاسترداد',
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  bool hasEnoughBalance(double amount) {
    final currentBalance = _authController.currentUser.value?.balance ?? 0.0;
    return currentBalance >= amount;
  }

  double get currentBalance {
    return _authController.currentUser.value?.balance ?? 0.0;
  }

  Future<VoucherModel?> validateVoucher(String voucherCode) async {
    try {
      return null;
    } catch (e) {
      return null;
    }
  }
}

class VoucherModel {
  final String id;
  final String code;
  final double amount;
  final bool isUsed;
  final String? usedBy;
  final DateTime? usedAt;
  final DateTime createdAt;
  final DateTime? expiresAt;

  VoucherModel({
    required this.id,
    required this.code,
    required this.amount,
    required this.isUsed,
    this.usedBy,
    this.usedAt,
    required this.createdAt,
    this.expiresAt,
  });

  factory VoucherModel.fromMap(Map<String, dynamic> map, String id) {
    return VoucherModel(
      id: id,
      code: map['code'] ?? '',
      amount: (map['amount'] ?? 0.0).toDouble(),
      isUsed: map['isUsed'] ?? false,
      usedBy: map['usedBy'],
      usedAt: map['usedAt'] != null ? DateTime.parse(map['usedAt']) : null,
      createdAt:
          DateTime.parse(map['createdAt'] ?? DateTime.now().toIso8601String()),
      expiresAt:
          map['expiresAt'] != null ? DateTime.parse(map['expiresAt']) : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'code': code,
      'amount': amount,
      'isUsed': isUsed,
      'usedBy': usedBy,
      'usedAt': usedAt?.toIso8601String(),
      'createdAt': createdAt.toIso8601String(),
      'expiresAt': expiresAt?.toIso8601String(),
    };
  }

  bool get isExpired {
    if (expiresAt == null) return false;
    return DateTime.now().isAfter(expiresAt!);
  }
}
