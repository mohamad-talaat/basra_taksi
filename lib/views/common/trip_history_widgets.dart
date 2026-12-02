import 'package:basra_taksi/models/user_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/models/trip_model.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:basra_taksi/views/common/report_trip_dialog.dart';
import 'package:basra_taksi/widgets/state_views.dart';

/// Shared trip-history UI for BOTH rider and driver so the two screens look identical.
/// role: 'rider' | 'driver' (only changes the counterpart line, the money label and the report type).
class TripHistoryList extends StatefulWidget {
  final List<TripModel> trips;
  final String role;
  const TripHistoryList({super.key, required this.trips, required this.role});

  @override
  State<TripHistoryList> createState() => _TripHistoryListState();
}

class _TripHistoryListState extends State<TripHistoryList> {
  static const _g1 = Color(0xFF1E3A8A);
  static const _g2 = Color(0xFF3B82F6);

  String _filter = 'all'; // all | completed | cancelled

  bool get _isDriver => widget.role == UserType.driver.name;

  @override
  Widget build(BuildContext context) {
    final all = widget.trips;
    if (all.isEmpty) {
      return const AppEmptyState(
        icon: Icons.history_rounded,
        accent: _g2,
        title: 'لا توجد رحلات سابقة',
        message: 'ستظهر هنا جميع رحلاتك بعد إتمامها',
      );
    }

    final completed =
        all.where((t) => t.status == TripStatus.completed).toList();
    final cancelled =
        all.where((t) => t.status == TripStatus.cancelled).toList();
    // Driver: net earnings (same rule as the wallet cards); rider: what was paid.
    final money = completed.fold<double>(
        0, (s, t) => s + (_isDriver ? (t.driverEarning ?? t.fare) : t.fare));

    final shown = _filter == 'completed'
        ? completed
        : _filter == 'cancelled'
            ? cancelled
            : all;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
          16, 16, 16, 28 + MediaQuery.viewPaddingOf(context).bottom),
      children: [
        _banner(all.length, completed.length, money),
        const SizedBox(height: 16),
        _chips(all.length, completed.length, cancelled.length),
        const SizedBox(height: 16),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Center(
              child: Text('لا توجد رحلات في هذا التصنيف',
                  style: TextStyle(
                      color: context.palette.textDisabled, fontSize: 14)),
            ),
          )
        else
          ...shown.map((t) => Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: TripHistoryCard(trip: t, role: widget.role),
              )),
      ],
    );
  }

  // ── Summary banner
  Widget _banner(int total, int completed, double money) {
    Widget stat(IconData icon, String value, String label) => Expanded(
          child: Column(children: [
            Icon(icon, color: Colors.white70, size: 20),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value,
                  maxLines: 1,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 2),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 11.5)),
          ]),
        );

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            colors: [_g1, _g2],
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
              color: _g2.withValues(alpha: 0.35),
              blurRadius: 18,
              offset: const Offset(0, 8))
        ],
      ),
      child: Row(children: [
        stat(Icons.local_taxi_rounded, '$total', 'إجمالي الرحلات'),
        Container(width: 1, height: 44, color: Colors.white24),
        stat(Icons.check_circle_rounded, '$completed', 'مكتملة'),
        Container(width: 1, height: 44, color: Colors.white24),
        stat(Icons.account_balance_wallet_rounded, '${_money(money)} د.ع',
            _isDriver ? 'إجمالي الأرباح' : 'إجمالي المصروف'),
      ]),
    );
  }

  // ── Filter chips
  Widget _chips(int all, int completed, int cancelled) {
    Widget chip(String label, String value, int count) {
      final sel = _filter == value;
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: ChoiceChip(
          label: Text('$label ($count)'),
          selected: sel,
          showCheckmark: false,
          selectedColor: _g2.withValues(alpha: 0.12),
          backgroundColor: context.palette.surface,
          labelStyle: TextStyle(
            fontSize: 12.5,
            fontWeight: sel ? FontWeight.bold : FontWeight.w500,
            color: sel
                ? (Theme.of(context).brightness == Brightness.dark ? _g2 : _g1)
                : context.palette.textSecondary,
          ),
          side: BorderSide(color: sel ? _g2 : context.palette.border),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          onSelected: (_) => setState(() => _filter = value),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        chip('الكل', 'all', all),
        chip('مكتملة', 'completed', completed),
        chip('ملغاة', 'cancelled', cancelled),
      ]),
    );
  }
}

String _money(num v) => v
    .round()
    .toString()
    .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');

/// One trip card — same widget for rider and driver.
class TripHistoryCard extends StatelessWidget {
  final TripModel trip;
  final String role;
  const TripHistoryCard({super.key, required this.trip, required this.role});

  bool get _isDriver => role == UserType.driver.name;

