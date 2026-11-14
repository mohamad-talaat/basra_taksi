// import 'package:basra_taksi/services/notification/fix/fix_texts.dart';
// import 'package:basra_taksi/services/notification/widgets/permission_step_tile.dart';
// import 'package:flutter/material.dart';
// class OverlayPermissionTile extends StatelessWidget {
//   final StepTileState state;

//   const OverlayPermissionTile({super.key, required this.state});

//   @override
//   Widget build(BuildContext context) {
//     return PermissionStepTile(
//       icon: Icons.layers_rounded,
//       color: Colors.indigo,
//       title: 'الظهور فوق التطبيقات',
//       subtitle: 'يفتح طلب الرحلة مباشرة أمامك حتى لو كنت داخل تطبيق آخر',
//       state: StepTileState(
//         status: state.status,
//         hint: state.hint,
//         isActive: state.isActive,
//         onTap: state.onTap,
//         footnote: FixTexts.overlayRestrictedHelp,
//       ),
//     );
//   }
// }

import 'package:basra_taksi/services/notification/widgets/permission_step_tile.dart';
import 'package:flutter/material.dart';

class OverlayPermissionTile extends StatelessWidget {
  final StepTileState state;

  const OverlayPermissionTile({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return PermissionStepTile(
      icon: Icons.layers_rounded,
      color: Colors.indigo,
      title: 'الظهور فوق التطبيقات',
      subtitle: 'يفتح طلب الرحلة مباشرة أمامك حتى لو كنت داخل تطبيق آخر',
      state: StepTileState(
        status: state.status,
        hint: state.hint,
        isActive: state.isActive,
        onTap: state.onTap,
      ),
    );
  }
}