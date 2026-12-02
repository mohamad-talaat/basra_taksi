
import 'dart:async';
import 'package:basra_taksi/services/trip_socket_service.dart';
import 'package:basra_taksi/utils/ui/iraqi_currency_helper.dart';
import 'package:flutter/material.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:basra_taksi/services/app_settings_service.dart';
import 'package:basra_taksi/views/rider/rider_widgets/rush_confirm_sheet.dart';
import '../../main.dart';

class RiderSearchingView extends StatefulWidget {
  final LocationPoint pickup;
  final LocationPoint destination;
  final double estimatedFare;
  final int estimatedDuration;

  const RiderSearchingView({
    super.key,
    required this.pickup,
    required this.destination,
    required this.estimatedFare,
    required this.estimatedDuration,
  });

  @override
  State<RiderSearchingView> createState() => _RiderSearchingViewState();
}

class _RiderSearchingViewState extends State<RiderSearchingView>
    with TickerProviderStateMixin {
  final TripController tripController = Get.find();
  final AuthController authController = Get.find();

  bool _isNavigating = false;
  Timer? _countdownTimer;
  Timer? _pollingTimer;
  StreamSubscription? _socketSubscription;
  Worker? _tripWorker;

  final RxInt _countdownSeconds = 60.obs;
  final RxBool _rushApplied = false.obs;
  final RxBool _isRushRequesting = false.obs;
  bool _isRushSheetOpen = false;
  late final RxDouble _displayFare;

  late AnimationController _pulseController,
      _rotateController,
      _fadeController,
      _urgentController;
  late Animation<double> _pulseAnimation,
      _rotateAnimation,
      _fadeAnimation,
      _urgentAnimation;

  @override
  void initState() {
    super.initState();
    _displayFare = widget.estimatedFare.obs;
    _initializeAnimations();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final riderId = authController.currentUser.value?.id;
      if (riderId != null) TripSocketService.to.registerRider(riderId);

      _startSearchGuardian();
      _startCountdown();
    });
  }

  void _initializeAnimations() {
    // أنيميشن النبض (Pulse)
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.85, end: 1.15).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    // أنيميشن الدوران (Radar)
    _rotateController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    )..repeat();
    _rotateAnimation = Tween<double>(begin: 0, end: 1).animate(_rotateController);

    // أنيميشن الظهور (Fade)
    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..forward();
    _fadeAnimation = CurvedAnimation(parent: _fadeController, curve: Curves.easeIn);

    // أنيميشن الاستعجال / Rush
    _urgentController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _urgentAnimation = Tween<double>(begin: 1.0, end: 1.08).animate(
      CurvedAnimation(parent: _urgentController, curve: Curves.easeInOut),
    );
  }

  void _startSearchGuardian() {
    _socketSubscription = TripSocketService.to.tripUpdateStream.listen((update) {
      if (update['event'] == 'accepted' && !_isNavigating) _handleSuccess();
    });

    _tripWorker = ever(tripController.activeTrip, (TripModel? trip) {
      if (trip?.status == TripStatus.accepted && !_isNavigating) {
        _handleSuccess();
      }
      if (trip?.status == TripStatus.cancelled && !_isNavigating) {
        _handleCancellation(trip?.notes ?? "");
      }
    });

    _pollingTimer = Timer.periodic(const Duration(seconds: 4), (timer) async {
      if (_isNavigating) return;
      await tripController.refreshActiveTrip();
    });
  }

  void _startCountdown() {
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_countdownSeconds.value > 0) {
        _countdownSeconds.value--;

        if (tripController.activeTrip.value?.status == TripStatus.accepted) {
          _handleSuccess();
        }
      } else {
        _onTimeout();
      }
    });
  }

  void _onTimeout() async {
    if (_isNavigating) return;
    await tripController.refreshActiveTrip();
    if (tripController.activeTrip.value?.status == TripStatus.accepted) {
      _handleSuccess();
    } else {
      _cancelSearch("⏰ انتهى وقت البحث ولم يتم العثور على سائق");
    }
  }

  void _handleSuccess() {
    if (_isNavigating) return;
    _isNavigating = true;
    _cleanup();
    _closeRushSheetIfOpen();

    logger.i('🚀 جاري الانتقال لصفحة التتبع فورا');
    Get.offNamed(AppRoutes.RIDER_TRIP_TRACKING);

    Future.delayed(const Duration(milliseconds: 500), () {
      Get.snackbar(
        '✅ تم قبول الرحلة',
        'السائق في الطريق إليك',
        backgroundColor: Colors.green,
        colorText: Colors.white,
      );
    });
  }

  void _handleCancellation(String msg) {
    if (_isNavigating) return;
    _isNavigating = true;
    _cleanup();
    _closeRushSheetIfOpen();
    Get.offAllNamed(AppRoutes.Rider_TYPE_SELECTION);
    Get.snackbar(
      'تم الإلغاء',
      msg.isEmpty ? 'تم إلغاء الرحلة' : msg,
      backgroundColor: Colors.orange,
      colorText: Colors.white,
    );
  }
