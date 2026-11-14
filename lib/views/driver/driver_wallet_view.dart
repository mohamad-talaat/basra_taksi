import 'package:basra_taksi/utils/ui/iraqi_currency_helper.dart';
import 'package:basra_taksi/utils/wallet/base_wallet_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/services/backend_adapter.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/models/payment_model.dart';
import 'package:basra_taksi/models/trip_model.dart';

class PaymentModel {
  final String id;
  final String userId;
  final double amount;
  final PaymentMethod method;
  final String status;
  final String? description;
  final DateTime createdAt;

  PaymentModel({
    required this.id,
    required this.userId,
    required this.amount,
    required this.method,
    required this.status,
    this.description,
    required this.createdAt,
  });
}

class DriverWalletView extends StatefulWidget {
  const DriverWalletView({super.key});

  @override
  State<DriverWalletView> createState() => _DriverWalletViewState();
}

class _DriverWalletViewState extends State<DriverWalletView> {
  final DriverController driverController = Get.find();
  final AuthController authController = AuthController.to;

  final RxList<PaymentModel> recentTransactions = <PaymentModel>[].obs;
  final RxList<TripModel> recentTrips = <TripModel>[].obs;
  final RxBool isLoadingTransactions = false.obs;
  final RxBool isLoadingTrips = false.obs;

  @override
  void initState() {
    super.initState();
    _loadDynamicData();
    driverController.fetchEarningsOverview();
    _ensureBalanceIsUpToDate();
  }

