import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/services/unified_api_service.dart';
import 'package:basra_taksi/utils/ui/unified_toast.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

/// Shared in-app trip report dialog (rider / driver). POST /api/reports.
class ReportTripDialog {
  static const _riderCategories = [
    'سلوك السائق',
    'الأجرة / السعر',
    'السيارة',
    'مسار الرحلة',
    'السلامة',
    'أخرى',
  ];
  static const _driverCategories = [
    'سلوك الراكب',
    'لم يدفع الأجرة',
    'إلغاء الرحلة',
    'مسار الرحلة',
    'السلامة',
    'أخرى',
  ];

  static void show({required TripModel trip, required String userType}) {
    final context = Get.context!;
    final isRider = userType == 'rider';
    final categories = isRider ? _riderCategories : _driverCategories;
    final ctrl = TextEditingController();
    final selected = RxnString();
    final sending = false.obs;

    Get.dialog(
      Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Material(
            color: context.palette.surface,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // ── Header
                  Container(
                    padding: const EdgeInsetsDirectional.fromSTEB(12, 20, 20, 18),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Colors.red.shade700, Colors.red.shade400],
                        begin: AlignmentDirectional.topStart,
                        end: AlignmentDirectional.bottomEnd,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.2),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.flag_rounded, color: Colors.white, size: 24),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('إبلاغ عن مشكلة',
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 2),
                              Text('رحلة #${trip.tripCode}',
                                  style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, color: Colors.white),
                          onPressed: () => Get.back(),
                        ),
                      ],
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // ── Trip summary
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: context.palette.surfaceVariant,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            children: [
                              _summaryRow(context, Icons.trip_origin, Colors.green, trip.pickupLocation.address),
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                child: Divider(height: 1, color: context.palette.border),
                              ),
                              _summaryRow(context, Icons.location_on, Colors.red, trip.destinationLocation.address),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),

                        // ── Category
                        Text('نوع المشكلة',
                            style: TextStyle(
                                fontSize: 13.5, fontWeight: FontWeight.bold, color: context.palette.textPrimary)),
                        const SizedBox(height: 10),
                        Obx(() => Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: categories.map((c) {
                                final isSel = selected.value == c;
                                return ChoiceChip(
                                  label: Text(c),
                                  selected: isSel,
                                  showCheckmark: false,
                                  selectedColor: context.tintOf(Colors.red),
                                  backgroundColor: context.palette.surface,
                                  labelStyle: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                                    color: isSel ? Colors.red.shade700 : context.palette.textSecondary,
                                  ),
                                  side: BorderSide(
                                      color: isSel ? Colors.red.shade400 : context.palette.border),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                  onSelected: (_) => selected.value = c,
                                );
                              }).toList(),
                            )),
                        const SizedBox(height: 18),

                        // ── Details
                        Text('التفاصيل',
                            style: TextStyle(
                                fontSize: 13.5, fontWeight: FontWeight.bold, color: context.palette.textPrimary)),
                        const SizedBox(height: 10),
                        TextField(
                          controller: ctrl,
                          maxLines: 4,
                          maxLength: 1000,
                          decoration: InputDecoration(
                            hintText: 'اشرح ما حدث بالتفصيل...',
                            hintStyle: TextStyle(color: context.palette.textDisabled, fontSize: 13),
                            filled: true,
                            fillColor: context.palette.surfaceVariant,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: context.palette.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: context.palette.border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: Colors.red.shade400, width: 1.5),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // ── Actions
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Get.back(),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              side: BorderSide(color: context.palette.border),
                            ),
                            child: Text('إلغاء', style: TextStyle(color: context.palette.textSecondary)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: Obx(() => ElevatedButton.icon(
                                onPressed: sending.value
                                    ? null
                                    : () async {
                                        final text = ctrl.text.trim();
                                        if (selected.value == null) {
                                          UnifiedToast.error('اختر نوع المشكلة');
                                          return;
                                        }
                                        if (text.isEmpty) {
                                          UnifiedToast.error('اكتب تفاصيل المشكلة');
                                          return;
                                        }
                                        final uid = AuthController.to.currentUser.value?.id;
                                        if (uid == null) {
                                          UnifiedToast.error('تعذر تحديد المستخدم');
                                          return;
                                        }
                                        sending.value = true;
                                        try {
                                          final ok = await UnifiedApiService.to.submitReport(
                                            tripId: trip.id,
                                            tripCode: trip.tripCode,
                                            userId: uid,
                                            userType: userType,
                                            reportText: text,
                                            category: selected.value,
                                          );
                                          if (ok) {
                                            Get.back();
                                            UnifiedToast.success('تم إرسال البلاغ، شكرًا لك');
                                          } else {
                                            UnifiedToast.error('فشل إرسال البلاغ');
                                          }
                                        } catch (_) {
                                          UnifiedToast.error('فشل إرسال البلاغ');
                                        } finally {
                                          sending.value = false;
                                        }
                                      },
                                icon: sending.value
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2, color: Colors.white))
                                    : const Icon(Icons.send_rounded, size: 18),
                                label: Text(sending.value ? 'جارٍ الإرسال...' : 'إرسال البلاغ'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.red.shade600,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                              )),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _summaryRow(BuildContext context, IconData icon, Color color, String text) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: context.palette.textPrimary)),
        ),
      ],
    );
  }
}
