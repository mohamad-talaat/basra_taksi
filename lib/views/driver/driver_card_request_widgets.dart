import 'package:flutter/material.dart';
import 'package:basra_taksi/widgets/state_views.dart';
import 'package:basra_taksi/controllers/driver_controller.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/models/user_model.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/core/theme/app_spacing.dart';
import 'package:basra_taksi/main.dart';
import 'package:get/get.dart';
import '../../utils/ui/iraqi_currency_helper.dart';





class TripRequestWidgets {
  static Widget buildTripRequestCard({
    required TripModel trip,
    required int index,
    required Future<UserModel?> Function(String riderId) getRiderInfo,
    required PageController tripRequestsController,
    required ValueNotifier<bool> isExpansionTileOpen,
    required VoidCallback onTripAcceptedByOther,
    required VoidCallback onTripExpired,
  }) {
    return _TripRequestCard(
      trip: trip,
      getRiderInfo: getRiderInfo,
      isExpansionTileOpen: isExpansionTileOpen,
    );
  }

  
  static String formatDuration(int minutes) {
    final total = minutes.round();
    if (total < 60) return '$total دقيقة';
    final h = total ~/ 60;
    final m = total % 60;
    return m == 0
        ? '$h ${h == 1 ? 'ساعة' : 'ساعات'}'
        : '$h ${h == 1 ? 'ساعة' : 'ساعات'} و$m دقيقة';
  }

  
  static Widget buildTripLocations(TripModel trip) {
    final stops = trip.additionalStops;
    final List<_TimelineStop> items = [
      _TimelineStop(
        color: AppColors.success,
        icon: Icons.circle,
        iconSize: 10,
        address: trip.pickupLocation.address,
        label: 'الانطلاق',
      ),
      ...stops.asMap().entries.map((e) => _TimelineStop(
            color: AppColors.brand,
            icon: Icons.circle,
            iconSize: 8,
            address: e.value.address,
            label: 'محطة ${e.key + 2}',
          )),
      _TimelineStop(
        color: AppColors.danger,
        icon: Icons.location_on,
        iconSize: 13,
        address: trip.destinationLocation.address,
        label: 'الوصول',
      ),
    ];

    return Builder(builder: (context) => Container(
      padding: const EdgeInsetsDirectional.fromSTEB(10, 10, 10, 8),
      decoration: BoxDecoration(
        color: context.palette.surfaceVariant,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(items.length, (i) {
          final stop = items[i];
          final isLast = i == items.length - 1;
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 20,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(stop.icon, color: stop.color, size: stop.iconSize),
                      if (!isLast)
                        Expanded(
                          child: Center(
                            child: Container(
                              width: 2,
                              color: context.palette.textDisabled
                                  .withValues(alpha: 0.4),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: isLast ? 0 : 5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          stop.label,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            color: stop.color,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          stop.address,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: context.palette.textPrimary,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    ));
  }

  
  static Widget buildTripStats(TripModel trip) {
    final double displayFare = IraqiCurrencyHelper.roundUpTo250(
      (trip.originalFare != null && trip.originalFare! > 0)
          ? trip.originalFare!
          : trip.fare + (trip.discountAmount ?? 0),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: _StatCell(
                icon: Icons.straighten_rounded,
                iconColor: AppColors.neutral500,
                value: '${trip.distance.toStringAsFixed(1)} كم',
                label: 'المسافة',
              ),
            ),
            _vertDivider(),
            Expanded(
              child: _StatCell(
                icon: Icons.access_time_rounded,
                iconColor: AppColors.brand,
                value: formatDuration(trip.estimatedDuration),
                label: 'المدة',
              ),
            ),
            _vertDivider(),
            Expanded(
              child: _StatCell(
                icon: trip.isRush ? Icons.flash_on_rounded : Icons.attach_money_rounded,
                iconColor: trip.isRush ? AppColors.danger : AppColors.success,
                value: '${displayFare.toInt()} د.ع',
                label: trip.isRush ? 'أجرة مستعجلة' : 'الأجرة',
                valueBold: true,
                valueColor: trip.isRush ? AppColors.dangerDark : AppColors.successDark,
              ),
            ),
          ],
        ),
      ],
    );
  }

  static Widget _vertDivider() => const SizedBox(width: 8);

  
  static Widget _buildInlineTags(TripModel trip) {
    final tags = <Widget>[];

    final note = trip.notes ?? '';
    if (note.isNotEmpty) {
      tags.add(
          _inlineTag(Icons.chat_bubble_outline, 'ملاحظة: $note', Colors.teal));
    }

    if (tags.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: Wrap(spacing: 6, runSpacing: 6, children: tags),
    );
  }

  static Widget _inlineTag(IconData icon, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 12),
          const SizedBox(width: 4),
          Text(value,
              style: TextStyle(
                  fontSize: 10.5, fontWeight: FontWeight.bold, color: color)),
        ],
      ),
    );
  }
}


