import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:basra_taksi/services/data_service.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/core/theme/app_spacing.dart';
import 'package:basra_taksi/core/theme/app_text.dart';
import 'package:basra_taksi/widgets/app_card.dart';
import 'package:basra_taksi/widgets/state_views.dart';
import 'package:basra_taksi/utils/safe_log.dart';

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
  Color _inputColor = AppColors.warning;
  bool _isElectronicPayment = false;

  /// Same rule used everywhere else on this screen: a zero/negative newFare is
  /// not an override, fall back to the original fare.
  double get _effectiveFare {
    final newFare = trip.newFare;
    return (newFare != null && newFare > 0) ? newFare : trip.fare;
  }

  /// 🛡️ A trip whose fare (and newFare override) is zero or missing is
  /// almost certainly the result of the rider booking before the fare
  /// estimate finished calculating. There is no valid amount to collect
  /// or validate against, so we must not force the driver to manually
  /// type a number here — that manual number is what was causing
  /// incorrect commission/debt deductions from the driver's wallet.
  bool get _isZeroFareTrip => _roundToNearest250(_effectiveFare) <= 0;

  Future<void> _confirmPayment() async {
    final displayFare = _roundToNearest250(_effectiveFare);

    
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
    } catch (err) { logSwallowed('driver_payment_confirmation_view._recoverTripOrRedirect', err); }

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
    final displayFare = _roundToNearest250(_effectiveFare);
    if (mounted) {
      setState(() {
        _inputColor = amount < displayFare
            ? AppColors.danger
            : amount == displayFare
                ? AppColors.warning
                : AppColors.success;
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
        backgroundColor: AppColors.danger, colorText: AppColors.white);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    // Loading state: skeleton while the trip is being recovered/fetched.
    if (_trip == null) {
      return Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('تأكيد المبلغ'),
        ),
        body: const SafeArea(child: _PaymentSkeleton()),
      );
    }

    final double fare = trip.fare;
    final double? newFare = trip.newFare;
    final double? originalFare = trip.originalFare;
    final double? discountAmount = trip.discountAmount;

    final double finalNetPrice =
        (newFare != null && newFare > 0 && newFare < fare) ? newFare : fare;

    final double originalPrice =
        (originalFare != null && originalFare > finalNetPrice)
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
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('تأكيد المبلغ'),
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildWarningBanner(
                    hasDiscount, discountVal, finalNetPrice, originalPrice),
                AppSpacing.vXxl,
                if (hasDiscount) ...[
                  _buildAmountRow('السعر الإجمالي قبل الخصم',
                      _roundToNearest250(originalPrice).toStringAsFixed(0)),
                  AppSpacing.vSm,
                  _notice(
                    color: AppColors.success,
                    icon: Icons.discount_rounded,
                    centered: true,
                    child: Text(
                      'خصم ${discountVal.toStringAsFixed(0)} دينار',
                      style: AppText.bodyStrong
                          .copyWith(color: palette.textPrimary),
                    ),
                  ),
                  AppSpacing.vSm,
                  _buildAmountRow('المبلغ المطلوب استلامه نقداً',
                      _roundToNearest250(finalNetPrice).toStringAsFixed(0),
                      isDiscounted: true),
                ] else
                  _buildAmountRow('قيمة الرحلة',
                      _roundToNearest250(finalNetPrice).toStringAsFixed(0)),
                AppSpacing.vXxl,
                if (_isZeroFareTrip)
                  _buildZeroFareNotice()
                else if (!_isElectronicPayment)
                  _buildInputSection(finalNetPrice)
                else
                  _buildElectronicPaymentInfo(),
                AppSpacing.vXxl,
                _buildConfirmButton(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Tinted info block that works in light and dark (alpha tint of [color]).
  Widget _notice({
    required Color color,
    required IconData icon,
    required Widget child,
    bool centered = false,
  }) {
    return Container(
      padding: AppSpacing.cardPadding,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: AppSpacing.borderMd,
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisAlignment:
            centered ? MainAxisAlignment.center : MainAxisAlignment.start,
        crossAxisAlignment:
            centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          AppSpacing.hMd,
          centered ? Flexible(child: child) : Expanded(child: child),
        ],
      ),
    );
  }

  Widget _buildWarningBanner(bool hasDiscount, double discountVal,
      double finalNetPrice, double originalPrice) {
    final palette = context.palette;
    final collectCash = _roundToNearest250(finalNetPrice);
    final totalFare = _roundToNearest250(originalPrice);
    final bodyStyle =
        AppText.label.copyWith(color: palette.textPrimary, height: 1.6);

    return Column(
      children: [
        if (!_isElectronicPayment)
          _notice(
            color: AppColors.warning,
            icon: Icons.info_outline_rounded,
            child: Text(
              'يرجى إدخال المبلغ المستلم من الراكب بدقة. يمكن إدخال مبلغ أكبر إذا لم تتوفر فكة، والباقي سيُضاف لرصيد الراكب.',
              style: bodyStyle,
            ),
          )
        else
          _notice(
            color: AppColors.success,
            icon: Icons.account_balance_wallet_rounded,
            child: Text(
              'تم خصم المبلغ من محفظة الراكب إلكترونيًا. لا حاجة لإدخال أي مبلغ.',
              style: bodyStyle,
            ),
          ),
        if (hasDiscount && discountVal > 0) ...[
          AppSpacing.vMd,
          _notice(
            color: AppColors.primary,
            icon: Icons.stars_rounded,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'تهانينا! تعويض الخصم مضمون 🎉',
                  style: AppText.subtitle.copyWith(color: palette.textPrimary),
                ),
                AppSpacing.vXs,
                Text.rich(
                  TextSpan(
                    style: bodyStyle,
                    children: [
                      const TextSpan(
                          text:
                              'هذه الرحلة مدعومة بكوبون خصم. ستحصل من الراكب نقداً على '),
                      TextSpan(
                        text: '${collectCash.toInt()} د.ع',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.warningDark),
                      ),
                      const TextSpan(
                          text:
                              ' فقط، بينما سيقوم النظام تلقائياً بإضافة قيمة الخصم المتبقية البالغة '),
                      TextSpan(
                        text: '${discountVal.toInt()} د.ع',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.successDark),
                      ),
                      const TextSpan(
                          text:
                              ' مباشرةً إلى محفظتك الإلكترونية ليرتفع صافي أرباحك إلى '),
                      TextSpan(
                        text: '${totalFare.toInt()} د.ع',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.primaryDark),
                      ),
                      const TextSpan(text: ' كاملة.'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAmountRow(String label, String amount,
      {bool isDiscounted = false}) {
    final palette = context.palette;
    final accent = isDiscounted ? AppColors.successDark : AppColors.primary;
    return AppCard(
      elevated: false,
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg, vertical: AppSpacing.md),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.bodyLarge.copyWith(color: palette.textPrimary),
            ),
          ),
          AppSpacing.hMd,
          Text(
            amount,
            style: AppText.headline.copyWith(color: accent),
          ),
          AppSpacing.hXs,
          Text('دينار', style: AppText.body.copyWith(color: accent)),
        ],
      ),
    );
  }

  Widget _buildZeroFareNotice() {
    final palette = context.palette;
    return _notice(
      color: AppColors.danger,
      icon: Icons.error_outline_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'تعذر تحديد قيمة الرحلة',
            style: AppText.title.copyWith(color: palette.textPrimary),
          ),
          AppSpacing.vSm,
          Text(
            'لم يتم حساب سعر هذه الرحلة بشكل صحيح عند الطلب، لذلك سيتم إنهاء الرحلة بدون تحصيل أي مبلغ وبدون خصم أي عمولة من محفظتك. لن يتم احتساب أي عمولة عليك لهذه الرحلة.',
            style: AppText.body.copyWith(color: palette.textPrimary, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _buildElectronicPaymentInfo() {
    final palette = context.palette;
    return AppCard(
      color: AppColors.success.withValues(alpha: 0.10),
      borderColor: AppColors.success.withValues(alpha: 0.35),
      elevated: false,
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        children: [
          const Icon(Icons.check_circle_rounded,
              color: AppColors.success, size: 48),
          AppSpacing.vMd,
          Text('💳 دفع إلكتروني',
              style: AppText.headline.copyWith(color: palette.textPrimary)),
          AppSpacing.vSm,
          Text(
            'تم خصم المبلغ من محفظة الراكب تلقائيًا',
            textAlign: TextAlign.center,
            style: AppText.bodyLarge.copyWith(color: palette.textSecondary),
          ),
          AppSpacing.vLg,
          AppCard(
            elevated: false,
            padding: AppSpacing.cardPaddingCompact,
            radius: AppSpacing.radiusMd,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.success,
                  ),
                ),
                AppSpacing.hMd,
                Flexible(
                  child: Text(
                    'جاري معالجة الدفع...',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyStrong
                        .copyWith(color: palette.textPrimary),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputSection(double finalNetPrice) {
    final palette = context.palette;
    final receivedAmount = double.tryParse(_amountController.text) ?? 0;
    final displayFare = _roundToNearest250(finalNetPrice);
    final changeAmount =
        receivedAmount > displayFare ? receivedAmount - displayFare : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'المبلغ المستلم',
          style: AppText.subtitle.copyWith(color: palette.textPrimary),
        ),
        AppSpacing.vMd,
        Container(
          decoration: BoxDecoration(
            color: palette.surfaceVariant,
            borderRadius: AppSpacing.borderMd,
            border: Border.all(color: _inputColor.withValues(alpha: 0.6)),
          ),
          padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg, vertical: AppSpacing.xs),
          child: Row(
            children: [
              IconButton(
                tooltip: 'مسح',
                constraints: AppSpacing.minTouchConstraints,
                icon: Icon(Icons.close_rounded, color: palette.textSecondary),
                onPressed: _amountController.clear,
              ),
              Expanded(
                child: TextField(
                  controller: _amountController,
                  textAlign: TextAlign.start,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: AppText.display.copyWith(color: _inputColor),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: '0',
                    hintStyle: TextStyle(color: palette.textDisabled),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (changeAmount > 0) ...[
          AppSpacing.vMd,
          _notice(
            color: AppColors.success,
            icon: Icons.account_balance_wallet_rounded,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'تحويل الي الراكب',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.body.copyWith(color: palette.textPrimary),
                  ),
                ),
                Text(
                  '${changeAmount.toStringAsFixed(0)} دينار',
                  style: AppText.subtitle.copyWith(color: AppColors.successDark),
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
    final color = _isZeroFareTrip
        ? AppColors.danger
        : (_isElectronicPayment ? AppColors.success : AppColors.primary);

    return ElevatedButton(
      onPressed: isDisabled ? null : _confirmPayment,
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        foregroundColor: AppColors.white,
        minimumSize: const Size.fromHeight(52),
        shape: const RoundedRectangleBorder(borderRadius: AppSpacing.borderMd),
        elevation: 2,
      ),
      child: _isLoading
          ? const SizedBox(
              height: 24,
              width: 24,
              child: CircularProgressIndicator(
                color: AppColors.white,
                strokeWidth: 2,
              ),
            )
          : Text(
              _isZeroFareTrip
                  ? 'إنهاء الرحلة بدون تحصيل'
                  : (_isElectronicPayment ? 'جاري المعالجة...' : 'تأكيد المبلغ'),
              style: AppText.title,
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

/// Loading state of the payment screen (matches the populated layout).
class _PaymentSkeleton extends StatelessWidget {
  const _PaymentSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'جاري التحميل',
      child: const AppShimmer(
        child: SingleChildScrollView(
          physics: NeverScrollableScrollPhysics(),
          padding: EdgeInsets.all(AppSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SkeletonBox(height: 72, radius: AppSpacing.radiusMd),
              AppSpacing.vXxl,
              SkeletonBox(height: 56, radius: AppSpacing.radiusMd),
              AppSpacing.vXxl,
              SkeletonBox(height: 20, width: 120),
              AppSpacing.vMd,
              SkeletonBox(height: 64, radius: AppSpacing.radiusMd),
              AppSpacing.vXxl,
              SkeletonBox(height: 52, radius: AppSpacing.radiusMd),
            ],
          ),
        ),
      ),
    );
  }
}
