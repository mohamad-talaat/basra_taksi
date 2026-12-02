import 'package:basra_taksi/controllers/my_map_controller.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/services/location_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Compact suggestions panel under the search bar.
///
/// Layout (Uber / Bolt style): one slim row of quick actions ("my location" /
/// "pick on map"), then dense result rows ordered nearest-first; matches that
/// lie farther away follow a slim "نتائج أخرى أبعد" divider. With an empty
/// box only the two quick actions show. The panel uses all the room above the
/// keyboard so many more rows are visible at once.
class SearchResultsOverlay extends StatelessWidget {
  const SearchResultsOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Get.find<MyMapController>();
    final palette = context.palette;
    final topInset = MediaQuery.paddingOf(context).top;

    return Obx(() {
      final isOpen = c.isSearchOpen.value;
      final results = c.searchResults.toList();
      final searching = c.isSearching.value;
      final hasLocation = c.currentLocation.value != null;

      if (!isOpen && results.isEmpty) return const SizedBox.shrink();

      return PositionedDirectional(
        top: topInset + 78,
        start: 16,
        end: 16,
        bottom: 12,
        // Align lets the card hug its content while still being capped by the
        // room left above the keyboard; taps outside the card reach the map.
        child: Align(
          alignment: AlignmentDirectional.topCenter,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: palette.border),
              boxShadow: [
                BoxShadow(
                  color: palette.shadow,
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: c.searchController,
              builder: (context, value, _) {
                final isTyping = value.text.trim().isNotEmpty;
                final items =
                    isTyping ? results : const <LocationSearchResult>[];
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _QuickActions(controller: c, hasLocation: hasLocation),
                    if (searching)
                      const LinearProgressIndicator(
                        minHeight: 2,
                        color: AppColors.brand,
                        backgroundColor: Colors.transparent,
                      )
                    else if (items.isNotEmpty || isTyping)
                      Divider(height: 1, color: palette.border),
                    if (items.isNotEmpty)
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          padding: EdgeInsets.zero,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          itemCount: items.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            indent: 48,
                            endIndent: 12,
                            color: palette.border,
                          ),
                          itemBuilder: (context, i) {
                            final r = items[i];
                            final me = c.currentLocation.value;
                            final row = _PlaceRow(
                              result: r,
                              icon: Icons.place,
                              distanceKm: me == null
                                  ? null
                                  : LocationService.to
                                      .calculateDistance(me, r.latLng),
                              onTap: () {
                                c.selectSearchResult(r);
                                _closeSearch(c);
                                _startSelectionIfIdle(c);
                              },
                            );
                            if (!r.startsFarther) return row;
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [const _FartherDivider(), row],
                            );
                          },
                        ),
                      )
                    else if (isTyping && !searching)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Text(
                          'لا توجد نتائج، جرّب «حدد على الخريطة»',
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.textSecondary,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    });
  }
}

void _closeSearch(MyMapController c) {
  FocusManager.instance.primaryFocus?.unfocus();
  c.isSearchOpen.value = false;
  c.searchResults.clear();
  c.searchController.clear();
}

void _startSelectionIfIdle(MyMapController c) {
  if (c.currentStep.value != 'none') return;
  if (!c.isPickupConfirmed.value) {
    c.startLocationSelection('pickup');
  } else if (!c.isDestinationConfirmed.value) {
    c.startLocationSelection('destination');
  }
}

void _useMyLocation(MyMapController c) {
  final me = c.currentLocation.value;
  if (me == null) return;

  c.moveToLocation(me, zoom: 16.0);
  c.currentPinAddress.value = c.currentAddress.value;
  c.showConfirmButton.value = true;
  _startSelectionIfIdle(c);
  _closeSearch(c);
}

void _pickOnMap(MyMapController c) {
  _closeSearch(c);
  _startSelectionIfIdle(c);
}

/// "My location" + "Pick on map" as two slim chips instead of two big tiles.
class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.controller, required this.hasLocation});

  final MyMapController controller;
  final bool hasLocation;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          if (hasLocation) ...[
            Expanded(
              child: _ActionChip(
                icon: Icons.my_location,
                label: 'موقعي الحالي',
                highlighted: true,
                onTap: () => _useMyLocation(controller),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: _ActionChip(
              icon: Icons.pin_drop_outlined,
              label: 'حدد على الخريطة',
              onTap: () => _pickOnMap(controller),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final fg = highlighted ? AppColors.primary : palette.textPrimary;

    return Material(
      color: highlighted ? AppColors.brandSoft : palette.surfaceVariant,
      shape: StadiumBorder(
        side: BorderSide(
          color: highlighted
              ? AppColors.brand.withValues(alpha: 0.5)
              : palette.border,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Slim labelled rule shown above the first result that lies farther away.
class _FartherDivider extends StatelessWidget {
  const _FartherDivider();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      color: palette.surfaceVariant,
      padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 12, 6),
      child: Row(
        children: [
          Expanded(child: Divider(height: 1, color: palette.border)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              'نتائج أخرى أبعد',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: palette.textSecondary,
              ),
            ),
          ),
          Expanded(child: Divider(height: 1, color: palette.border)),
        ],
      ),
    );
  }
}

/// One dense suggestion row: icon, name, one-line address, distance.
class _PlaceRow extends StatelessWidget {
  const _PlaceRow({
    required this.result,
    required this.icon,
    required this.distanceKm,
    required this.onTap,
  });

  final LocationSearchResult result;
  final IconData icon;
  final double? distanceKm;
  final VoidCallback onTap;

  static String _format(double km) =>
      km < 1 ? '${(km * 100).round() * 10} م' : '${km.toStringAsFixed(1)} كم';

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final subtitle = result.address.trim();
    final showSubtitle = subtitle.isNotEmpty && subtitle != result.name;

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 12, 6),
          child: Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: const BoxDecoration(
                  color: AppColors.brandSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 15, color: AppColors.brandDark),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      result.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: palette.textPrimary,
                      ),
                    ),
                    if (showSubtitle)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (distanceKm != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8),
                  child: Text(
                    _format(distanceKm!),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: palette.textDisabled,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
