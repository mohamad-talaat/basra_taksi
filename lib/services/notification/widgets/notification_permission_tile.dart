import 'package:basra_taksi/services/notification/widgets/fix_colors.dart';
import 'package:basra_taksi/services/notification/widgets/permission_step_tile.dart';
import 'package:flutter/material.dart';

/// POST_NOTIFICATIONS — the native system prompt.
class NotificationPermissionTile extends StatelessWidget {
  final bool isDriver;
  final StepTileState state;

  const NotificationPermissionTile({
    super.key,
    required this.isDriver,
    required this.state,
  });

  @override
  Widget build(BuildContext context) {
    return PermissionStepTile(
      icon: Icons.notifications_rounded,
      color: FixColors.blue,
      title: 'الإشعارات',
      subtitle: isDriver
          ? 'تنبيهات فورية عند وصول رحلة جديدة'
          : 'تنبيهات فورية بحالة رحلتك ورسائل السائق',
      state: state,
    );
  }
}
