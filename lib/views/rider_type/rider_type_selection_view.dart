import 'package:basra_taksi/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/routes/app_routes.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:basra_taksi/views/rider_type/rider_types_config.dart';
import 'package:basra_taksi/views/rider_type/rider_type_service.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../services/image_service.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/widgets/state_views.dart';

class RiderTypeSelectionView extends StatefulWidget {
  const RiderTypeSelectionView({super.key});

  @override
  State<RiderTypeSelectionView> createState() => _RiderTypeSelectionViewState();
}

class _RiderTypeSelectionViewState extends State<RiderTypeSelectionView>
    with TickerProviderStateMixin {
  final AuthController authController = Get.find<AuthController>();
  RiderType? selectedType;
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  List<RiderTypeConfig> _configs = defaultRiderTypeConfigs;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOut,
    );
    _animationController.forward();
    _loadConfigs();
    _checkProfileCompletion();
  }

  Future<void> _checkProfileCompletion() async {
    final user = authController.currentUser.value;
    if (user == null) return;

    final isNameComplete =
        user.name.trim().isNotEmpty && user.name.trim().length >= 3;
    final isPhoneComplete =
        user.phone.trim().isNotEmpty && user.phone.trim().length >= 9;

    if (!isNameComplete || !isPhoneComplete) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Get.offNamed(AppRoutes.RIDER_PROFILE);
        Get.snackbar(
          'أكمل بياناتك',
          'يرجى إكمال رقم الهاتف والاسم للمتابعة',
          snackPosition: SnackPosition.TOP,
          backgroundColor: AppColors.brand,
          colorText: AppColors.primary,
          duration: const Duration(seconds: 3),
        );
      });
    }
  }

  Future<void> _loadConfigs() async {
    try {
      logger.w('🔄 Loading rider type configs...');
      final configs = await RiderTypeService.fetchConfigs();
      logger.w('✅ Loaded ${configs.length} rider type configs');

      if (!mounted) return;
      setState(() => _configs = configs);

      final imageUrls = configs
          .map((c) => c.imageUrl)
          .where((url) => url.startsWith('http'))
          .toList();

      if (imageUrls.isNotEmpty) {
        logger.w('📸 Pre-caching ${imageUrls.length} network images');
        ImageUploadService.to.precacheMultipleImages(imageUrls);
      }

      for (var config in configs) {
        if (!config.imageUrl.startsWith('http')) {
          precacheImage(AssetImage(config.imageUrl), context);
        }
      }
    } catch (e) {
      logger.w('❌ Error loading configs: $e');
    }
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  DateTime? currentBackPressTime;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (didPop) return;

        DateTime now = DateTime.now();

        if (currentBackPressTime == null ||
            now.difference(currentBackPressTime!) >
                const Duration(seconds: 2)) {
          currentBackPressTime = now;
          Get.snackbar(
            'تنبيه',
            'اضغط مرة أخرى للخروج من التطبيق',
            snackPosition: SnackPosition.BOTTOM,
            backgroundColor: context.palette.textPrimary,
            colorText: Colors.white,
            duration: const Duration(seconds: 2),
            margin: const EdgeInsets.all(20),
            borderRadius: 20,
          );
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: Column(
              children: [
                _buildHeader(),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final double cardHeight =
                          (constraints.maxHeight * 0.22).clamp(120, 180);
                      final double spacing =
                          (constraints.maxHeight * 0.02).clamp(8, 16);

                      return SingleChildScrollView(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                            20, 8, 20, 24),
                        physics: const BouncingScrollPhysics(),
                        child: Column(
                          children: _configs.map((config) {
                            return Padding(
                              padding: EdgeInsets.only(bottom: spacing),
                              child: _buildRiderTypeCard(
                                config: config,
                                height: cardHeight,
                              ),
                            );
                          }).toList(),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 20, 12),
      child: Column(
        children: [
          Container(
            width: 44,
            height: 4,
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: AppColors.brand,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Text(
            'اختر نوع الخدمة',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: palette.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'حدد الخدمة التي تريد استخدامها',
            style: TextStyle(
              fontSize: 15,
              color: palette.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openExternalLink(String url) async {
    try {
      final uri = Uri.parse(url);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        Get.snackbar(
          'خطأ',
          'تعذر فتح الرابط',
          snackPosition: SnackPosition.TOP,
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      }
    } catch (e) {
      Get.snackbar(
        'خطأ',
        'تعذر فتح الرابط: $e',
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  Future<void> _proceedWithSelection(RiderType type) async {
    try {
      final user = authController.currentUser.value;
      if (user == null) return;

      if (type == RiderType.regularTaxi ||
          type == RiderType.delivery ||
          type == RiderType.lineService) {
        authController.updateUserRiderType(type.name);

        Get.offAllNamed(
          AppRoutes.RIDER_HOME,
          arguments: {'type': type},
        );
        return;
      }
    } catch (e) {
      Get.snackbar(
        'خطأ',
        'حدث خطأ أثناء المتابعة: $e',
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    }
  }

  Widget _buildRiderTypeCard({
    required RiderTypeConfig config,
    required double height,
  }) {
    final bool isSelected = selectedType == config.type;

    return TweenAnimationBuilder<double>(
      duration: const Duration(milliseconds: 300),
      tween: Tween(begin: 0.0, end: isSelected ? 1.0 : 0.0),
      builder: (context, value, child) {
        return Transform.scale(
          scale: 1 + (value * 0.03),
          child: GestureDetector(
            onTap: () {
              if (config.isExternal && config.externalUrl != null) {
                _openExternalLink(config.externalUrl!);
              } else {
                setState(() => selectedType = config.type);
                _proceedWithSelection(config.type);
              }
            },
            child: Container(
              height: height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  colors: [
                    config.gradientColors.first.withValues(alpha: 0.45),
                    config.gradientColors.last.withValues(alpha: 0.45),
                  ],
                  begin: AlignmentDirectional.topEnd,
                  end: AlignmentDirectional.bottomStart,
                ),
                boxShadow: [
                  BoxShadow(
                    color: isSelected
                        ? AppColors.brand.withValues(alpha: 0.35)
                        : context.palette.shadow,
                    blurRadius: isSelected ? 20 : 8,
                    offset: Offset(0, isSelected ? 8 : 4),
                  ),
                ],
                border: Border.all(
                  color: isSelected ? AppColors.brand : context.palette.border,
                  width: isSelected ? 2.5 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    config.imageUrl.startsWith('http')
                        ? CachedNetworkImage(
                            imageUrl: config.imageUrl,
                            fit: BoxFit.fill,
                            placeholder: (context, url) => AppShimmer(
                              child: SkeletonBox(
                                  height: height, radius: 20),
                            ),
                            errorWidget: (context, url, error) => Container(
                              color:
                                  config.gradientColors.first.withValues(alpha: 0.3),
                              child: const Icon(
                                Icons.image_not_supported,
                                color: Colors.white70,
                                size: 40,
                              ),
                            ),
                          )
                        : Image.asset(
                            config.imageUrl,
                            fit: BoxFit.fill,
                            color: Colors.white.withValues(alpha: 0.05),
                            colorBlendMode: BlendMode.lighten,
                            errorBuilder: (context, error, stackTrace) =>
                                Container(
                              color:
                                  config.gradientColors.first.withValues(alpha: 0.3),
                              child: const Icon(
                                Icons.image_not_supported,
                                color: Colors.white70,
                                size: 40,
                              ),
                            ),
                          ),
                    if (isSelected)
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
