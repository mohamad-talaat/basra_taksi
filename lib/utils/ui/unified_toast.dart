import 'package:flutter/material.dart';
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:get/get.dart';

class UnifiedToast {
  static const _successColor = Color(0xFF4CAF50);
  static const _errorColor = Color(0xFFE53935);
  static const _warningColor = Color(0xFFFF9800);
  static const _infoColor = Color(0xFF2196F3);

  static void success(String message, {Duration? duration}) {
    _show(message, _successColor, Icons.check_circle,
        duration ?? const Duration(seconds: 2));
  }

  static void error(String message, {Duration? duration}) {
    _show(message, _errorColor, Icons.error,
        duration ?? const Duration(seconds: 3));
  }

  static void warning(String message, {Duration? duration}) {
    _show(message, _warningColor, Icons.warning,
        duration ?? const Duration(seconds: 3));
  }

  static void info(String message, {Duration? duration}) {
    _show(message, _infoColor, Icons.info,
        duration ?? const Duration(seconds: 3));
  }

  static void notification({
    required String title,
    required String body,
    Color? backgroundColor,
    IconData? icon,
    VoidCallback? onTap,
    Duration duration = const Duration(seconds: 4),
  }) {
    final context = Get.overlayContext;
    if (context == null) return;

    final overlay = context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final overlayState = Overlay.of(context, rootOverlay: true);

    final overlayEntry = OverlayEntry(
      builder: (context) => _NotificationToast(
        title: title,
        body: body,
        backgroundColor: backgroundColor ?? const Color(0xFF1E88E5),
        icon: icon ?? Icons.notifications_active,
        onTap: onTap,
        duration: duration,
      ),
    );

    overlayState.insert(overlayEntry);

    Future.delayed(duration + const Duration(milliseconds: 500), () {
      try {
        overlayEntry.remove();
      } catch (e) { logSwallowed('unified_toast:62', e); }
    });
  }

  static void _show(
      String message, Color color, IconData icon, Duration duration) {
    Get.snackbar(
      '',
      message,
      backgroundColor: color,
      colorText: Colors.white,
      icon: Icon(icon, color: Colors.white),
      snackPosition: SnackPosition.TOP,
      margin: const EdgeInsets.all(16),
      borderRadius: 12,
      duration: duration,
      isDismissible: true,
      messageText: Text(
        message,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          fontFamily: 'Cairo',
        ),
      ),
      titleText: const SizedBox.shrink(),
    );
  }
}

class _NotificationToast extends StatefulWidget {
  final String title;
  final String body;
  final Color backgroundColor;
  final IconData icon;
  final VoidCallback? onTap;
  final Duration duration;

  const _NotificationToast({
    required this.title,
    required this.body,
    required this.backgroundColor,
    required this.icon,
    this.onTap,
    required this.duration,
  });

  @override
  State<_NotificationToast> createState() => _NotificationToastState();
}

class _NotificationToastState extends State<_NotificationToast>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, -1),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );

    _controller.forward();

    Future.delayed(widget.duration, () {
      if (mounted) {
        _controller.reverse();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: MediaQuery.of(context).size.height * 0.12,
      left: 16,
      right: 16,
      child: FadeTransition(
        opacity: _fadeAnimation,
        child: SlideTransition(
          position: _slideAnimation,
          child: Material(
            color: Colors.transparent,
            child: GestureDetector(
              onTap: () {
                widget.onTap?.call();
                _controller.reverse().then((_) {});
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: widget.backgroundColor,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.25),
                      blurRadius: 12,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.2),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        widget.icon,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Cairo',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (widget.body.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              widget.body,
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.95),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                fontFamily: 'Cairo',
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close,
                          color: Colors.white70, size: 20),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () {
                        _controller.reverse();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
