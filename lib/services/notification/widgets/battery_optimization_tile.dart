import 'package:basra_taksi/services/notification/widgets/fix_colors.dart';
import 'package:basra_taksi/services/notification/widgets/permission_step_tile.dart';
import 'package:flutter/material.dart';

/// REQUEST_IGNORE_BATTERY_OPTIMIZATIONS — the standard, policy-compliant system dialog.
class BatteryOptimizationTile extends StatelessWidget {
  final StepTileState state;

  const BatteryOptimizationTile({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return PermissionStepTile(
      icon: Icons.battery_charging_full_rounded,
      color: FixColors.green,
      title: 'إيقاف توفير الطاقة',
      subtitle: 'يمنع النظام من إغلاق التطبيق في الخلفية. '
          'اضغط "السماح" في النافذة التي ستظهر.',
      state: state,
    );
  }
}
