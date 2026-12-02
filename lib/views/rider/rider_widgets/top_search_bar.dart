import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class ExpandableSearchBar extends StatefulWidget {
  const ExpandableSearchBar({super.key});

  @override
  State<ExpandableSearchBar> createState() => _ExpandableSearchBarState();
}

class _ExpandableSearchBarState extends State<ExpandableSearchBar>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;
  final FocusNode _focusNode = FocusNode();
  final MyMapController mapController = Get.find<MyMapController>();

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 250),
      vsync: this,
    );

    _fadeAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOut,
    ));

    _scaleAnimation = Tween<double>(
      begin: 0.8,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.elasticOut,
    ));
  }

  @override
  void dispose() {
    _animationController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    final newState = !mapController.isSearchOpen.value;
    mapController.isSearchOpen.value = newState;

    if (newState) {
      _animationController.forward();
      Future.delayed(const Duration(milliseconds: 100), () {
        _focusNode.requestFocus();
      });
    } else {
      _animationController.reverse();
      _focusNode.unfocus();
      mapController.searchController.clear();
      mapController.searchResults.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Obx(() {
      final isExpanded = mapController.isSearchOpen.value;
      return PositionedDirectional(
        top: MediaQuery.of(context).padding.top + 16,
        start: 16,
        end: 16,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
          height: 56,
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: palette.border),
            boxShadow: [
              BoxShadow(
                color: palette.shadow,
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                margin: const EdgeInsetsDirectional.only(start: 4, end: 4),
                decoration: BoxDecoration(
                  color: palette.surfaceVariant,
                  shape: BoxShape.circle,
                ),
                child: Builder(
                  builder: (ctx) => IconButton(
                    constraints:
                        const BoxConstraints(minWidth: 48, minHeight: 48),
                    icon: Icon(Icons.menu, color: palette.textPrimary),
                    onPressed: () => Scaffold.of(ctx).openDrawer(),
                  ),
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: isExpanded
                      ? _buildExpandedSearch()
                      : _buildCollapsedSearch(),
                ),
              ),
              Container(
                margin: const EdgeInsetsDirectional.only(start: 4, end: 4),
                decoration: BoxDecoration(
                  color: isExpanded ? AppColors.danger : AppColors.brand,
                  shape: BoxShape.circle,
                ),
                child: IconButton(
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: Icon(
                    isExpanded ? Icons.close : Icons.search,
                    color: isExpanded ? AppColors.white : AppColors.primary,
                    size: 22,
                  ),
                  onPressed: _toggleSearch,
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildCollapsedSearch() {
    final palette = context.palette;
    return GestureDetector(
      key: const Key('collapsed'),
      behavior: HitTestBehavior.opaque,
      onTap: _toggleSearch,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Obx(() {
          String displayText;
          final step = mapController.currentStep.value;
          final isPickupSet = mapController.isPickupConfirmed.value;
          final isDestSet = mapController.isDestinationConfirmed.value;

          if (step == 'pickup') {
            displayText = 'اختر نقطة الانطلاق';
          } else if (step == 'destination') {
            displayText = 'اختر نقطة الوصول';
          } else if (isPickupSet && isDestSet) {
            displayText = mapController.selectedAddress.value.isNotEmpty
                ? mapController.selectedAddress.value
                : 'تم تحديد الوجهة';
          } else if (isPickupSet) {
            displayText = 'إلى أين؟';
          } else {
            displayText = 'إلى أين؟';
          }

          return Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: const BoxDecoration(
                  color: AppColors.brandSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  mapController.selectedAddress.value.isNotEmpty
                      ? Icons.location_on
                      : Icons.my_location,
                  color: mapController.selectedAddress.value.isNotEmpty
                      ? AppColors.danger
                      : AppColors.brandDark,
                  size: 16,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  textAlign: TextAlign.start,
                  displayText,
                  style: TextStyle(
                    color: mapController.selectedAddress.value.isNotEmpty
                        ? palette.textPrimary
                        : palette.textSecondary,
                    fontWeight:
                        mapController.selectedAddress.value.isNotEmpty ||
                                mapController.currentAddress.value.isNotEmpty
                            ? FontWeight.w600
                            : FontWeight.w500,
                    fontSize: 15,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  Widget _buildExpandedSearch() {
    final palette = context.palette;
    return ScaleTransition(
      key: const Key('expanded'),
      scale: _scaleAnimation,
      child: FadeTransition(
        opacity: _fadeAnimation,
        child: Container(
          height: 44,
          alignment: Alignment.center,
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: TextField(
            controller: mapController.searchController,
            focusNode: _focusNode,
            textInputAction: TextInputAction.search,
            textDirection: TextDirection.rtl,
            textAlignVertical: TextAlignVertical.center,
            style: TextStyle(
              fontSize: 14,
              color: palette.textPrimary,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              hintText: 'ابحث عن موقع في البصرة...',
              hintStyle: TextStyle(
                color: palette.textDisabled,
                fontSize: 13,
              ),
              filled: true,
              fillColor: palette.surfaceVariant,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 0,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: palette.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: BorderSide(color: palette.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(22),
                borderSide: const BorderSide(color: AppColors.brand, width: 1.5),
              ),
              suffixIcon: mapController.searchController.text.isNotEmpty
                  ? IconButton(
                      icon: Icon(Icons.clear,
                          size: 18, color: palette.textSecondary),
                      onPressed: () {
                        mapController.searchController.clear();
                        mapController.searchResults.clear();
                        setState(() {});
                      },
                    )
                  : Icon(Icons.search, size: 18, color: palette.textSecondary),
            ),
            onSubmitted: (value) async {
              if (value.trim().isNotEmpty) {
                await mapController.searchLocation(value);
                if (mapController.searchResults.isNotEmpty) {
                  final first = mapController.searchResults.first;
                  mapController.moveToLocation(first.latLng, zoom: 16.0);
                  mapController.selectSearchResult(first);
                  _toggleSearch();
                }
              }
            },
            onChanged: (value) {
              setState(() {});
              if (value.isNotEmpty) {
                mapController.searchLocation(value);
              } else {
                mapController.searchResults.clear();
              }
            },
          ),
        ),
      ),
    );
  }
}
