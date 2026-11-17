import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../controllers/driver_controller.dart';



class OnlineToggle extends StatelessWidget {
  const OnlineToggle({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = DriverController.to;

    return Positioned(
      top: MediaQuery.of(context).padding.top + 8,
      left: 0,
      right: 0,
      child: Align(
        alignment: Alignment.topCenter,
        child: Obx(() {
          final isOnline = controller.isOnline.value;
          return GestureDetector(
            onTap: () async {
              controller.isOnline.value = !isOnline;
              await controller.toggleOnlineStatus();
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeInOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: isOnline
                      ? [Colors.green.shade400, Colors.green.shade700]
                      : [Colors.grey.shade600, Colors.grey.shade800],
                  begin: AlignmentDirectional.topEnd,
                  end: AlignmentDirectional.bottomStart,
                ),
                borderRadius: BorderRadius.circular(25),
                boxShadow: [
                  BoxShadow(
                    color: (isOnline ? Colors.green : Colors.grey)
                        .withValues(alpha: 0.4),
                    blurRadius: 12,
                    spreadRadius: 2,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeInOutCubic,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: !isOnline ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(25),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.power_settings_new,
                          color:
                              !isOnline ? Colors.grey.shade800 : Colors.white70,
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'غير متصل',
                          style: TextStyle(
                            color: !isOnline
                                ? Colors.grey.shade800
                                : Colors.white70,
                            fontWeight:
                                !isOnline ? FontWeight.bold : FontWeight.w500,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeInOutCubic,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: isOnline ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(25),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle,
                          color:
                              isOnline ? Colors.green.shade700 : Colors.white70,
                          size: 18,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'متصل',
                          style: TextStyle(
                            color: isOnline
                                ? Colors.green.shade700
                                : Colors.white70,
                            fontWeight:
                                isOnline ? FontWeight.bold : FontWeight.w500,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}