class _TimelineStop {
  final Color color;
  final IconData icon;
  final double iconSize;
  final String address;
  final String label;
  const _TimelineStop({
    required this.color,
    required this.icon,
    required this.iconSize,
    required this.address,
    required this.label,
  });
}




class _StatCell extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String value;
  final String label;
  final bool valueBold;
  final Color? valueColor;

  const _StatCell({
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.label,
    this.valueBold = false,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      decoration: BoxDecoration(
        color: c.surfaceVariant,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.border),
      ),
      child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: iconColor),
            const SizedBox(width: 3),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: valueBold ? FontWeight.w900 : FontWeight.bold,
                    color: valueColor ?? context.palette.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 1),
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 10,
            color: valueBold
                ? (valueColor ?? context.palette.textSecondary)
                : context.palette.textSecondary,
          ),
        ),
      ],
      ),
    );
  }
}




class _TripRequestCard extends StatefulWidget {
  final TripModel trip;
  final Future<UserModel?> Function(String riderId) getRiderInfo;
  final ValueNotifier<bool> isExpansionTileOpen;

  const _TripRequestCard({
    required this.trip,
    required this.getRiderInfo,
    required this.isExpansionTileOpen,
  });

  @override
  State<_TripRequestCard> createState() => _TripRequestCardState();
}

class _TripRequestCardState extends State<_TripRequestCard> {
  UserModel? _cachedRider;
  bool _isLoadingRider = true;
  String? _lastFetchedRiderId;

  @override
  void initState() {
    super.initState();
    _fetchRiderIfNeeded();
  }

