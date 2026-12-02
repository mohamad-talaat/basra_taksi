import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/controllers/trip_controller.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import '../../main.dart';
import '../../controllers/my_map_controller.dart';

class TripRatingView extends StatefulWidget {
  const TripRatingView({super.key});

  @override
  State<TripRatingView> createState() => _TripRatingViewState();
}

class _TripRatingViewState extends State<TripRatingView> {
  final TripController tripController = Get.find<TripController>();
  final TextEditingController commentController = TextEditingController();
  final MyMapController mapController = Get.find<MyMapController>();
  int rating = 0;
  String? selectedReason;
  bool isSubmitting = false;

  late final TripModel trip;
  late final bool isDriver;

  final Map<int, List<String>> driverReasons = {
    1: [
      'سلوك غير لائق',
      'تأخر عن الموعد',
      'أمر بالسير في طريق خاطئ',
      'أزعج أثناء الرحلة'
    ],
    2: [
      'لم يدفع المبلغ بالكامل',
      'طلب تعديل الوجهة',
      'تحدث بطريقة غير محترمة',
      'ترك مخلفات'
    ],
    3: ['تأخر قليلًا', 'مكالمة طويلة', 'لم يكن واضحًا في الوجهة'],
    4: ['جيد جدًا', 'لطيف', 'هادئ'],
    5: ['ممتاز', 'مهذب جدًا', 'تجربة رائعة', 'دفع إكرامية']
  };

  final Map<int, List<String>> riderReasons = {
    1: ['قيادة خطيرة', 'معاملة سيئة', 'سيارة غير نظيفة', 'رائحة كريهة'],
    2: ['تأخر كثير', 'عدم اتباع المسار', 'مكيف لا يعمل', 'سيارة قديمة'],
    3: ['محادثة مزعجة', 'موسيقى عالية', 'توقف غير مبرر'],
    4: ['قيادة جيدة', 'سيارة مقبولة', 'يعرف الطريق'],
    5: ['قيادة ممتازة', 'سيارة نظيفة ومريحة', 'سائق محترف', 'خدمة رائعة']
  };

