import 'package:basra_taksi/utils/ui/iraqi_currency_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/controllers/wallet_controller.dart';
import 'package:basra_taksi/utils/wallet/base_wallet_helper.dart';


class RiderWalletView extends StatelessWidget {
  const RiderWalletView({super.key});

  @override
  Widget build(BuildContext context) {
    final authController = Get.put(AuthController());
    final walletController = Get.put(WalletController());

    return Scaffold(
      appBar: AppBar(
        title: const Text('المحفظة'),
        actions: [
          IconButton(
            onPressed: () =>
                BaseWalletHelper.showWithdrawDialog(userType: 'rider'),
            icon: const Icon(Icons.account_balance),
            tooltip: 'سحب الأموال',
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => walletController.refreshTransactions(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => walletController.refreshTransactions(),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16, 16, 16, 16 + MediaQuery.viewPaddingOf(context).bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildBalanceCard(authController),
              const SizedBox(height: 24),
              Obx(() {
                final balance =
                    authController.currentUser.value?.balance ?? 0.0;
                if (balance < 10.0) {
                  return BaseWalletHelper.buildLowBalanceWarning(context: context,
                    onRecharge: () => BaseWalletHelper.showAddBalanceDialog(),
                  );
                }
                return const SizedBox.shrink();
              }),
              const SizedBox(height: 24),
              _buildActionButtons(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBalanceCard(AuthController authController) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Colors.blue.shade600,
            Colors.blue.shade800,
            Colors.indigo.shade900,
          ],
          begin: AlignmentDirectional.topEnd,
          end: AlignmentDirectional.bottomStart,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.withValues(alpha: 0.3),
            blurRadius: 20,
            offset: const Offset(0, 10),
            spreadRadius: 2,
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'الرصيد الحالي',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  'نشط',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Obx(() {
            final roundedBalance = IraqiCurrencyHelper.roundDownTo250(
                authController.currentUser.value?.balance ?? 0.0);
            return Text(
              '$roundedBalance د.ع',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 36,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
            );
          }),
          const SizedBox(height: 8),
          Container(
            height: 4,
            width: 60,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtons() {
    return Row(
      children: [
        Expanded(
          child: BaseWalletHelper.buildActionButton(
            icon: Icons.add_circle_outline,
            label: 'إضافة رصيد',
            color: Colors.green,
            onPressed: () => BaseWalletHelper.showAddBalanceDialog(),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: BaseWalletHelper.buildActionButton(
            icon: Icons.account_balance,
            label: 'سحب الأموال',
            color: Colors.teal,
            onPressed: () =>
                BaseWalletHelper.showWithdrawDialog(userType: 'rider'),
          ),
        ),
      ],
    );
  }
}

class UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return TextEditingValue(
      text: newValue.text.toUpperCase(),
      selection: newValue.selection,
    );
  }
}

class TransactionModel {
  final String id;
  final String userId;
  final double amount;
  final String type;
  final String status;
  final String? description;
  final DateTime createdAt;
  final Map<String, dynamic>? metadata;

  TransactionModel({
    required this.id,
    required this.userId,
    required this.amount,
    required this.type,
    required this.status,
    this.description,
    required this.createdAt,
    this.metadata,
  });

  factory TransactionModel.fromMap(Map<String, dynamic> map, String id) {
    return TransactionModel(
      id: id,
      userId: map['userId'] ?? '',
      amount: (map['amount'] ?? 0.0).toDouble(),
      type: map['type'] ?? 'credit',
      status: map['status'] ?? 'pending',
      description: map['description'],
      createdAt: map['createdAt']?.toDate() ?? DateTime.now(),
      metadata: map['metadata'],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'amount': amount,
      'type': type,
      'status': status,
      'description': description,
      'createdAt': createdAt,
      'metadata': metadata,
    };
  }
}
