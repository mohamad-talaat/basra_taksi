import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/services/unified_location_tracker.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class GoToMyLocationButton extends StatelessWidget {
  final VoidCallback? onPressed;

  const GoToMyLocationButton({super.key, this.onPressed});

  @override
  Widget build(BuildContext context) {
    final mapController = Get.find<MyMapController>();

    return PositionedDirectional(
      bottom: MediaQuery.sizeOf(context).height / 3 + 100,
      end: 10,
      child: Obx(() {
        final liveLoc = Get.isRegistered<UnifiedLocationTracker>()
            ? UnifiedLocationTracker.to.currentLocation.value
            : null;
        final currentLoc = liveLoc ?? mapController.currentLocation.value;

        return FloatingActionButton.small(
          heroTag: "location_fab",
          backgroundColor: context.palette.surface,
          onPressed: () {
            if (currentLoc != null) {
              mapController.mapController.move(currentLoc, 16.0);
            }
            onPressed?.call();
          },
          child: Icon(
            Icons.my_location,
            color: currentLoc != null ? Colors.blue.shade700 : context.palette.textSecondary,
          ),
        );
      }),
    );
  }
}