  @override
  void initState() {
    super.initState();
    final args = Get.arguments as Map<String, dynamic>;
    trip = args['trip'] as TripModel;
    isDriver = args['isDriver'] as bool? ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop && !isSubmitting) {
          await _skipRating();
        }
      },
      child: Scaffold(
        backgroundColor: context.palette.background,
        body: DefaultTextStyle.merge(
          style: TextStyle(color: context.palette.textPrimary),
          child: SafeArea(
          child: Column(
            children: [
              _buildHeader(Theme.of(context)),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      _buildTripSummary(),
                      const SizedBox(height: 30),
                      _buildRatingStars(),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        child: rating > 0
                            ? Padding(
                                padding: const EdgeInsets.only(top: 20),
                                child: _buildReasons(),
                              )
                            : const SizedBox.shrink(),
                      ),
                      const SizedBox(height: 20),
                      _buildCommentField(),
                    ],
                  ),
                ),
              ),
              _buildBottomButtons(),
            ],
          ),
        ),
        ),
      ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
    return Stack(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Color.fromARGB(255, 247, 186, 56),
                Color.fromARGB(255, 235, 147, 15)
              ],
              begin: AlignmentDirectional.topEnd,
              end: AlignmentDirectional.bottomStart,
            ),
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
          ),
          child: Column(
            children: [
              const Icon(Icons.star_rounded, size: 60, color: Colors.white),
              const SizedBox(height: 10),
              Text(
                isDriver ? 'قيّم الراكب' : 'قيّم السائق',
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'ملاحظاتك تساعدنا على تحسين التجربة للجميع',
                style:
                    theme.textTheme.bodyMedium?.copyWith(color: Colors.white70),
              ),
            ],
          ),
        ),
        PositionedDirectional(
          top: 8,
          start: 8,
          child: IconButton(
            icon: const Icon(Icons.close, color: Colors.white, size: 30),
            onPressed: _skipRating,
          ),
        ),
      ],
    );
  }

  Widget _buildTripSummary() {
    final displayFare = trip.newFare ?? trip.fare;
    final hasDiscount = trip.newFare != null && trip.newFare! < trip.fare;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 3))
        ],
      ),
      child: Column(
        children: [
          _infoRow('المسافة:', '${trip.distance.toStringAsFixed(1)} كم'),
          const Divider(height: 20),
          if (hasDiscount) ...[
            _infoRow('السعر الأصلي:', '${trip.fare.toStringAsFixed(0)} د.ع',
                valueStyle: TextStyle(
                    color: context.palette.textDisabled,
                    fontSize: 14,
                    decoration: TextDecoration.lineThrough)),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.green.withValues(alpha: 0.4)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.discount, color: Colors.green, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    'خصم ${(trip.fare - trip.newFare!).toStringAsFixed(0)} دينار',
                    style: TextStyle(
                      color: Colors.green.shade600,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 20),
          ],
          _infoRow('الأجرة النهائية:', '${displayFare.toStringAsFixed(0)} د.ع',
              valueStyle: const TextStyle(
                  color: Colors.green,
                  fontSize: 18,
                  fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value, {TextStyle? valueStyle}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        Text(value, style: valueStyle ?? const TextStyle(fontSize: 16)),
      ],
    );
  }

  Widget _buildRatingStars() {
    return Column(
      children: [
        Text(
          isDriver
              ? 'كيف كانت تجربتك مع الراكب؟'
              : 'كيف كانت تجربتك مع السائق؟',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(5, (index) {
            final starValue = index + 1;
            return GestureDetector(
              onTap: () {
                setState(() {
                  rating = starValue;
                  selectedReason = null;
                });
              },
              child: AnimatedScale(
                scale: rating == starValue ? 1.2 : 1.0,
                duration: const Duration(milliseconds: 150),
                child: Icon(
                  rating >= starValue
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                  size: 45,
                  color: Colors.amber,
                ),
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _buildReasons() {
    final reasons =
        isDriver ? (driverReasons[rating] ?? []) : (riderReasons[rating] ?? []);
    if (reasons.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('ما السبب؟',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: reasons.map((reason) {
            final isSelected = selectedReason == reason;
            return GestureDetector(
              onTap: () =>
                  setState(() => selectedReason = isSelected ? null : reason),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: isSelected
                      ? Colors.orange.withValues(alpha: 0.2)
                      : context.palette.surfaceVariant,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: isSelected
                          ? Colors.orange.shade700
                          : Colors.transparent,
                      width: 2),
                ),
                child: Text(reason,
                    style: TextStyle(
                        color: isSelected
                            ? Colors.orange.shade700
                            : context.palette.textPrimary)),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildCommentField() {
    final bool isCommentRequired = rating > 0 && selectedReason == null;
    String hintText;

    if (isDriver) {
      hintText = isCommentRequired
          ? 'أضف تعليقًا (إجباري لأنك لم تختر سببًا)'
          : 'أضف تعليقًا إضافيًا (اختياري)';
    } else {
      hintText = isCommentRequired
          ? 'أضف تعليقًا (إجباري لأنك لم تختر سببًا)'
          : 'أضف تعليقًا إضافيًا (اختياري)';
    }

    return TextField(
      controller: commentController,
      style: TextStyle(color: context.palette.textPrimary),
      maxLines: 4,
      decoration: InputDecoration(
        hintText: hintText,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        filled: true,
        fillColor: context.palette.surface,
      ),
    );
  }

  Future<void> _skipRating() async {
    if (isSubmitting) return;
    setState(() => isSubmitting = true);
    try {
      if (Get.isRegistered<MyMapController>()) {
        mapController.clearTripMarkers(tripId: trip.id);
      }
      if (mounted) {
        Get.offAllNamed(
            isDriver ? AppRoutes.DRIVER_HOME : AppRoutes.RIDER_HOME);
      }
      logger.i('🟡 المستخدم تخطى صفحة التقييم بدون إرسال أي تقييم.');
    } catch (e) {
      Get.snackbar('خطأ', 'حدث خطأ أثناء الرجوع',
          backgroundColor: Colors.red, colorText: Colors.white);
    } finally {
      if (mounted) setState(() => isSubmitting = false);
    }
  }

  Widget _buildBottomButtons() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: context.palette.surface,
        boxShadow: const [
          BoxShadow(
              color: Colors.black12, blurRadius: 10, offset: Offset(0, -2))
        ],
      ),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: rating == 0 || isSubmitting ? null : _submitRating,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.orange.shade700,
            disabledBackgroundColor: context.palette.textDisabled,
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: isSubmitting
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                      color: Colors.white, strokeWidth: 2))
              : const Text('إرسال التقييم',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
        ),
      ),
    );
  }

  Future<void> _submitRating() async {
    if (isSubmitting) return;

    final comment = commentController.text.trim();

    if (rating > 0) {
      if (selectedReason == null && comment.isEmpty) {
        Get.snackbar(
          'مطلوب سبب',
          'يرجى اختيار سبب جاهز أو كتابة تعليق لتوضيح تقييمك.',
          backgroundColor: Colors.red.shade600,
          colorText: Colors.white,
          snackPosition: SnackPosition.TOP,
        );
        return;
      }
    }

    setState(() => isSubmitting = true);

    try {
      final fullComment = selectedReason != null
          ? '$selectedReason${comment.isNotEmpty ? ' - $comment' : ''}'
          : comment;
      final targetUserId = isDriver ? trip.riderId : trip.driverId;

      if (targetUserId == null) {
        Get.snackbar('خطأ', 'معرف المستخدم غير موجود',
            backgroundColor: Colors.red, colorText: Colors.white);
        setState(() => isSubmitting = false);
        return;
      }

      await tripController.submitRating(
        tripId: trip.id,
        rating: rating,
        comment: fullComment,
        isDriver: isDriver,
        userId: targetUserId,
        reason: selectedReason,
      );

      // ⚠️ REMOVED (2026-08-15): this used to ALSO write a second, separate
      // ratings document here via the legacy Firestore-style BackendAdapter
      // shim, with a DIFFERENT field shape (ratedUserType/raterUserId/
      // raterUserName, no 'ratedBy'). tripController.submitRating() above
      // is the correct, current path (matches the schema every other
      // rating consumer -- the captain ratings breakdown endpoint, the
      // admin dashboard -- actually expects). Having both meant whichever
      // one succeeded silently "won", and it turned out to be this legacy
      // one (the modern path was failing silently elsewhere and nobody
      // could tell) -- producing ratings that could never be found by
      // ratedBy-based queries. One path only, now.

      if (Get.isRegistered<MyMapController>()) {
        mapController.clearTripMarkers(tripId: trip.id);
      }

      if (isDriver && Get.isRegistered<DriverController>()) {
        final driverCtrl = Get.find<DriverController>();
        driverCtrl.storage.remove('activeTripId');
        driverCtrl.storage.remove('activeTripStatus');
        driverCtrl.isAvailable.value = true;
        driverCtrl.isOnTrip.value = false;
        driverCtrl.currentTrip.value = null;
        if (driverCtrl.isOnline.value) {
          driverCtrl.startListeningForRequests();
          driverCtrl.startLocationUpdates();
          logger.i('🎧 Driver available again - listening for new requests');
        }
        logger
            .i('🔒 Storage cleared after rating - driver ready for new trips');
      }

      Get.snackbar('شكراً', 'تم إرسال تقييمك بنجاح',
          backgroundColor: Colors.green, colorText: Colors.white);

      await Future.delayed(const Duration(milliseconds: 500));

      if (mounted) {
        Get.offAllNamed(
            isDriver ? AppRoutes.DRIVER_HOME : AppRoutes.RIDER_HOME);
      }
    } catch (e) {
      Get.snackbar('خطأ', 'حدث خطأ أثناء إرسال التقييم: $e',
          backgroundColor: Colors.red, colorText: Colors.white);
    } finally {
      if (mounted) {
        setState(() => isSubmitting = false);
      }
    }
  }

  @override
  void dispose() {
    commentController.dispose();
    super.dispose();
  }
}
