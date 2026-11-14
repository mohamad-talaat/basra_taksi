import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:basra_taksi/services/data_service.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/main.dart';

class DriverPaymentConfirmationView extends StatefulWidget {
  const DriverPaymentConfirmationView({super.key});

  @override
  State<DriverPaymentConfirmationView> createState() =>
      _DriverPaymentConfirmationViewState();
}

class _DriverPaymentConfirmationViewState
    extends State<DriverPaymentConfirmationView> with WidgetsBindingObserver {
  final _amountController = TextEditingController();
  final _storage = GetStorage();
  final _db = DataService();
  TripModel? _trip;
  TripModel get trip => _trip!;
  set trip(TripModel t) => _trip = t;
  bool _isLoading = false;
  Color _inputColor = Colors.orange;
  bool _isElectronicPayment = false;

  /// 🛡️ A trip whose fare (and newFare override) is zero or missing is
  /// almost certainly the result of the rider booking before the fare
  /// estimate finished calculating. There is no valid amount to collect
  /// or validate against, so we must not force the driver to manually
  /// type a number here — that manual number is what was causing
  /// incorrect commission/debt deductions from the driver's wallet.
  bool get _isZeroFareTrip => _roundToNearest250(trip.newFare ?? trip.fare) <= 0;

  Future<void> _confirmPayment() async {
    final displayFare = _roundToNearest250(trip.newFare ?? trip.fare);

    
    // 🛡️ Zero-fare safeguard: skip manual amount collection entirely and
    // tell the server explicitly that this is a zero-fare completion so it
    // can avoid charging any commission/debt against the driver's wallet.
    if (_isZeroFareTrip) {
      setState(() => _isLoading = true);
      try {
        final api = UnifiedApiService.to;
        final response = await api.processTripPayment(
          tripId: trip.id,
          receivedAmount: 0,
        );

        if (response['success'] == true) {
          logger.i('✅ تم إنهاء رحلة بقيمة صفرية بدون تحصيل');
          _storage.write('paymentLock', {
            'tripId': trip.id,
            'status': 'confirmed',
            'timestamp': DateTime.now().toIso8601String(),
          });
          if (mounted) {
            Get.offNamed(AppRoutes.TRIP_RATING, arguments: {
              'trip': trip,
              'isDriver': true,
            });
          }
        } else {
          final errorMessage =
              response['message'] ?? 'فشل في إنهاء الرحلة. حاول مرة أخرى.';
          _showError(errorMessage);
          setState(() => _isLoading = false);
        }
      } catch (e) {
        logger.e('❌ خطأ فادح في إنهاء رحلة بقيمة صفرية: $e');
        setState(() => _isLoading = false);
        _showError('حدث خطأ أثناء الاتصال بالسيرفر');
      }
      return;
    }

    final receivedAmount = _isElectronicPayment
        ? displayFare
        : (double.tryParse(_amountController.text) ?? 0);

    if (!_isElectronicPayment) {
      if (receivedAmount <= 0) {
        _showError('يرجى إدخال مبلغ صحيح');
        return;
      }
      if (receivedAmount < displayFare) {
        _showError('المبلغ المستلم أقل من قيمة الرحلة');
        return;
      }
    }

    setState(() => _isLoading = true);

    try {
      final api = UnifiedApiService.to;
      final response = await api.processTripPayment(
        tripId: trip.id,
        receivedAmount: receivedAmount,
      );

      if (response['success'] == true) {
        logger.i('✅ تم تأكيد ومعالجة الدفع بنجاح عبر السيرفر');

        _storage.write('paymentLock', {
          'tripId': trip.id,
          'status': 'confirmed',
          'timestamp': DateTime.now().toIso8601String(),
        });

        if (mounted) {
          Get.offNamed(AppRoutes.TRIP_RATING, arguments: {
            'trip': trip,
            'isDriver': true,
          });
        }
      } else {
        final errorMessage =
            response['message'] ?? 'فشل في معالجة الدفع. حاول مرة أخرى.';
        _showError(errorMessage);
        setState(() => _isLoading = false);
      }
    } catch (e) {
      logger.e('❌ خطأ فادح في تأكيد الدفع: $e');
      setState(() => _isLoading = false);
      _showError('حدث خطأ أثناء الاتصال بالسيرفر');
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initTrip();
    _amountController.addListener(_onAmountChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_isElectronicPayment && mounted) {
        Future.delayed(const Duration(milliseconds: 1500), () {
          if (mounted && !_isLoading) {
            _confirmPayment();
          }
        });
      }
    });
  }
