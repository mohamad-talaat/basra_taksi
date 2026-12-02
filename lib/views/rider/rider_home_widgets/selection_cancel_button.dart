import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class SelectionCancelButton extends StatelessWidget {
  final MyMapController mapController;
  final VoidCallback onCancel;

  const SelectionCancelButton({
    super.key,
    required this.mapController,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final step = mapController.currentStep.value;
      if (step != 'additional_stop') {
        return const SizedBox.shrink();
      }
      return PositionedDirectional(
        top: 115,
        end: 20,
        child: Container(
          decoration: BoxDecoration(
            color: context.palette.surface,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: IconButton(
            icon: Icon(Icons.close, color: context.palette.textPrimary),
            onPressed: () {
              mapController.currentStep.value = 'none';
              mapController.showConfirmButton.value = false;
              onCancel();
            },
          ),
        ),
      );
    });
  }
}
