import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/views/rider/edit_trip_widgets/edit_mode_buttons.dart';
import 'package:basra_taksi/views/rider/edit_trip_widgets/edit_stops_list.dart';
import 'package:basra_taksi/views/rider/edit_trip_widgets/edit_waiting_time_section.dart';

class BottomEditCard extends StatelessWidget {
  final RxString currentStep;
  final RxString centerAddress;
  final RxBool isLoading;
  final RxBool isMapMoving;
  final RxBool isFetchingAddress;
  final VoidCallback onConfirmLocation;
  final RxList<AdditionalStop> additionalStops;
  final RxInt tripWaitingTime;
  final RxBool isSubmitting;
  final VoidCallback onConfirmChanges;
  final Function(int) onEditStop;
  final Function(int) onDeleteStop;
  final bool isExpanded;
  final ValueChanged<bool> onToggleExpand;

  const BottomEditCard({
    super.key,
    required this.currentStep,
    required this.centerAddress,
    required this.isLoading,
    required this.isMapMoving,
    required this.isFetchingAddress,
    required this.onConfirmLocation,
    required this.additionalStops,
    required this.tripWaitingTime,
    required this.isSubmitting,
    required this.onConfirmChanges,
    required this.onEditStop,
    required this.onDeleteStop,
    required this.isExpanded,
    required this.onToggleExpand,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      double targetHeight;
      if (currentStep.value != 'none') {
        targetHeight = 250;
      } else {
        final estimatedStopsListHeight = additionalStops.length * 70.0;
        targetHeight = (15 + 90 + 15 + estimatedStopsListHeight + 15 + 20 + 5 + 50 + 15 + 56 + 50)
            .clamp(220.0, MediaQuery.of(context).size.height * 0.7);
      }

      return AnimatedPositioned(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        left: 0,
        right: 0,
        bottom: 0,
        height: targetHeight,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(24),
              topRight: Radius.circular(24),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.15),
                blurRadius: 20,
                offset: const Offset(0, -5),
              ),
            ],
          ),
          child: Column(
            children: [
              Container(
                width: 40,
                height: 5,
                margin: const EdgeInsets.only(top: 4, bottom: 4),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2.5),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (currentStep.value != 'none')
                        _buildLocationConfirmationSection()
                      else
                        _buildEditControls(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildEditControls() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 10),
        EditModeButtons(
          currentStep: currentStep,
          additionalStopsCount: additionalStops.length,
          onSetMode: (mode) => currentStep.value = mode,
        ),
        const SizedBox(height: 6),
        EditStopsList(
          additionalStops: additionalStops,
          currentStep: currentStep,
          onEdit: onEditStop,
          onDelete: onDeleteStop,
        ),
        const SizedBox(height: 6),
        const Text(
          'وقت الانتظار الإضافي للرحلة',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.black87),
        ),
        const SizedBox(height: 5),
        EditWaitingTimeSection(tripWaitingTime: tripWaitingTime),
        const SizedBox(height: 6),
        ElevatedButton.icon(
          onPressed: isSubmitting.value ? null : onConfirmChanges,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFE65100),
            foregroundColor: Colors.white,
            minimumSize: const Size(double.infinity, 56),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            elevation: 3,
          ),
          icon: isSubmitting.value
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                )
              : const Icon(Icons.check_circle, size: 24),
          label: Text(
            isSubmitting.value ? 'جاري الحفظ...' : 'حفظ وإرسال التعديل',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
      ],
    );
  }

  Widget _buildLocationConfirmationSection() {
    final (String title, IconData icon, Color color) = switch (currentStep.value) {
      'destination' => ('تأكيد الوجهة الجديدة', Icons.flag, Colors.green),
      'additional_stop' => ('تأكيد نقطة التوقف الجديدة', Icons.add_location_alt, Colors.orange),
      _ when currentStep.value.startsWith('edit_stop_') =>
        ('تأكيد تعديل نقطة التوقف', Icons.edit_location, Colors.purple),
      _ => ('', Icons.location_on, Colors.blue),
    };

    return Column(
      children: [
        const SizedBox(height: 15),
        Row(
          children: [
            Icon(icon, color: color, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Row(
            children: [
              Icon(
                isFetchingAddress.value ? Icons.sync : Icons.location_on,
                color: Colors.grey.shade600,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: isFetchingAddress.value
                    ? const LinearProgressIndicator(
                        backgroundColor: Colors.transparent,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.green),
                      )
                    : Text(
                        centerAddress.value,
                        style: const TextStyle(fontSize: 14, color: Colors.black87),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 2,
                      ),
              ),
              if (isMapMoving.value && !isFetchingAddress.value)
                const Padding(
                  padding: EdgeInsetsDirectional.only(end: 8.0),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.orange),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 15),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton.icon(
            onPressed: isLoading.value ? null : onConfirmLocation,
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFE65100),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              elevation: 3,
            ),
            icon: isLoading.value
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                  )
                : const Icon(Icons.check, size: 24),
            label: Text(
              isLoading.value ? 'جاري التثبيت...' : 'تثبيت الموقع',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
        ),
      ],
    );
  }
}