void _cancelSearch([String? reason]) async {
    if (_isNavigating) return;
    _isNavigating = true;
    _cleanup();
    _closeRushSheetIfOpen();

    final tripId = tripController.activeTrip.value?.id;

    if (tripId != null && tripId.isNotEmpty) {
      await tripController.cancelTrip(
        tripId: tripId,
        reason: reason ?? "إلغاء بواسطة الراكب",
        byDriver: false,
      );
    }

    Get.back();

    if (reason != null) {
      Get.snackbar(
        'تنبيه',
        reason,
        backgroundColor: context.palette.textPrimary,
        colorText: Colors.white,
      );
    }
  }

  int get _urgentFee => Get.isRegistered<AppSettingsService>()
      ? AppSettingsService.to.urgentModeExtraFee
      : 2000;

  /// "أنا مستعجل": tapping never charges anything — the rider first sees the new fare and confirms.
  Future<void> _onRushPressed() async {
    if (_rushApplied.value || _isRushRequesting.value || _isRushSheetOpen) return;

    final currentFare =
        tripController.currentTrip.value?.fare ?? _displayFare.value;
    final newFare = IraqiCurrencyHelper.roundUpTo250(currentFare + _urgentFee);

    _isRushSheetOpen = true;
    final confirmed = await showRushConfirmSheet(
      context: context,
      currentFare: currentFare,
      newFare: newFare,
    );
    _isRushSheetOpen = false;

    if (confirmed && mounted && !_isNavigating) await _applyRushMode();
  }

  /// The sheet sits on top of this screen: it must go before any navigation
  /// (driver accepted, timeout, cancel) or Get would pop the sheet instead of this view.
  void _closeRushSheetIfOpen() {
    if (!_isRushSheetOpen || !mounted) return;
    _isRushSheetOpen = false;
    Navigator.of(context).pop(false);
  }

  Future<void> _applyRushMode() async {
    if (_rushApplied.value || _isRushRequesting.value) return;

    _isRushRequesting.value = true;
    final newFare = await tripController.applyRushMode();
    _isRushRequesting.value = false;
    if (!mounted) return;

    if (newFare != null) {
      _displayFare.value = IraqiCurrencyHelper.roundUpTo250(newFare);
      _rushApplied.value = true;
      _urgentController.repeat(reverse: true);

      Get.snackbar(
        '⚡ تم التفعيل',
        'تم رفع الأجرة وإبلاغ السائقين القريبين للقبول الفوري',
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.amber.shade600,
        colorText: context.palette.textPrimary,
        duration: const Duration(seconds: 2),
      );
    }
  }

  void _cleanup() {
    _countdownTimer?.cancel();
    _pollingTimer?.cancel();
    _socketSubscription?.cancel();
    _tripWorker?.dispose();
  }

  @override
  void dispose() {
    _cleanup();
    _pulseController.dispose();
    _rotateController.dispose();
    _fadeController.dispose();
    _urgentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancelSearch();
      },
      child: Scaffold(
        backgroundColor: context.palette.background,
        body: DefaultTextStyle.merge(
          style: TextStyle(color: context.palette.textPrimary),
          child: SafeArea(
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // شريط علوي مع عداد الوقت
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => _cancelSearch(),
                      ),
                      Obx(() => Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 8),
                            decoration: BoxDecoration(
                              color: context.palette.surfaceVariant,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              '00:${_countdownSeconds.value.toString().padLeft(2, '0')}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                          )),
                    ],
                  ),

                  // الرادار ومؤشر البحث المتحرك
                  Column(
                    children: [
                      ScaleTransition(
                        scale: _pulseAnimation,
                        child: RotationTransition(
                          turns: _rotateAnimation,
                          child: Container(
                            width: 160,
                            height: 160,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  theme.primaryColor.withOpacity(0.3),
                                  theme.primaryColor.withOpacity(0.05),
                                ],
                              ),
                            ),
                            child: Center(
                              child: Icon(
                                Icons.local_taxi,
                                size: 55,
                                color: theme.primaryColor,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 32),
                      const Text(
                        'جاري البحث عن كابتن...',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'يرجى الانتظار، نتواصل مع أقرب السائقين إليك',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.palette.textSecondary),
                      ),
                    ],
                  ),

                  // تفاصيل الأجرة وزر Rush Mode وزر الإلغاء
                  Column(
                    children: [
                      // عرض الأجرة التقريبية
                      Obx(() => ScaleTransition(
                            scale: _urgentAnimation,
                            child: Container(
                              padding: const EdgeInsets.all(16),
                              margin: const EdgeInsets.only(bottom: 16),
                              decoration: BoxDecoration(
                                color: _rushApplied.value
                                    ? Colors.amber.withValues(alpha: 0.15)
                                    : context.palette.surfaceVariant,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: _rushApplied.value
                                      ? Colors.amber
                                      : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'الأجرة التقديرية:',
                                    style: TextStyle(fontSize: 16),
                                  ),
                                  Text(
                                    '${_displayFare.value.toInt()} د.ع',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )),

                      // زر تعجيل البحث / Rush Mode
                      Obx(() => !_rushApplied.value
                          ? SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFFFFC107),
                                  foregroundColor: context.palette.textPrimary,
                                  disabledBackgroundColor: const Color(0xFFFFE082),
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                icon: const Icon(Icons.bolt),
                                label: Text(
                                  'أنا مستعجل'.tr,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                                onPressed: _isRushRequesting.value ? null : _onRushPressed,
                              ),
                            )
                          : const SizedBox.shrink()),

                      const SizedBox(height: 12),

                      // زر إلغاء الطلب
                      SizedBox(
                        width: double.infinity,
                        child: TextButton(
                          onPressed: () => _cancelSearch("تم الإلغاء من قبل المستخدم"),
                          child: const Text(
                            'إلغاء الطلب',
                            style: TextStyle(
                              color: Colors.red,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        ),
      ),
    );
  }
}