  Widget _commissionRow(BuildContext context) {
    final commission = trip.commission ?? 0;
    Widget cell(String label, double value, Color c) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 11.5, color: context.palette.textSecondary)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text('${_money(value)} د.ع',
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800, color: c)),
            ),
          ]),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: context.palette.surfaceVariant,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.palette.border),
      ),
      child: Row(children: [
        cell('عمولة التطبيق', commission, const Color(0xFFEF4444)),
        const SizedBox(width: 12),
        Container(width: 1, height: 32, color: context.palette.border),
        const SizedBox(width: 12),
        cell('صافي أرباحك', trip.driverEarning ?? (trip.fare - commission),
            const Color(0xFF10B981)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = _statusColor(trip.status);
    final other = (_isDriver ? trip.riderName : trip.driverName)?.trim();

    return Container(
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
              color: color.withValues(alpha: 0.16),
              blurRadius: 16,
              offset: const Offset(0, 6))
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Column(
          children: [
            Container(height: 5, color: color),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // status + date
                  Row(children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(_statusIcon(trip.status), size: 14, color: color),
                        const SizedBox(width: 5),
                        Text(trip.statusText,
                            style: TextStyle(
                                color: color,
                                fontSize: 12,
                                fontWeight: FontWeight.bold)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Icon(Icons.access_time_rounded,
                                size: 15, color: context.palette.textDisabled),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(_formatDate(trip.createdAt),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: context.palette.textSecondary,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600)),
                            ),
                          ]),
                    ),
                  ]),
                  const SizedBox(height: 14),

                  // route timeline + fare
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: _route()),
                    const SizedBox(width: 12),
                    Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(_money(trip.fare),
                              style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF10B981))),
                          Text('د.ع',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  color: context.palette.textSecondary)),
                        ]),
                  ]),
                  if (_isDriver &&
                      trip.status == TripStatus.completed &&
                      trip.commission != null) ...[
                    const SizedBox(height: 12),
                    _commissionRow(context),
                  ],
                  const SizedBox(height: 14),

                  // info pills
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    _pill(Icons.straighten_rounded,
                        '${trip.distance.toStringAsFixed(1)} كم'),
                    _pill(Icons.timer_outlined,
                        '${trip.estimatedDuration} دقيقة'),
                    if ((trip.paymentMethod ?? '').isNotEmpty)
                      _pill(Icons.payments_outlined,
                          _paymentLabel(trip.paymentMethod!)),
                    if (other != null && other.isNotEmpty)
                      _pill(
                          _isDriver
                              ? Icons.person_outline_rounded
                              : Icons.local_taxi_outlined,
                          other),
                  ]),
                ],
              ),
            ),

            // footer
            Container(
              margin: const EdgeInsets.only(top: 12),
              padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 16, 0),
              decoration: BoxDecoration(
                color: context.palette.surfaceVariant,
                border: Border(top: BorderSide(color: context.palette.border)),
              ),
              child: Row(children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: _copy,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.receipt_long_rounded,
                            size: 15,
                            color: context.palette.textSecondary,
                          ),
                          const SizedBox(width: 4),

                          // 2. غلفنا التيكست بـ Flexible مع overflow عشان يتقص بنقط
                          Flexible(
                            child: Text(
                              '#${trip.tripCode}',
                              overflow: TextOverflow.ellipsis,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 12,
                                color: context.palette.textSecondary,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),

                          Icon(
                            Icons.copy_rounded,
                            size: 14,
                            color: Colors.blue.shade400,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),

                // const Spacer(),
                TextButton.icon(
                  onPressed: () =>
                      ReportTripDialog.show(trip: trip, userType: role),
                  icon: const Icon(Icons.flag_rounded, size: 17),
                  label: const Text('إبلاغ عن مشكلة'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    minimumSize: const Size(0, 48),
                    textStyle: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _route() {
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Column(children: [
          const Icon(Icons.circle, size: 12, color: Color(0xFF10B981)),
          Expanded(
            child: Builder(
              builder: (context) => Container(
                  width: 2,
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  color: context.palette.border),
            ),
          ),
          const Icon(Icons.location_on_rounded,
              size: 18, color: Color(0xFFEF4444)),
        ]),
        const SizedBox(width: 12),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _addr('من', trip.pickupLocation.address),
            const SizedBox(height: 12),
            _addr('إلى', trip.destinationLocation.address),
          ]),
        ),
      ]),
    );
  }

  Widget _addr(String label, String text) => Builder(
        builder: (context) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: TextStyle(
                    fontSize: 11, color: context.palette.textDisabled)),
            const SizedBox(height: 1),
            Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w600)),
          ],
        ),
      );

  Widget _pill(IconData icon, String text) => Builder(
        builder: (context) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
              color: context.palette.surfaceVariant,
              borderRadius: BorderRadius.circular(10)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 14, color: context.palette.textSecondary),
            const SizedBox(width: 5),
            Flexible(
              child: Text(text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12, color: context.palette.textPrimary)),
            ),
          ]),
        ),
      );

  static String _paymentLabel(String m) {
    switch (m) {
      case 'cash':
        return 'نقدًا';
      case 'wallet':
      case 'app':
        return 'المحفظة';
      default:
        return m;
    }
  }

  static Color _statusColor(TripStatus s) {
    switch (s) {
      case TripStatus.pending:
        return Colors.orange;
      case TripStatus.accepted:
        return Colors.blue;
      case TripStatus.driverArrived:
        return Colors.teal;
      case TripStatus.inProgress:
        return Colors.purple;
      case TripStatus.completed:
        return const Color(0xFF10B981);
      case TripStatus.cancelled:
        return Colors.red;
    }
  }

  static IconData _statusIcon(TripStatus s) {
    switch (s) {
      case TripStatus.completed:
        return Icons.check_circle_rounded;
      case TripStatus.cancelled:
        return Icons.cancel_rounded;
      case TripStatus.inProgress:
        return Icons.directions_car_rounded;
      default:
        return Icons.schedule_rounded;
    }
  }

  static String _formatDate(DateTime d) {
    final now = DateTime.now();
    final days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(d.year, d.month, d.day))
        .inDays;
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    if (days == 0) return 'اليوم $hh:$mm';
    if (days == 1) return 'أمس $hh:$mm';
    if (days < 7) return 'منذ $days أيام';
    return '${d.day}/${d.month}/${d.year}';
  }

  void _copy() {
    Clipboard.setData(ClipboardData(text: trip.tripCode));
    Get.snackbar(
      'تم النسخ',
      'تم نسخ كود الرحلة: ${trip.tripCode}',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: Colors.green,
      colorText: Colors.white,
      duration: const Duration(seconds: 2),
      icon: const Icon(Icons.check_circle, color: Colors.white),
    );
  }
}