  @override
  void didUpdateWidget(_TripRequestCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trip.riderId != _lastFetchedRiderId) {
      _fetchRiderIfNeeded();
    } else if (oldWidget.trip.fare != widget.trip.fare ||
        oldWidget.trip.isRush != widget.trip.isRush ||
        oldWidget.trip.status != widget.trip.status) {
      setState(() {});
    }
  }

  Future<void> _fetchRiderIfNeeded() async {
    final riderId = widget.trip.riderId;
    if (riderId == null || riderId == _lastFetchedRiderId) return;
    _lastFetchedRiderId = riderId;
    if (!mounted) return;
    setState(() => _isLoadingRider = true);
    try {
      final user = await widget.getRiderInfo(riderId);
      if (mounted)
        setState(() {
          _cachedRider = user;
          _isLoadingRider = false;
        });
    } catch (_) {
      if (mounted) setState(() => _isLoadingRider = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingRider) {
      return const SkeletonCard(padding: EdgeInsets.all(24.0));
    }

    return Obx(() {
      final driver = DriverController.to;
      final liveTrip =
          driver.tripRequests.firstWhereOrNull((t) => t.id == widget.trip.id) ??
              widget.trip;
      return _buildCard(liveTrip);
    });
  }

  Widget _buildCard(TripModel trip) {
    return Container(
      margin: EdgeInsets.zero,
      decoration: BoxDecoration(
        color: Colors.transparent,
        border: trip.isRush
            ? Border.all(color: AppColors.danger, width: 1.5)
            : null,
        borderRadius: trip.isRush ? BorderRadius.circular(20) : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36,
            height: 3,
            margin: const EdgeInsets.only(top: 4, bottom: 4),
            decoration: BoxDecoration(
              color: context.palette.border,
              borderRadius: BorderRadius.circular(10),
            ),
          ),

          // if (trip.isRush)
          //   Container(
          //     width: double.infinity,
          //     margin: const EdgeInsets.only(bottom: 6),
          //     padding: const EdgeInsets.symmetric(vertical: 6),
          //     decoration: BoxDecoration(
          //       gradient: LinearGradient(
          //         colors: [Colors.red.shade400, Colors.orange.shade400],
          //       ),
          //       borderRadius: BorderRadius.circular(10),
          //     ),
          //     child: const Row(
          //       mainAxisAlignment: MainAxisAlignment.center,
          //       children: [
          //         Icon(Icons.flash_on, color: Colors.white, size: 14),
          //         // SizedBox(width: 4),
          //         // Text(
          //         //   'رحلة مستعجلة - أجرة أعلى',
          //         //   style: TextStyle(
          //         //     color: Colors.white,
          //         //     fontWeight: FontWeight.bold,
          //         //     fontSize: 12,
          //         //   ),
          //         // ),
          //       ],
          //     ),
          //   ),

          
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Obx(() {
              final liveTrip = DriverController.to.tripRequests
                      .firstWhereOrNull((t) => t.id == trip.id) ??
                  trip;
              final int currentIndex = DriverController.to.tripRequests.indexOf(liveTrip) + 1;
              final int displayIndex = currentIndex > 0 ? currentIndex : 1;

              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  
                  if (liveTrip.isRoundTrip) ...[
                    Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: context.palette.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: context.palette.border, width: 1),
                      ),
                      child: const Icon(
                        Icons.swap_horiz_rounded,
                        color: Color(0xFF455A64), 
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],

                  
                  if (liveTrip.waitingTime > 0) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.brandSoft,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: context.edgeOf(Colors.orange)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.access_time_rounded,
                            color: Colors.orange.shade700,
                            size: 13,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${liveTrip.waitingTime}د',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: context.inkOf(Colors.orange, 800),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],

                  
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: context.palette.surfaceVariant,
                      border: Border.all(color: context.palette.border),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      liveTrip.riderTypeLabel,
                      style: TextStyle(
                        color: context.palette.textPrimary,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),

                  
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.brand,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      liveTrip.isPlusTrip ? 'بلس' : 'توفير',
                      style: const TextStyle(
                        color: AppColors.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),

                  
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.brandSoft,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.brand),
                    ),
                    child: Text(
                      '$displayIndex',
                      style: TextStyle(
                        color: context.inkOf(Colors.orange, 800),
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              );
            }),
          ),

          
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TripRequestWidgets.buildTripLocations(trip),
                  Divider(color: context.palette.border, thickness: 1, height: 8),
                  TripRequestWidgets.buildTripStats(trip),
                  TripRequestWidgets._buildInlineTags(trip),
                  const SizedBox(height: 2),
                ],
              ),
            ),
          ),

          
          SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 6),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
              child: HoldToAcceptButton(trip: trip),
            ),
          ),
        ],
      ),
    );
  }
}




class HoldToAcceptButton extends StatefulWidget {
  final TripModel trip;
  const HoldToAcceptButton({super.key, required this.trip});

  @override
  State<HoldToAcceptButton> createState() => _HoldToAcceptButtonState();
}

