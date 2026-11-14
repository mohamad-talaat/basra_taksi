import 'package:basra_taksi/services/notification/widgets/fix_colors.dart';
import 'package:basra_taksi/services/notification/widgets/permission_step_tile.dart';
import 'package:flutter/material.dart';

/// USE_FULL_SCREEN_INTENT (Android 14+): lets the trip request open over the lock screen.
class FullScreenIntentTile extends StatelessWidget {
  final StepTileState state;

  const FullScreenIntentTile({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return PermissionStepTile(
      icon: Icons.screen_lock_portrait_rounded,
      color: FixColors.accent,
      title: 'عرض الرحلة على شاشة القفل',
      subtitle: 'يفتح طلب الرحلة تلقائياً حتى والشاشة مقفلة',
      state: state,
    );
  }
}
