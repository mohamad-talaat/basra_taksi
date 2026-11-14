import 'package:basra_taksi/main.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/controllers/auth_controller.dart';
import 'package:basra_taksi/controllers/shared_rating_controller.dart';
import 'package:basra_taksi/views/common/rating_tags_section.dart';

/// "تقييماتي" — Rider's ratings (given by drivers). Same data source as the captain screen:
/// GET /api/ratings/unified/:userId via SharedRatingController.
class RiderRatingsScreen extends StatefulWidget {
  const RiderRatingsScreen({super.key});

  @override
  State<RiderRatingsScreen> createState() => _RiderRatingsScreenState();
}

class _RiderRatingsScreenState extends State<RiderRatingsScreen> {
  static const _accent = Color(0xFF00897B);

  bool _loading = true;
  String? _error;
  double _average = 0;
  int _total = 0;
  List<Map<String, dynamic>> _breakdown = const [];
  List<Map<String, dynamic>> _recent = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final riderId = AuthController.to.currentUser.value?.id;
    if (riderId == null) {
      setState(() {
        _loading = false;
        _error = 'تعذر تحديد حسابك';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final res = await SharedRatingController.to.load(riderId);
      logger.w('[RiderRatings] riderId=$riderId total=${res['total']}');
      if (res['success'] == true) {
        setState(() {
          _average = (res['average'] as num?)?.toDouble() ?? 0;
          _total = (res['total'] as num?)?.toInt() ?? 0;
          _breakdown = List<Map<String, dynamic>>.from(
              (res['breakdown'] as List?) ?? const []);
          _recent = List<Map<String, dynamic>>.from(
              (res['ratings'] as List?) ?? const []);
          _loading = false;
        });
      } else {
        setState(() {
          _loading = false;
          _error = 'تعذر تحميل التقييمات، حاول مرة أخرى';
        });
      }
    } catch (e) {
      logger.w('[RiderRatings] load failed: $e');
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل التقييمات، تحقق من الاتصال بالإنترنت';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF7F8FA),
      appBar: AppBar(
        title: const Text('تقييماتي'),
        centerTitle: true,
        backgroundColor: _accent,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: RefreshIndicator(onRefresh: _load, child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());

    if (_error != null) {
      return ListView(
        children: [
          const SizedBox(height: 120),
          Icon(Icons.error_outline, size: 56, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          Text(_error!,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 14)),
          const SizedBox(height: 16),
          Center(
              child: OutlinedButton(
                  onPressed: _load, child: const Text('إعادة المحاولة'))),
        ],
      );
    }

    if (_total == 0) {
      return ListView(
        children: [
          const SizedBox(height: 100),
          Icon(Icons.star_border_rounded,
              size: 64, color: Colors.grey.shade300),
          const SizedBox(height: 12),
          Text('لا يوجد تقييمات بعد',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 15)),
          const SizedBox(height: 6),
          Text('سيظهر تقييم السائقين لك هنا بعد إتمام رحلاتك',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade500, fontSize: 12)),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildSummaryCard(),
        const SizedBox(height: 20),
        Text('تفاصيل التقييمات',
            style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade800)),
        const SizedBox(height: 10),
        _buildBreakdownCard(),
        const SizedBox(height: 20),
        Obx(() {
          final c = SharedRatingController.to;
          return RatingTagsSection(
            tags: c.tags.toList(),
            ratings: c.ratings.toList(),
            starFilter: c.selectedStar.value,
            onClearStar: c.clearFilter,
            title: 'الأكثر اختيارًا من قبل السائقين',
          );
        }),
        const SizedBox(height: 12),
        Text('تتحدّث التقييمات تلقائيًا بعد كل رحلة',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade500, fontSize: 11.5)),
      ],
    );
  }

  Widget _buildSummaryCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF00695C), Color(0xFF26A69A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
              color: _accent.withOpacity(0.25),
              blurRadius: 16,
              offset: const Offset(0, 6)),
        ],
      ),
      child: Column(
        children: [
          Text(_average.toStringAsFixed(1),
              style: const TextStyle(
                  fontSize: 46,
                  fontWeight: FontWeight.bold,
                  color: Colors.white)),
          const SizedBox(height: 6),
          _buildStars(_average, size: 26),
          const SizedBox(height: 10),
          Text('$_total تقييم من السائقين',
              style: const TextStyle(color: Colors.white70, fontSize: 13)),
        ],
      ),
    );
  }

  Widget _buildStars(double value, {double size = 18}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(5, (i) {
        final filled = value >= i + 1;
        final half = !filled && value > i && value < i + 1;
        return Icon(
          half ? Icons.star_half_rounded : Icons.star_rounded,
          size: size,
          color: (filled || half) ? Colors.amber.shade400 : Colors.white38,
        );
      }),
    );
  }

  Widget _buildBreakdownCard() {
    final maxCount = _breakdown.fold<int>(
        1,
        (m, r) => (r['count'] as num? ?? 0).toInt() > m
            ? (r['count'] as num).toInt()
            : m);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 10,
              offset: const Offset(0, 3)),
        ],
      ),
      child: Column(
        children: _breakdown.map((row) {
          final star = (row['star'] as num?)?.toInt() ?? 0;
          final label = row['label'] as String? ?? '';
          final count = (row['count'] as num?)?.toInt() ?? 0;
          return _buildStarRow(
              star, label, count, maxCount == 0 ? 0.0 : count / maxCount);
        }).toList(),
      ),
    );
  }

  // Tappable wrapper: tap a star row -> SharedRatingController.selectedStar -> comments list filters.
  Widget _buildStarRow(int star, String label, int count, double ratio) {
    final ctrl = SharedRatingController.to;
    return Obx(() {
      final selected = ctrl.selectedStar.value == star;
      return InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: count == 0 ? null : () => ctrl.toggleStar(star),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: selected
                ? _colorForStar(star).withOpacity(0.10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: selected ? _colorForStar(star) : Colors.transparent,
                width: 1.2),
          ),
          child: _starRowContent(star, label, count, ratio),
        ),
      );
    });
  }

  Widget _starRowContent(int star, String label, int count, double ratio) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Row(children: [
              Text('$star',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(width: 2),
              const Icon(Icons.star_rounded, size: 14, color: Colors.amber),
            ]),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 10,
                backgroundColor: Colors.grey.shade200,
                valueColor: AlwaysStoppedAnimation<Color>(_colorForStar(star)),
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 78,
            child: Text('$label ($count)',
                textAlign: TextAlign.left,
                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }

  Color _colorForStar(int star) {
    switch (star) {
      case 5:
        return Colors.green.shade600;
      case 4:
        return Colors.lightGreen.shade600;
      case 3:
        return Colors.amber.shade600;
      case 2:
        return Colors.deepOrange.shade400;
      default:
        return Colors.red.shade600;
    }
  }
}
