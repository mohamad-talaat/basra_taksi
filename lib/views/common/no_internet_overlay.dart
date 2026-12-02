import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lottie/lottie.dart';
import 'package:basra_taksi/services/network_service.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class NoInternetOverlay extends StatefulWidget {
  final Widget child;
  const NoInternetOverlay({super.key, required this.child});

  @override
  State<NoInternetOverlay> createState() => _NoInternetOverlayState();
}

class _NoInternetOverlayState extends State<NoInternetOverlay> {
  final NetworkService _networkService = Get.find<NetworkService>();
  bool _isTransitioning = false;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // شاشة التطبيق الأصلية في الخلفية تعمل بشكل طبيعي
        widget.child,

        // طبقة الفحص والتحكم في الإظهار والإخفاء التفاعلي الفوري
        Obx(() {
          final bool isOffline = !_networkService.hasInternet.value;

          return Positioned.fill(
            child: IgnorePointer(
              ignoring: !isOffline,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 300),
                opacity: isOffline ? 1.0 : 0.0,
                // Keep the widget always in the tree so AnimatedOpacity
                // can smoothly transition — just hidden when online.
                child: Material(
                  color: context.palette.surface,
                  child: _buildNoInternetScreen(),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildNoInternetScreen() {
    return SafeArea(
      child: Column(
        children: [
          _buildAppBar(),
          const Spacer(),
          SizedBox(
            height: 220,
            child: Lottie.asset(
              'assets/images/vehicle.json',
              repeat: true,
              reverse: true,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) {
                return const Icon(
                  Icons.directions_car_rounded,
                  size: 100,
                  color: Color(0xFFFF6B00),
                );
              },
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'أوه! انقطع الاتصال',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w900,
              color: context.palette.textPrimary,
              fontFamily: 'Cairo',
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 45),
            child: Text(
              'تأكد من تفعيل بيانات الهاتف وصلاحية الرصيد أو الاتصال بشبكة واي فاي نشطة لمتابعة رحلتك.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                color: context.palette.textSecondary,
                height: 1.6,
                fontFamily: 'Cairo',
              ),
            ),
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 30),
            child: ElevatedButton(
              onPressed: _isTransitioning ? null : _handleRetry,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFF6B00),
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.orange.shade200,
                minimumSize: const Size(double.infinity, 55),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 0,
              ),
              child: _isTransitioning
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text(
                      'تحديث الحالة',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'Cairo',
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 20),
          AnimatedOpacity(
            opacity: _isTransitioning ? 1.0 : 0.7,
            duration: const Duration(milliseconds: 300),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.auto_awesome_rounded,
                    size: 16, color: Colors.orange.shade700),
                const SizedBox(width: 8),
                Text(
                  'سنعود للعمل تلقائياً فور توفر الشبكة',
                  style: TextStyle(
                    color: context.palette.textSecondary,
                    fontSize: 13,
                    fontFamily: 'Cairo',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Widget _buildAppBar() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Image.asset(
            'assets/images/t.png',
            height: 30,
            errorBuilder: (context, error, stackTrace) =>
                const Icon(Icons.local_taxi, color: Colors.orange),
          ),
          const SizedBox(width: 10),
          const Text(
            'تكسي البصرة',
            style: TextStyle(
              fontWeight: FontWeight.w900,
              fontSize: 18,
              color: Color(0xFFFF6B00),
              fontFamily: 'Cairo',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleRetry() async {
    HapticFeedback.lightImpact();
    setState(() {
      _isTransitioning = true;
    });

    await _networkService.checkRealConnection();

    if (mounted) {
      setState(() {
        _isTransitioning = false;
      });
    }
  }
}