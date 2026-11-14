import 'package:basra_taksi/services/notification/fix/fix_step.dart';
import 'package:basra_taksi/services/notification/fix/fix_texts.dart';
import 'package:basra_taksi/services/notification/widgets/fix_colors.dart';
import 'package:flutter/material.dart';

/// What a tile needs to know about its step (kept apart from the step's static copy).
class StepTileState {
  final StepStatus status;
  final String? hint;
  final bool isActive;
  final String? footnote;
  final VoidCallback? onTap;

  const StepTileState({
    required this.status,
    required this.hint,
    required this.isActive,
    required this.onTap,
     this.footnote,
  });
}

/// Shared look of one checklist row. The step-specific tiles only provide the copy.
class PermissionStepTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final StepTileState state;

  const PermissionStepTile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.state,
  });

  bool get _granted => state.status == StepStatus.granted;
  bool get _unverified => state.status == StepStatus.unverified;

  @override
  Widget build(BuildContext context) {
    final tint = _granted ? FixColors.green : color;
    final isDone = _granted || _unverified;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: isDone ? null : state.onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: tint.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: tint.withValues(alpha: 0.18)),
        ),
        child: Row(
          children: [
            _buildIcon(tint),
            const SizedBox(width: 14),
            Expanded(child: _buildTexts()),
            const SizedBox(width: 10),
            _buildTrailing(),
          ],
        ),
      ),
    );
  }

  Widget _buildIcon(Color tint) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.13),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: tint, size: 22),
    );
  }

Widget _buildTexts() {
    final note = _unverified
        ? FixTexts.autostartUnverified
        : (_granted ? null : state.hint);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
        const SizedBox(height: 3),
        Text(
          subtitle,
          style: TextStyle(color: Colors.grey.shade600, fontSize: 12, height: 1.4),
        ),
        if (note != null) ...[
          const SizedBox(height: 6),
          Text(
            note,
            style: const TextStyle(
              color: FixColors.amber,
              fontSize: 12,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (state.footnote != null && !_granted) ...[
          const SizedBox(height: 6),
          Text(
            state.footnote!,
            style: TextStyle(
              color: Colors.grey.shade500,
              fontSize: 11,
              height: 1.3,
            ),
          ),
        ],
      ],
    );
  }
  
  Widget _buildTrailing() {
    if (_granted) {
      return const Icon(Icons.check_circle_rounded, color: FixColors.green, size: 26);
    }
    if (_unverified) {
      return const Icon(Icons.info_outline_rounded, color: FixColors.amber, size: 24);
    }
    if (state.isActive) {
      return const SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(strokeWidth: 2.5),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: FixColors.accent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: const Text(
        FixTexts.activate,
        style: TextStyle(
          color: FixColors.accent,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}