  Widget _buildQuickActions() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 15),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'إجراءات سريعة',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 20),
          Row(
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
                      BaseWalletHelper.showWithdrawDialog(userType: 'driver'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              Expanded(
                child: _buildQuickActionButton(
                  'تاريخ المعاملات',
                  Icons.history,
                  Colors.blue,
                  () => _showTransactionHistory(),
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: _buildQuickActionButton(
                  'إحصائيات مفصلة',
                  Icons.analytics,
                  Colors.deepPurple,
                  () => _showDetailedStatistics(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _ensureBalanceIsUpToDate() async {
    final userId = authController.currentUser.value?.id;
    if (userId == null) return;

    try {
      final userDoc =
          await BackendAdapter.instance.collection('users').doc(userId).get();

      if (userDoc.exists) {
        final data = userDoc.data();
        final balance = (data?['balance'] ?? 0).toDouble();

        if (authController.currentUser.value != null) {
          authController.currentUser.value =
              authController.currentUser.value!.copyWith(
            balance: balance,
            additionalData: authController.currentUser.value!.additionalData,
          );
        }
        driverController.currentBalance.value = balance;
      }
    } catch (e) {
      logger.w('⚠️ خطأ في تحديث الرصيد: $e');
    }
  }

  Future<void> _loadDynamicData() async {
    await _loadRecentTransactions();
    await _loadRecentTrips();
  }

  Future<void> _loadRecentTransactions() async {
    try {
      isLoadingTransactions.value = true;
      final userId = authController.currentUser.value?.id;
      if (userId == null) return;

      final transactions = await _getRecentTransactions(userId);
      recentTransactions.value = transactions;
    } catch (e) {
      logger.w('خطأ في تحميل المعاملات: $e');
    } finally {
      isLoadingTransactions.value = false;
    }
  }

  Future<void> _loadRecentTrips() async {
    try {
      isLoadingTrips.value = true;
      final userId = authController.currentUser.value?.id;
      if (userId == null) return;

      final trips = await _getRecentTrips(userId);
      recentTrips.value = trips;
    } catch (e) {
      logger.w('خطأ في تحميل الرحلات: $e');
    } finally {
      isLoadingTrips.value = false;
    }
  }

  Future<List<PaymentModel>> _getRecentTransactions(String userId) async {
    try {
      List<PaymentModel> allTransactions = [];

      final transactionsSnapshot = await BackendAdapter.instance
          .collection('transactions')
          .where('userId', isEqualTo: userId)
          .orderBy('createdAt', descending: true)
          .limit(20)
          .get();

      for (var doc in transactionsSnapshot.docs) {
        final data = doc.data();
        allTransactions.add(PaymentModel(
          id: doc.id,
          userId: userId,
          amount: (data['amount'] ?? 0.0).toDouble(),
          method: _mapTransactionTypeToPaymentMethod(data['type']),
          status: data['status'] ?? 'completed',
          description: data['description'],
          createdAt:
              (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
        ));
      }

      final paymentSnapshot = await BackendAdapter.instance
          .collection('payment_transactions')
          .where('driverId', isEqualTo: userId)
          .orderBy('timestamp', descending: true)
          .limit(20)
          .get();

      for (var doc in paymentSnapshot.docs) {
        final data = doc.data();
        final driverEarnings = (data['driverEarnings'] ?? 0.0).toDouble();
        final paymentMethod = data['paymentMethod'] ?? 'cash';

        allTransactions.add(PaymentModel(
          id: doc.id,
          userId: userId,
          amount: driverEarnings,
          method: paymentMethod == 'cash'
              ? PaymentMethod.cash
              : PaymentMethod.wallet,
          status: 'completed',
          description:
              'رحلة #${(data['tripId'] ?? '').substring(0, 8)} - صافي ربح ${driverEarnings.toStringAsFixed(0)} د.ع',
          createdAt:
              (data['timestamp'] as Timestamp?)?.toDate() ?? DateTime.now(),
        ));
      }

      final debtsSnapshot = await BackendAdapter.instance
          .collection('driver_debts')
          .where('driverId', isEqualTo: userId)
          .orderBy('createdAt', descending: true)
          .limit(20)
          .get();

      for (var doc in debtsSnapshot.docs) {
        final data = doc.data();
        final amount = (data['amount'] ?? 0.0).toDouble();
        final status = data['status'] ?? 'pending';

        allTransactions.add(PaymentModel(
          id: doc.id,
          userId: userId,
          amount: -amount,
          method: PaymentMethod.cash,
          status: status,
          description: data['description'] ?? 'عمولة رحلة نقدية',
          createdAt:
              (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
        ));
      }

      allTransactions.sort((a, b) => b.createdAt.compareTo(a.createdAt));

      return allTransactions.take(10).toList();
    } catch (e) {
      logger.w('خطأ في جلب المعاملات: $e');
      return [];
    }
  }

  PaymentMethod _mapTransactionTypeToPaymentMethod(String? type) {
    switch (type) {
      case 'credit':
        return PaymentMethod.wallet;
      case 'debit':
        return PaymentMethod.wallet;
      case 'trip_payment':
        return PaymentMethod.cash;
      case 'refund':
        return PaymentMethod.wallet;
      default:
        return PaymentMethod.cash;
    }
  }

  Future<List<TripModel>> _getRecentTrips(String userId) async {
    try {
      final snapshot = await BackendAdapter.instance
          .collection('trips')
          .where('driverId', isEqualTo: userId)
          .where('status', isEqualTo: 'completed')
          .orderBy('completedAt', descending: true)
          .limit(10)
          .get();

      return snapshot.docs.map((doc) {
        final data = doc.data();
        data['id'] = doc.id;
        return TripModel.fromMap(data);
      }).toList();
    } catch (e) {
      logger.w('خطأ في جلب الرحلات: $e');
      return [];
    }
  }

  String _getTransactionTitle(PaymentModel transaction) {
    if (transaction.amount < 0) {
      return 'عمولة رحلة نقدية';
    }

    switch (transaction.method) {
      case PaymentMethod.wallet:
        return 'شحن محفظة';
      case PaymentMethod.cash:
        return 'ربح رحلة';
      case PaymentMethod.card:
        return 'دفع ببطاقة';
      case PaymentMethod.discountCode:
        return 'كود خصم';
      default:
        return transaction.description ?? 'معاملة مالية';
    }
  }

  String _getTransactionAmount(PaymentModel transaction) {
    final prefix = transaction.amount >= 0 ? '+ ' : '- ';
    final amount = IraqiCurrencyHelper.roundDownTo250(transaction.amount.abs());
    return '$prefix$amount د.ع';
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final difference = now.difference(date);

    if (difference.inDays == 0) {
      return 'اليوم ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    } else if (difference.inDays == 1) {
      return 'أمس ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    } else if (difference.inDays < 7) {
      return 'منذ ${difference.inDays} أيام';
    } else {
      return '${date.day}/${date.month}/${date.year}';
    }
  }

  IconData _getTransactionIcon(PaymentModel transaction) {
    switch (transaction.method) {
      case PaymentMethod.wallet:
        return Icons.account_balance_wallet;
      case PaymentMethod.cash:
        return Icons.money;
      case PaymentMethod.card:
        return Icons.credit_card;
      case PaymentMethod.discountCode:
        return Icons.discount;
      default:
        return Icons.payment;
    }
  }

  Color _getTransactionColor(PaymentModel transaction) {
    if (transaction.amount >= 0) {
      return Colors.green;
    } else {
      return Colors.red;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[100],
      appBar: AppBar(
        title: const Text('المحفظة'),
        backgroundColor: Colors.blue,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            onPressed: () =>
                BaseWalletHelper.showWithdrawDialog(userType: 'driver'),
            icon: const Icon(Icons.account_balance),
            tooltip: 'سحب الأموال',
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await driverController.loadEarningsData();
          await authController
              .loadUserData(authController.currentUser.value!.id);
          await _loadDynamicData();
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Column(
            children: [
              _buildBalanceCard(),
              const SizedBox(height: 20),
              _buildQuickActions(),
              const SizedBox(height: 20),
              _buildEarningsOverview(),
              const SizedBox(height: 20),
              _buildTransactionHistory(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBalanceCard() {
    return Container(
      margin: const EdgeInsets.all(15),
      padding: const EdgeInsets.all(25),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.blue, Colors.blueAccent],
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.blue.withOpacity(0.3),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.account_balance_wallet,
                color: Colors.white,
                size: 30,
              ),
              const SizedBox(width: 10),
              const Text(
                'الرصيد الحالي',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Text(
                  'متاح للسحب',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Obx(() {
            final userBalance =
                authController.currentUser.value?.balance ?? 0.0;

            final roundedBalance =
                IraqiCurrencyHelper.roundDownTo250(userBalance);
            return Text(
              '$roundedBalance د.ع',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 36,
                fontWeight: FontWeight.bold,
              ),
            );
          }),
          const SizedBox(height: 10),
          Text(
            'آخر تحديث: ${DateTime.now().hour}:${DateTime.now().minute.toString().padLeft(2, '0')}',
            style: TextStyle(
              color: Colors.white.withOpacity(0.8),
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEarningsOverview() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 15),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'نظرة عامة على الأرباح',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: _buildEarningsCard(
                  'اليوم',
                  Obx(() => Text(
                        '${IraqiCurrencyHelper.roundDownTo250(driverController.todayEarnings.value)} د.ع',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.blue,
                        ),
                      )),
                  Icons.today,
                  Colors.blue,
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: _buildEarningsCard(
                  'الأسبوع',
                  Obx(() => Text(
                        '${IraqiCurrencyHelper.roundDownTo250(driverController.weekEarnings.value)} د.ع',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.green,
                        ),
                      )),
                  Icons.calendar_view_week,
                  Colors.green,
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              Expanded(
                child: _buildEarningsCard(
                  'الشهر',
                  Obx(() => Text(
                        '${IraqiCurrencyHelper.roundDownTo250(driverController.monthEarnings.value)} د.ع',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.purple,
                        ),
                      )),
                  Icons.calendar_month,
                  Colors.purple,
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: _buildEarningsCard(
                  'الرحلات',
                  Obx(() => Text(
                        '${driverController.completedTripsToday.value} رحلة',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.orange,
                        ),
                      )),
                  Icons.directions_car,
                  Colors.orange,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEarningsCard(
      String title, Widget amount, IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 30),
          const SizedBox(height: 10),
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: color,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 5),
          amount,
        ],
      ),
    );
  }

  Widget _buildQuickActionButton(
      String title, IconData icon, Color color, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 30),
            const SizedBox(height: 10),
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: color,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  final RxBool showAllTransactions = false.obs;

  Widget _buildTransactionHistory() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 15),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.blue.shade50, Colors.white],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.history_rounded,
                  color: Colors.blueAccent, size: 22),
              const SizedBox(width: 8),
              const Text(
                'المعاملات الأخيرة',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              Obx(() {
                return TextButton.icon(
                  onPressed: () => showAllTransactions.toggle(),
                  icon: Icon(
                    showAllTransactions.value
                        ? Icons.expand_less_rounded
                        : Icons.arrow_back_ios_new_rounded,
                    size: 14,
                  ),
                  label: Text(
                    showAllTransactions.value ? 'عرض أقل' : 'عرض الكل',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.blueAccent,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  ),
                );
              }),
            ],
          ),
          const SizedBox(height: 15),
          Obx(() {
            if (isLoadingTransactions.value) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(25),
                  child: CircularProgressIndicator(color: Colors.blueAccent),
                ),
              );
            }

            final List<Map<String, dynamic>> combinedList = [
              ...recentTransactions
                  .map((t) => {'type': 'transaction', 'data': t}),
              ...recentTrips.map((t) => {'type': 'trip', 'data': t}),
            ];

            if (combinedList.isEmpty) {
              return Container(
                padding: const EdgeInsets.all(40),
                alignment: Alignment.center,
                child: Column(
                  children: [
                    Icon(Icons.receipt_long_rounded,
                        size: 56, color: Colors.grey[400]),
                    const SizedBox(height: 14),
                    Text(
                      'لا توجد معاملات حديثة',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey[700],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'ستظهر هنا آخر الحركات والرحلات الخاصة بك',
                      style: TextStyle(fontSize: 13, color: Colors.grey[500]),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              );
            }

            final displayedList = showAllTransactions.value
                ? combinedList
                : combinedList.take(5).toList();

            return Column(
              children: displayedList.map((entry) {
                final String type = entry['type'];
                final dynamic data = entry['data'];

                if (type == 'transaction') {
                  final transaction = data;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeInOut,
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.05),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: _buildTransactionItem(
                      _getTransactionTitle(transaction),
                      _getTransactionAmount(transaction),
                      _formatDate(transaction.createdAt),
                      _getTransactionIcon(transaction),
                      _getTransactionColor(transaction),
                    ),
                  );
                } else {
                  final trip = data;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeInOut,
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.05),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: _buildTransactionItem(
                      'رحلة إلى ${cleanAddress(trip.destinationLocation.address)}',
                      '+ ${IraqiCurrencyHelper.roundDownTo250(trip.fare * 0.8)} د.ع',
                      _formatDate(trip.completedAt ?? trip.createdAt),
                      Icons.directions_car_rounded,
                      Colors.green,
                    ),
                  );
                }
              }).toList(),
            );
          }),
        ],
      ),
    );
  }

  String cleanAddress(String address) {
    if (address.isEmpty) return '';

    List<String> parts = address.split(RegExp(r'[-,]'));

    parts = parts.where((p) {
      p = p.trim();
      return RegExp(r'[a-zA-Zء-ي]').hasMatch(p);
    }).toList();

    return parts.take(2).join(' - ').trim();
  }

  Widget _buildTransactionItem(
      String title, String amount, String date, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withOpacity(0.1),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  date,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey[600],
                  ),
                ),
              ],
            ),
          ),
          Text(
            amount,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  void _showWithdrawDialogOLD() {
    final TextEditingController amountController = TextEditingController();
    final TextEditingController phoneController = TextEditingController();
    final RxString withdrawMethod = 'manual'.obs;

    Get.dialog(
      AlertDialog(
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.green.shade50,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.account_balance,
                  color: Colors.green, size: 24),
            ),
            const SizedBox(width: 12),
            const Text('سحب الأرباح'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.green.shade200),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.account_balance_wallet,
                        color: Colors.green, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      'الرصيد المتاح: ',
                      style: TextStyle(color: Colors.grey[700], fontSize: 14),
                    ),
                    Text(
                      '${IraqiCurrencyHelper.roundDownTo250(authController.currentUser.value?.balance ?? 0.0)} د.ع',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: Colors.green,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text('طريقة السحب:',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Obx(() => Column(
                    children: [
                      RadioListTile<String>(
                        value: 'manual',
                        groupValue: withdrawMethod.value,
                        onChanged: (v) => withdrawMethod.value = v!,
                        title: const Text('سحب يدوي (عبر الإدارة)'),
                        subtitle: const Text('يتم التحويل خلال 24 ساعة',
                            style: TextStyle(fontSize: 12)),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                      RadioListTile<String>(
                        value: 'zaincash',
                        groupValue: withdrawMethod.value,
                        onChanged: (v) => withdrawMethod.value = v!,
                        title: Row(
                          children: [
                            const Text('زين كاش'),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.orange.shade100,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text('قريباً',
                                  style: TextStyle(
                                      fontSize: 10, color: Colors.orange)),
                            ),
                          ],
                        ),
                        subtitle: const Text('تحويل فوري إلى زين كاش',
                            style: TextStyle(fontSize: 12)),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ],
                  )),
              const SizedBox(height: 16),
              TextField(
                controller: amountController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'المبلغ المراد سحبه *',
                  suffixText: 'د.ع',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.payments),
                  helperText: 'الحد الأدنى: 50 د.ع',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: phoneController,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'رقم الهاتف *',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.phone),
                  helperText: 'للتواصل معك بخصوص السحب',
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 18, color: Colors.blue),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'سيتم إرسال طلبك للإدارة وسيتم التواصل معك خلال 24 ساعة لإتمام التحويل',
                        style: TextStyle(fontSize: 12, color: Colors.black87),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: const Text('إلغاء'),
          ),
          Obx(() => ElevatedButton.icon(
                onPressed: () {
                  final amount = double.tryParse(amountController.text);
                  final phone = phoneController.text.trim();

                  if (amount == null || amount < 50) {
                    Get.snackbar(
                      'خطأ',
                      'الحد الأدنى للسحب 50 د.ع',
                      snackPosition: SnackPosition.BOTTOM,
                      backgroundColor: Colors.red,
                      colorText: Colors.white,
                    );
                    return;
                  }

                  if (phone.isEmpty) {
                    Get.snackbar(
                      'خطأ',
                      'يرجى إدخال رقم هاتفك',
                      snackPosition: SnackPosition.BOTTOM,
                      backgroundColor: Colors.red,
                      colorText: Colors.white,
                    );
                    return;
                  }

                  Get.back();
                  _processWithdraw(amount, phone, withdrawMethod.value);
                },
                icon: const Icon(Icons.check_circle),
                label: const Text('إرسال الطلب'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green,
                  foregroundColor: Colors.white,
                ),
              )),
        ],
      ),
    );
  }

  Future<void> _processWithdraw(
      double amount, String phone, String method) async {
    final userId = authController.currentUser.value?.id;
    final currentBalance = authController.currentUser.value?.balance ?? 0.0;

    if (amount > currentBalance) {
      Get.snackbar(
        'خطأ',
        'المبلغ أكبر من الرصيد المتاح',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
      return;
    }

    try {
      await BackendAdapter.instance.collection('withdrawal_requests').add({
        'userId': userId,
        'userName': authController.currentUser.value?.name ?? '',
        'userType': 'driver',
        'phone': phone,
        'amount': amount,
        'method': method,
        'status': 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'processedAt': null,
        'processedBy': null,
        'notes': '',
      });

      Get.snackbar(
        'تم إرسال الطلب ✅',
        'سيتم مراجعة طلبك والتواصل معك على $phone\nخلال 24 ساعة',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.green,
        colorText: Colors.white,
        duration: const Duration(seconds: 4),
      );
    } catch (e) {
      logger.e('خطأ في إرسال طلب السحب: $e');
      Get.snackbar(
        'خطأ',
        'فشل في إرسال الطلب. يرجى المحاولة مرة أخرى',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  void _showTransactionHistory() {
    Get.bottomSheet(
      Container(
        height: Get.height * 0.7,
        padding: const EdgeInsets.all(20),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'تاريخ المعاملات',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Get.back(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _loadDynamicData,
                child: Obx(() {
                  if (isLoadingTransactions.value) {
                    return const Center(
                      child: CircularProgressIndicator(),
                    );
                  }

                  if (recentTransactions.isEmpty && recentTrips.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.receipt_long,
                            size: 64,
                            color: Colors.grey[400],
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'لا توجد معاملات',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w500,
                              color: Colors.grey[600],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'ستظهر هنا المعاملات والرحلات الجديدة',
                            style: TextStyle(
                              fontSize: 14,
                              color: Colors.grey[500],
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    );
                  }

                  return ListView(
                    children: [
                      ...recentTransactions
                          .map((transaction) => _buildTransactionItem(
                                _getTransactionTitle(transaction),
                                _getTransactionAmount(transaction),
                                _formatDate(transaction.createdAt),
                                _getTransactionIcon(transaction),
                                _getTransactionColor(transaction),
                              )),
                      ...recentTrips.map((trip) => _buildTransactionItem(
                            'رحلة إلى ${cleanAddress(trip.destinationLocation.address)}',
                            '+ ${IraqiCurrencyHelper.roundDownTo250(trip.fare * 0.8)} د.ع',
                            _formatDate(trip.completedAt ?? trip.createdAt),
                            Icons.directions_car_rounded,
                            Colors.green,
                          )),
                    ],
                  );
                }),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showEarningsReport() {
    Get.snackbar(
      'قريباً',
      'تقرير الأرباح سيكون متاحاً قريباً',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.orange,
      colorText: Colors.white,
    );
  }

  Future<Map<String, dynamic>> _redeemDiscountCode(String code) async {
    try {
      if (code.length < 6) {
        return {
          'success': false,
          'message': 'كود الخصم يجب أن يكون 6 أحرف على الأقل',
        };
      }

      await Future.delayed(const Duration(seconds: 2));

      const discountAmount = 25.0;
      await authController.updateBalance(discountAmount);

      await _recordDiscountTransaction(code, discountAmount);

      return {
        'success': true,
        'message':
            'تم استخدام كود الخصم بنجاح! تم إضافة $discountAmount د.ع إلى محفظتك',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'حدث خطأ أثناء استخدام الكود: $e',
      };
    }
  }

  Future<void> _recordDiscountTransaction(String code, double amount) async {
    try {
      final userId = authController.currentUser.value?.id;
      if (userId == null) return;

      await BackendAdapter.instance.collection('payments').add({
        'userId': userId,
        'amount': amount,
        'method': 'discountCode',
        'description': 'كود خصم: $code',
        'status': 'completed',
        'createdAt': DateTime.now(),
        'updatedAt': DateTime.now(),
      });
    } catch (e) {
      logger.w('خطأ في تسجيل معاملة كود الخصم: $e');
    }
  }

  Future<void> _refreshAllData() async {
    try {
      Get.dialog(
        const AlertDialog(
          content: Row(
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 16),
              Text('جاري تحديث البيانات...'),
            ],
          ),
        ),
      );

      await Future.wait([
        driverController.loadEarningsData(),
        authController.loadUserData(authController.currentUser.value!.id),
        _loadDynamicData(),
      ]);

      Get.back();
      Get.snackbar(
        'نجح',
        'تم تحديث جميع البيانات بنجاح',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.green,
        colorText: Colors.white,
      );
    } catch (e) {
      Get.back();
      Get.snackbar(
        'خطأ',
        'حدث خطأ أثناء تحديث البيانات',
        snackPosition: SnackPosition.BOTTOM,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  void _showDetailedStatistics() {
    Get.bottomSheet(
      Container(
        height: Get.height * 0.6,
        padding: const EdgeInsets.all(20),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(20),
            topRight: Radius.circular(20),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'إحصائيات مفصلة',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Get.back(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    _buildDetailedStatCard(
                      'إجمالي الرحلات',
                      '${recentTrips.length} رحلة',
                      Icons.directions_car,
                      Colors.blue,
                    ),
                    _buildDetailedStatCard(
                      'إجمالي المعاملات',
                      '${recentTransactions.length} معاملة',
                      Icons.receipt_long,
                      Colors.green,
                    ),
                    _buildDetailedStatCard(
                      'متوسط الرحلة',
                      '25 د.ع',
                      Icons.trending_up,
                      Colors.orange,
                    ),
                    _buildDetailedStatCard(
                      'أفضل يوم',
                      'السبت',
                      Icons.star,
                      Colors.purple,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailedStatCard(
      String title, String value, IconData icon, Color color) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 32),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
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
