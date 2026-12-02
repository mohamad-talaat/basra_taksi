import 'dart:async';
import 'package:flutter/material.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class HoldToStartButton extends StatefulWidget {
  final VoidCallback onCompleted;
  final String idleText;
  final String holdingText;
  final Duration holdDuration;

  const HoldToStartButton({
    super.key,
    required this.onCompleted,
    this.idleText = 'ركب الزبون/بدء الرحلة',
    this.holdingText = 'استمر بالضغط',
    this.holdDuration = const Duration(seconds: 1),
  });

  @override
  State<HoldToStartButton> createState() => _HoldToStartButtonState();
}

class _HoldToStartButtonState extends State<HoldToStartButton> {
  bool _isHolding = false;
  double _holdProgress = 0.0;
  Timer? _holdTimer;
  bool _showHint = false;

  void _onTap() {
    if (!_showHint && _holdProgress == 0) {
      setState(() => _showHint = true);
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _showHint = false);
      });
    }
  }

  void _startHoldTimer() {
    setState(() => _showHint = false);
    _holdTimer?.cancel();
    final increment = 0.05 / widget.holdDuration.inSeconds;

    _holdTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      setState(() {
        _holdProgress += increment;
        if (_holdProgress >= 1.0) {
          _holdProgress = 1.0;
          timer.cancel();
          _isHolding = false;
          widget.onCompleted();
        }
      });
    });
  }

  void _stopHoldTimer() {
    _holdTimer?.cancel();
    if (mounted) {
      setState(() {
        _isHolding = false;
        _holdProgress = 0.0;
      });
    }
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gradient = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      stops: [_holdProgress, _holdProgress],
      colors: const [
        Colors.orange,
        Colors.redAccent,
      ],
    );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: _onTap,
          onLongPressStart: (_) {
            setState(() => _isHolding = true);
            _startHoldTimer();
          },
          onLongPressEnd: (_) => _stopHoldTimer(),
          onLongPressCancel: () => _stopHoldTimer(),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: gradient,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.touch_app, color: Colors.white),
                const SizedBox(width: 8),
                Text(
                  _isHolding ? widget.holdingText : widget.idleText,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_showHint)
          Positioned(
            top: -35,
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: context.palette.textPrimary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'يرجى الضغط باستمرار',
                  style: TextStyle(
                    color: Color.fromARGB(255, 129, 120, 120),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
