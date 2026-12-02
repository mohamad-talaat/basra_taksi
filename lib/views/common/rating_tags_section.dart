import 'package:flutter/material.dart';

import 'package:basra_taksi/core/theme/app_colors.dart';

/// Shared by the rider and driver rating screens.
/// Most-chosen tags as chips + comment list filtered by tag (local) and by stars (`starFilter`, owned by
/// SharedRatingController and set by tapping a star row on the screen).
class RatingTagsSection extends StatefulWidget {
  final List<Map<String, dynamic>> tags;
  final List<Map<String, dynamic>> ratings;
  final String title; // e.g. "الأكثر اختيارًا من قبل الركاب"
  final int? starFilter;
  final VoidCallback onClearStar;
  final bool
      showComments; // client request: comments list hidden for now (set true to bring it back)

  const RatingTagsSection({
    super.key,
    required this.tags,
    required this.ratings,
    required this.title,
    required this.starFilter,
    required this.onClearStar,
    this.showComments = false,
  });

  @override
  State<RatingTagsSection> createState() => _RatingTagsSectionState();
}

class _RatingTagsSectionState extends State<RatingTagsSection> {
  String? _tag;

  Color _tone(String? sentiment) {
    switch (sentiment) {
      case 'positive':
        return const Color(0xFF2E9E5B);
      case 'negative':
        return const Color(0xFFE0583A);
      default:
        return const Color(0xFFE0A21B);
    }
  }

  bool get _hasFilter => _tag != null || widget.starFilter != null;

  List<Map<String, dynamic>> get _filtered {
    final star = widget.starFilter;
    return widget.ratings.where((r) {
      final tags = List<String>.from((r['tags'] as List?) ?? const []);
      final text = (r['text'] ?? '').toString().trim();
      if (text.isEmpty && tags.isEmpty) return false;
      if (_tag != null && !tags.contains(_tag)) return false;
      if (star != null && (r['rating'] as num?)?.round() != star) return false;
      return true;
    }).toList();
  }

  void _clearAll() {
    setState(() => _tag = null);
    widget.onClearStar();
  }

  @override
  Widget build(BuildContext context) {
    final list =
        widget.showComments ? _filtered : const <Map<String, dynamic>>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.tags.isNotEmpty) ...[
          Text(widget.title,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: context.palette.textPrimary)),
          const SizedBox(height: 12),
          Wrap(
              spacing: 10,
              runSpacing: 10,
              children: widget.tags
                  .take(4)
                  .map(_tagChip)
                  .toList()), // max 4 tags (also guards against an older backend returning more)
          const SizedBox(height: 22),
        ],

        // comments header + active-filter chips
        if (widget.showComments) ...[
          Row(
            children: [
              Text('التعليقات (${list.length})',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: context.palette.textPrimary)),
              const Spacer(),
              if (_hasFilter)
                ActionChip(
                  avatar: const Icon(Icons.close_rounded, size: 16),
                  label: const Text('مسح الفلتر'),
                  labelStyle: const TextStyle(fontSize: 12),
                  backgroundColor: context.tintOf(Colors.red),
                  side: BorderSide(color: context.edgeOf(Colors.red)),
                  onPressed: _clearAll,
                ),
            ],
          ),
          if (_hasFilter) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, children: [
              if (widget.starFilter != null)
                _activeChip('${widget.starFilter} ★', widget.onClearStar),
              if (_tag != null)
                _activeChip(_tag!, () => setState(() => _tag = null)),
            ]),
          ],
          const SizedBox(height: 10),
          if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text('لا توجد تعليقات مطابقة',
                    style:
                        TextStyle(color: context.palette.textDisabled, fontSize: 13)),
              ),
            )
          else
            ...list.take(30).map(_commentTile),
        ],
      ],
    );
  }

  Widget _activeChip(String text, VoidCallback onRemove) => InputChip(
        label: Text(text, style: const TextStyle(fontSize: 12)),
        onDeleted: onRemove,
        deleteIconColor: context.palette.textSecondary,
        backgroundColor: context.tintOf(Colors.blue),
        side: BorderSide(color: Colors.blue.shade100),
      );

  Widget _tagChip(Map<String, dynamic> t) {
    final tag = (t['tag'] ?? '').toString();
    final count = (t['count'] as num?)?.toInt() ?? 0;
    final color = _tone(t['sentiment']?.toString());
    final selected = _tag == tag;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _tag = selected ? null : tag),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? color.withOpacity(0.14) : const Color.fromARGB(255, 214, 204, 4),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color, width: selected ? 2 : 1.3),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(tag,
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: context.palette.textPrimary)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(10)),
            child: Text('$count',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold)),
          ),
        ]),
      ),
    );
  }

  Widget _commentTile(Map<String, dynamic> r) {
    final stars = (r['rating'] as num?)?.round() ?? 0;
    final tags = List<String>.from((r['tags'] as List?) ?? const []);
    final text = (r['text'] ?? '').toString().trim();
    final d = DateTime.tryParse((r['createdAt'] ?? '').toString())?.toLocal();
    final tone =
        _tone(stars >= 4 ? 'positive' : (stars <= 2 ? 'negative' : 'neutral'));

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 8,
              offset: const Offset(0, 2))
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            ...List.generate(
                5,
                (i) => Icon(Icons.star_rounded,
                    size: 16,
                    color: i < stars
                        ? Colors.amber.shade500
                        : context.palette.border)),
            const Spacer(),
            if (d != null)
              Text('${d.day}/${d.month}/${d.year}',
                  style: TextStyle(fontSize: 11, color: context.palette.textDisabled)),
          ]),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: tags
                  .map((t) => Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(
                            color: tone.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(8)),
                        child: Text(t, style: const TextStyle(fontSize: 11.5)),
                      ))
                  .toList(),
            ),
          ],
          if (text.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(text, style: const TextStyle(fontSize: 13.5, height: 1.4)),
          ],
        ],
      ),
    );
  }
}