void _initTrip() {
    final args = Get.arguments;

    if (args != null) {
      if (args is Map && args['trip'] != null) {
        trip = args['trip'];
      } else if (args is TripModel) {
        trip = args;
      }

      _lockPaymentSession();

      final paymentMethod = trip.paymentMethod ?? 'cash';
      _isElectronicPayment = paymentMethod != 'cash';

      double fareToUse = (trip.newFare != null && trip.newFare! > 0)
          ? trip.newFare!
          : trip.fare;

      final displayFare = _roundToNearest250(fareToUse);

      _amountController.text = displayFare.toInt().toString();

      _onAmountChanged();

      
      _fetchLatestTripData(trip.id);

      if (_isElectronicPayment) {
        logger.i('💳 دفع إلكتروني - سيتم التأكيد تلقائيًا');
      }
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _recoverTripOrRedirect();
        }
      });
    }
  }
  Future<void> _fetchLatestTripData(String tripId) async {
    try {
      final api = UnifiedApiService.to;
      final res = await api.getTripById(tripId);
      if (!mounted) return;

      if (res['success'] == true && res['trip'] != null) {
        final updated = TripModel.fromMap(Map<String, dynamic>.from(res['trip']));
        
        setState(() {
          _trip = updated;
          _isElectronicPayment = (updated.paymentMethod ?? 'cash') != 'cash';
          
          double fareToUse = (updated.newFare != null && updated.newFare! > 0)
              ? updated.newFare!
              : updated.fare;

          final displayFare = _roundToNearest250(fareToUse);
          _amountController.text = displayFare.toInt().toString();
          _onAmountChanged();
        });
      }
    } catch (e) {
      logger.e('❌ خطأ أثناء جلب تحديثات الرحلة: $e');
    }
  }

  void _recoverTripOrRedirect() {
    final lock = _storage.read('paymentLock');

    if (lock == null || lock['status'] != 'pending') {
      Get.offAllNamed(AppRoutes.DRIVER_HOME);
      return;
    }

    if (lock['expiresAt'] != null) {
      final expiry = DateTime.tryParse(lock['expiresAt']);
      if (expiry != null && DateTime.now().isAfter(expiry)) {
        logger.w('⏰ Payment lock expired');
        _storage.remove('paymentLock');
        Get.offAllNamed(AppRoutes.DRIVER_HOME);
        return;
      }
    }

    final tripId = lock['tripId'] as String?;
    if (tripId == null || tripId.isEmpty) {
      _storage.remove('paymentLock');
      Get.offAllNamed(AppRoutes.DRIVER_HOME);
      return;
    }

    try {
      final controller = Get.find<DriverController>();
      final currentTrip = controller.currentTrip.value;
      if (currentTrip != null && currentTrip.id == tripId) {
        _applyRecoveredTrip(currentTrip);
        return;
      }
    } catch (_) {}

    _fetchTripAndRecover(tripId);
  }

  Future<void> _fetchTripAndRecover(String tripId) async {
    setState(() => _isLoading = true);
    try {
      final api = UnifiedApiService.to;
      final res = await api.getTripById(tripId);
      if (!mounted) return;

      if (res['success'] == true && res['trip'] != null) {
        final recovered =
            TripModel.fromMap(Map<String, dynamic>.from(res['trip']));

        if (recovered.status == TripStatus.cancelled) {
          _storage.remove('paymentLock');
          Get.offAllNamed(AppRoutes.DRIVER_HOME);
          return;
        }

        _applyRecoveredTrip(recovered);
      } else {
        logger.w('⚠️ لم يتم إيجاد الرحلة في السيرفر');
        _storage.remove('paymentLock');
        Get.offAllNamed(AppRoutes.DRIVER_HOME);
      }
    } catch (e) {
      logger.e('❌ خطأ في جلب الرحلة: $e');
      if (mounted) Get.offAllNamed(AppRoutes.DRIVER_HOME);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _applyRecoveredTrip(TripModel recovered) {
    if (!mounted) return;
    setState(() {
      trip = recovered;
      double fareToUse = (recovered.newFare != null && recovered.newFare! > 0)
          ? recovered.newFare!
          : recovered.fare;
      final displayFare = _roundToNearest250(fareToUse);
      _amountController.text = displayFare.toInt().toString();
      _isElectronicPayment = (recovered.paymentMethod ?? 'cash') != 'cash';
      _isLoading = false;
    });

    if (_isElectronicPayment) {
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted && !_isLoading) _confirmPayment();
      });
    }
  }

  void _lockPaymentSession() {
    _storage.write('paymentLock', {
      'tripId': trip.id,
      'status': 'pending',
      'timestamp': DateTime.now().toIso8601String(),
      'expiresAt':
          DateTime.now().add(const Duration(minutes: 10)).toIso8601String(),
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final lock = _storage.read('paymentLock');

      if (lock != null && lock['expiresAt'] != null) {
        final expiry = DateTime.tryParse(lock['expiresAt']);
        if (expiry != null && DateTime.now().isAfter(expiry)) {
          logger.w('⏰ Payment lock expired on resume');
          _storage.remove('paymentLock');
          Get.offAllNamed(AppRoutes.DRIVER_HOME);
          return;
        }
      }

      if (lock != null && lock['status'] == 'pending') {
        _verifyTripExists();
      } else if (lock?['status'] == 'confirmed') {
        Get.offAllNamed(AppRoutes.DRIVER_HOME);
      }
    }
  }

  Future<void> _verifyTripExists() async {
    try {
      final res = await UnifiedApiService.to.getTripById(trip.id);
      if (!mounted) return;
      final tripData = res['trip'] as Map<String, dynamic>?;
      if (tripData == null) {
        logger.w('🚫 Trip not found on resume check');
        _storage.remove('paymentLock');
        Get.offAllNamed(AppRoutes.DRIVER_HOME);
        return;
      }
      final tripStatus = tripData['status'] as String?;
      if (tripStatus == 'cancelled') {
        logger.w('🚫 Trip cancelled - exiting payment');
        _storage.remove('paymentLock');
        Get.offAllNamed(AppRoutes.DRIVER_HOME);
      }
    } catch (e) {
      logger.e('❌ Error verifying trip: $e');
    }
  }

  void _onAmountChanged() {
    final amount = double.tryParse(_amountController.text) ?? 0;
    final displayFare = _roundToNearest250(trip.newFare ?? trip.fare);
    if (mounted) {
      setState(() {
        _inputColor = amount < displayFare
            ? Colors.red
            : amount == displayFare
                ? Colors.orange
                : Colors.green;
      });
    }
  }

  double _roundToNearest250(double amount) {
    if (amount <= 0) return 0;
    double rounded = (amount / 250).round() * 250.0;
    return rounded > 0 ? rounded : amount;
  }

  void _showError(String message) {
    Get.snackbar('خطأ', message,
        backgroundColor: Colors.red, colorText: Colors.white);
  }
 
   @override
  Widget build(BuildContext context) {
    if (_trip == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    
    final double fare = trip.fare;
    final double? newFare = trip.newFare;
    final double? originalFare = trip.originalFare;
    final double? discountAmount = trip.discountAmount;

    
    final double finalNetPrice = (newFare != null && newFare > 0 && newFare < fare) 
        ? newFare 
        : fare;

    
    final double originalPrice = (originalFare != null && originalFare > finalNetPrice)
        ? originalFare
        : ((newFare != null && newFare < fare) ? fare : finalNetPrice);

    
    final double discountVal = (discountAmount != null && discountAmount > 0)
        ? discountAmount
        : (originalPrice > finalNetPrice ? (originalPrice - finalNetPrice) : 0.0);

    final bool hasDiscount = discountVal > 0;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        _showError('يجب تأكيد المبلغ أولاً');
      },
      child: Scaffold(
        backgroundColor: Colors.grey.shade50,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('تأكيد المبلغ'),
          backgroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 20),
              _buildWarningBannerWithParams(hasDiscount, discountVal, finalNetPrice, originalPrice),
              const SizedBox(height: 40),
              
              
              if (hasDiscount) ...[
                _buildAmountRow('السعر الإجمالي قبل الخصم',
                    _roundToNearest250(originalPrice).toStringAsFixed(0)),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.green.shade200),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.discount,
                          color: Colors.green.shade700, size: 20),
                      const SizedBox(width: 8),
                      Text(
                        'خصم ${discountVal.toStringAsFixed(0)} دينار',
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.green.shade900,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _buildAmountRow('المبلغ المطلوب استلامه نقداً',
                    _roundToNearest250(finalNetPrice).toStringAsFixed(0),
                    isDiscounted: true),
              ] else
                _buildAmountRow('قيمة الرحلة',
                    _roundToNearest250(finalNetPrice).toStringAsFixed(0)),
                    
              const SizedBox(height: 30),
              if (_isZeroFareTrip) ...[
                _buildZeroFareNotice(),
                const SizedBox(height: 40),
              ] else if (!_isElectronicPayment) ...[
                _buildInputSectionWithParams(finalNetPrice),
                const SizedBox(height: 40),
              ] else ...[
                _buildElectronicPaymentInfo(),
                const SizedBox(height: 40),
              ],
              _buildConfirmButton(),
            ],
          ),
        ),
      ),
    );
  }
   Widget _buildWarningBannerWithParams(bool hasDiscount, double discountVal, double finalNetPrice, double originalPrice) {
    final collectCash = _roundToNearest250(finalNetPrice);
    final totalFare = _roundToNearest250(originalPrice);

    return Column(children: [
      if (!_isElectronicPayment)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.orange.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.orange.shade200),
          ),
          child: Row(
            children: [
              Icon(Icons.info_outline, color: Colors.orange.shade700),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'يرجى إدخال المبلغ المستلم من الراكب بدقة. يمكن إدخال مبلغ أكبر إذا لم تتوفر فكة، والباقي سيُضاف لرصيد الراكب.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.orange.shade900,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        )
      else
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.green.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.green.shade200),
          ),
          child: Row(
            children: [
              Icon(Icons.account_balance_wallet, color: Colors.green.shade700),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'تم خصم المبلغ من محفظة الراكب إلكترونيًا. لا حاجة لإدخال أي مبلغ.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.green.shade900,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      if (hasDiscount && discountVal > 0) ...[
        const SizedBox(height: 12),
        Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.blue.shade50, Colors.blue.shade100],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.blue.shade300, width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.blue.shade100.withOpacity(0.5),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                )
              ]
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.stars, color: Colors.blue.shade800, size: 26),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(
                      'تهانينا! تعويض الخصم مضمون 🎉',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.blue.shade900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    RichText(
                      text: TextSpan(
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.blue.shade900,
                          height: 1.6,
                        ),
                        children: [
                          const TextSpan(text: 'هذه الرحلة مدعومة بكوبون خصم. ستحصل من الراكب نقداً على '),
                          TextSpan(
                            text: '${collectCash.toInt()} د.ع',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orange),
                          ),
                          const TextSpan(text: ' فقط، بينما سيقوم النظام تلقائياً بإضافة قيمة الخصم المتبقية البالغة '),
                          TextSpan(
                            text: '${discountVal.toInt()} د.ع',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green),
                          ),
                          const TextSpan(text: ' مباشرةً إلى محفظتك الإلكترونية ليرتفع صافي أرباحك إلى '),
                          TextSpan(
                            text: '${totalFare.toInt()} د.ع',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blue),
                          ),
                          const TextSpan(text: ' كاملة.'),
                        ],
                      ),
                    ),
                  ]))
            ]))
      ]
    ]);
  }

  Widget _buildInputSectionWithParams(double finalNetPrice) {
    final receivedAmount = double.tryParse(_amountController.text) ?? 0;
    final displayFare = _roundToNearest250(finalNetPrice);
    final changeAmount =
        receivedAmount > displayFare ? receivedAmount - displayFare : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'المبلغ المستلم',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Colors.black87,
          ),
          textAlign: TextAlign.right,
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: Colors.grey.shade200,
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              IconButton(
                icon: Icon(Icons.close, color: Colors.grey.shade600),
                onPressed: () => _amountController.clear(),
              ),
              Expanded(
                child: TextField(
                  controller: _amountController,
                  textAlign: TextAlign.right,
                  keyboardType: TextInputType.number,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: _inputColor,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: '0',
                    hintStyle: TextStyle(color: Colors.grey),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (changeAmount > 0) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.green.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.green.shade200),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${changeAmount.toStringAsFixed(0)} دينار',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.green.shade900,
                  ),
                ),
                Row(
                  children: [
                    Icon(Icons.account_balance_wallet,
                        color: Colors.green.shade700, size: 18),
                    const SizedBox(width: 6),
                    Text(
                      'تحويل الي الراكب',
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.green.shade900,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
 
   
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  
  

Widget _buildWarningBanner() {
    
    final discountVal = trip.discountAmount ?? 0.0;
    final hasDiscount = discountVal > 0 || (trip.originalFare != null && trip.originalFare! > trip.fare);
    
    final collectCash = _roundToNearest250(trip.fare);
    final totalFare = _roundToNearest250(trip.originalFare ?? (trip.fare + discountVal));

    return Column(children: [
      if (!_isElectronicPayment)
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.orange.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.orange.shade200),
          ),
          child: Row(
            children: [
              Icon(Icons.info_outline, color: Colors.orange.shade700),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'يرجى إدخال المبلغ المستلم من الراكب بدقة. يمكن إدخال مبلغ أكبر إذا لم تتوفر فكة، والباقي سيُضاف لرصيد الراكب.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.orange.shade900,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        )
      else
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.green.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.green.shade200),
          ),
          child: Row(
            children: [
              Icon(Icons.account_balance_wallet, color: Colors.green.shade700),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'تم خصم المبلغ من محفظة الراكب إلكترونيًا. لا حاجة لإدخال أي مبلغ.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.green.shade900,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      if (hasDiscount && discountVal > 0) ...[
        const SizedBox(height: 12),
        Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.blue.shade50, Colors.blue.shade100],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.blue.shade300, width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.blue.shade100.withOpacity(0.5),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                )
              ]
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.stars, color: Colors.blue.shade800, size: 26),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(
                      'تهانينا! تعويض الخصم مضمون 🎉',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.blue.shade900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    RichText(
                      text: TextSpan(
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.blue.shade900,
                          height: 1.6,
                        ),
                        children: [
                          const TextSpan(text: 'هذه الرحلة مدعومة بكوبون خصم. ستحصل من الراكب نقداً على '),
                          TextSpan(
                            text: '${collectCash.toInt()} د.ع',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orange),
                          ),
                          const TextSpan(text: ' فقط، بينما سيقوم النظام تلقائياً بإضافة قيمة الخصم المتبقية البالغة '),
                          TextSpan(
                            text: '${discountVal.toInt()} د.ع',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green),
                          ),
                          const TextSpan(text: ' مباشرةً إلى محفظتك الإلكترونية ليرتفع صافي أرباحك إلى '),
                          TextSpan(
                            text: '${totalFare.toInt()} د.ع',
                            style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blue),
                          ),
                          const TextSpan(text: ' كاملة.'),
                        ],
                      ),
                    ),
                  ]))
            ]))
      ]
    ]);
  } 

  Widget _buildAmountRow(String label, String amount,
      {bool isDiscounted = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Text(
                amount,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: isDiscounted ? Colors.green : Colors.orange,
                ),
              ),
              const SizedBox(width: 4),
              Text('دينار',
                  style: TextStyle(
                      fontSize: 14,
                      color: isDiscounted ? Colors.green : Colors.orange)),
            ],
          ),
          Text(label,
              style: const TextStyle(fontSize: 15, color: Colors.black87)),
        ],
      ),
    );
  }

  Widget _buildZeroFareNotice() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.red.shade50, Colors.red.shade100],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.red.shade300, width: 2),
      ),
      child: Column(
        children: [
          Icon(Icons.error_outline, color: Colors.red.shade700, size: 48),
          const SizedBox(height: 12),
          Text(
            'تعذر تحديد قيمة الرحلة',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Colors.red.shade900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'لم يتم حساب سعر هذه الرحلة بشكل صحيح عند الطلب، لذلك سيتم إنهاء الرحلة بدون تحصيل أي مبلغ وبدون خصم أي عمولة من محفظتك. لن يتم احتساب أي عمولة عليك لهذه الرحلة.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: Colors.red.shade900,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildElectronicPaymentInfo() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.green.shade50, Colors.green.shade100],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.green.shade300, width: 2),
      ),
      child: Column(
        children: [
          Icon(Icons.check_circle, color: Colors.green.shade700, size: 48),
          const SizedBox(height: 12),
          Text(
            '💳 دفع إلكتروني',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Colors.green.shade900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'تم خصم المبلغ من محفظة الراكب تلقائيًا',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              color: Colors.green.shade800,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.green),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  'جاري معالجة الدفع...',
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.green.shade900,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputSection() {
    final receivedAmount = double.tryParse(_amountController.text) ?? 0;
    final displayFare = _roundToNearest250(trip.newFare ?? trip.fare);
    final changeAmount =
        receivedAmount > displayFare ? receivedAmount - displayFare : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'المبلغ المستلم',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Colors.black87,
          ),
          textAlign: TextAlign.right,
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: Colors.grey.shade200,
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              IconButton(
                icon: Icon(Icons.close, color: Colors.grey.shade600),
                onPressed: () => _amountController.clear(),
              ),
              Expanded(
                child: TextField(
                  controller: _amountController,
                  textAlign: TextAlign.right,
                  keyboardType: TextInputType.number,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: _inputColor,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    hintText: '0',
                    hintStyle: TextStyle(color: Colors.grey),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (changeAmount > 0) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.green.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.green.shade200),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${changeAmount.toStringAsFixed(0)} دينار',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.green.shade900,
                  ),
                ),
                Row(
                  children: [
                    Icon(Icons.account_balance_wallet,
                        color: Colors.green.shade700, size: 18),
                    const SizedBox(width: 6),
                    Text(
                      'تحويل الي الراكب',
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.green.shade900,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildConfirmButton() {
    final isDisabled = _isElectronicPayment || _isLoading;

    return ElevatedButton(
      onPressed: isDisabled ? null : _confirmPayment,
      style: ElevatedButton.styleFrom(
        backgroundColor: _isZeroFareTrip
            ? Colors.red.shade600
            : (_isElectronicPayment ? Colors.green : Colors.orange),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        elevation: 2,
      ),
      child: _isLoading
          ? const SizedBox(
              height: 24,
              width: 24,
              child: CircularProgressIndicator(
                color: Colors.white,
                strokeWidth: 2,
              ),
            )
          : Text(
              _isZeroFareTrip
                  ? 'إنهاء الرحلة بدون تحصيل'
                  : (_isElectronicPayment ? 'جاري المعالجة...' : 'تأكيد المبلغ'),
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _amountController.dispose();
    super.dispose();
  }
}