class _HoldToAcceptButtonState extends State<HoldToAcceptButton>
    with TickerProviderStateMixin {
  late AnimationController _progressController;
  late AnimationController _holdController;
  bool _isCompleted = false;
  bool _showHint = false;
  bool _isProcessing = false;

  DateTime? _tripExpiresAt;
  String? _currentTripId;

  static final Map<String, bool> _tripAcceptLocks = {};

  @override
  void initState() {
    super.initState();
    _currentTripId = widget.trip.id;
    _tripExpiresAt = widget.trip.expiresAt;
    _setupProgressAnimation();

    _holdController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    );

    _holdController.addStatusListener((status) async {
      if (status == AnimationStatus.completed &&
          !_isCompleted &&
          !_isProcessing) {
        final tripId = widget.trip.id;
        if (_tripAcceptLocks[tripId] == true) {
          logger.w('🔒 رحلة $tripId قيد المعالجة');
          if (mounted)
            setState(() {
              _isCompleted = false;
              _showHint = false;
            });
          return;
        }
        _tripAcceptLocks[tripId] = true;
        _isCompleted = true;
        _isProcessing = true;
        try {
          await DriverController.to.acceptTripRequest(widget.trip);
        } catch (e) {
          logger.e('❌ خطأ في قبول الرحلة: $e');
          if (mounted)
            setState(() {
              _isCompleted = false;
              _isProcessing = false;
            });
        } finally {
          await Future.delayed(const Duration(seconds: 2));
          _tripAcceptLocks.remove(tripId);
          _isProcessing = false;
        }
      }
    });
  }

  void _setupProgressAnimation() {
    final now = DateTime.now();
    final expiresAt = _tripExpiresAt ?? now.add(const Duration(seconds: 60));
    final remaining = expiresAt.difference(now);

    if (remaining.isNegative || remaining.inSeconds <= 0) {
      _progressController = AnimationController(
          vsync: this, duration: const Duration(seconds: 1), value: 1.0);
      return;
    }
    const total = Duration(seconds: 60);
    final elapsed = total - remaining;
    final initialValue =
        (elapsed.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);

    _progressController = AnimationController(
        vsync: this, duration: remaining, value: initialValue);
    if (remaining.inSeconds > 0) _progressController.forward();
  }

  @override
  void didUpdateWidget(HoldToAcceptButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trip.id != widget.trip.id) {
      _currentTripId = widget.trip.id;
      _tripExpiresAt = widget.trip.expiresAt;
      _isCompleted = false;
      _isProcessing = false;
      _showHint = false;
      _progressController.dispose();
      _setupProgressAnimation();
    }
  }

  @override
  void dispose() {
    _progressController.dispose();
    _holdController.dispose();
    super.dispose();
  }

  void _onTap() {
    if (!_isCompleted && !_showHint) {
      setState(() => _showHint = true);
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _showHint = false);
      });
    }
  }

  void _onLongPressStart(LongPressStartDetails _) {
    if (!_isCompleted) {
      setState(() => _showHint = false);
      _holdController.forward();
    }
  }

  void _onLongPressEnd(LongPressEndDetails _) {
    if (!_isCompleted) _holdController.reverse();
  }

  @override
  Widget build(BuildContext context) {
    const double height = AppSpacing.minTouchTarget;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: _onTap,
          onLongPressStart: _onLongPressStart,
          onLongPressEnd: _onLongPressEnd,
          child: AnimatedBuilder(
            animation: Listenable.merge([_progressController, _holdController]),
            builder: (context, _) {
              return ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  height: height,
                  decoration: const BoxDecoration(color: Color(0xFFFF9800)),
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      FractionallySizedBox(
                        widthFactor: _progressController.value,
                        alignment: Alignment.centerLeft,
                        child: Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Colors.orange, Colors.redAccent],
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                            ),
                          ),
                        ),
                      ),
                      FractionallySizedBox(
                        widthFactor: _holdController.value,
                        alignment: Alignment.centerLeft,
                        child: Container(color: Colors.black.withValues(alpha: 0.18)),
                      ),
                      const Center(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.touch_app,
                                color: Colors.white, size: 20),
                            SizedBox(width: 8),
                            Text(
                              'اضغط مطولاً للقبول',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        if (_showHint)
          PositionedDirectional(
            top: -36,
            start: 0,
            end: 0,
            child: Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                    color: context.palette.textPrimary,
                    borderRadius: BorderRadius.circular(8)),
                child: const Text('يرجى الضغط باستمرار',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
              ),
            ),
          ),
      ],
    );
  }
}




class CustomExpandableTile extends StatefulWidget {
  final String title;
  final Widget child;
  final bool initiallyExpanded;

  const CustomExpandableTile({
    super.key,
    required this.title,
    required this.child,
    this.initiallyExpanded = false,
  });

  @override
  State<CustomExpandableTile> createState() => _CustomExpandableTileState();
}

class _CustomExpandableTileState extends State<CustomExpandableTile> {
  late bool expanded;

  @override
  void initState() {
    super.initState();
    expanded = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => setState(() => expanded = !expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(widget.title,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 14)),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: context.palette.textSecondary,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: expanded
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: widget.child,
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}











































































































































































































































































































































































































































































































































































































































































































































































































































































