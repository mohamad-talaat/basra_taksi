import 'package:basra_taksi/services/notification/fix/fix_texts.dart';
import 'package:basra_taksi/services/notification/fix/notification_fix_controller.dart';
import 'package:basra_taksi/services/notification/widgets/fix_colors.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Single primary action: always "the next missing step". Dismissing stays possible with
/// the back gesture or a tap outside (no "Later" button by design).
class FixDialogFooter extends StatelessWidget {
  final NotificationFixController controller;

  const FixDialogFooter({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: Obx(() => controller.closing.value ? _buildSuccess() : _buildButton()),
      ),
    );
  }

  Widget _buildSuccess() {
    return const Center(
      child: Text(
        FixTexts.allDone,
        style: TextStyle(
          color: FixColors.green,
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildButton() {
    final next = controller.nextPending;
    final busy = controller.busy;
    final label = controller.awaiting.value != null
        ? FixTexts.opening
        : controller.checking.value
            ? FixTexts.checking
            : next == null
                ? FixTexts.done
                : FixTexts.actionLabel(next, batteryRetry: controller.batteryRetry.value);

    return ElevatedButton.icon(
      onPressed: (busy || next == null || !controller.ready.value)
          ? null
          : () => controller.runStep(next),
      icon: busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            )
          : const Icon(Icons.auto_fix_high_rounded, size: 20),
      label: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      style: ElevatedButton.styleFrom(
        backgroundColor: FixColors.accent,
        foregroundColor: Colors.white,
        disabledBackgroundColor: FixColors.accent.withValues(alpha: 0.5),
        disabledForegroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
