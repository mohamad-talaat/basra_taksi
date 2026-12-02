import 'dart:async';
import 'dart:convert';

import 'package:basra_taksi/services/map_services/geocoding/basra_bounds.dart';
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:latlong2/latlong.dart';

/// Arabic text normaliser shared by the search code (alef/yaa/taa-marbuta
/// variants folded, whitespace collapsed, lower-cased).
String normalizeArabicText(String s) {
  return s
      .replaceAll(RegExp(r'[\u0623\u0625\u0622]'), '\u0627')
      .replaceAll('\u0649', '\u064a')
      .replaceAll('\u0629', '\u0647')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();
}

/// Localities appended to areas that share a name far apart, e.g.
/// "الجمهورية - البصرة" and "الجمهورية - الزبير".
const List<String> kAreaCityTags = ['البصرة', 'الزبير', 'أبو الخصيب'];

/// Splits "الجمهورية - الزبير" into its name and locality tag.
({String base, String? city}) splitAreaName(String name) {
  for (final city in kAreaCityTags) {
    final suffix = ' - $city';
    if (name.endsWith(suffix)) {
      return (
        base: name.substring(0, name.length - suffix.length),
        city: city,
      );
    }
  }
  return (base: name, city: null);
}

enum GazetteerKind {
  area,
  street,
  square,
  bridge,
  hospital,
  education,
  market,
  park,
  mosque,
  landmark,
}

class GazetteerEntry {
  GazetteerEntry(this.name, this.district, this.kind, this.location)
      : norm = normalizeArabicText(name);
  final String name;
  final String? district;
  final GazetteerKind kind;
  final LatLng location;
  final String norm;
}

/// Basra places (districts, streets, squares, hospitals, ...) bundled from
/// OpenStreetMap by `scripts/build_basra_gazetteer.mjs` and enriched by
/// `scripts/enrich_basra_places.mjs`. Works offline.
class BasraGazetteer {
  BasraGazetteer._();

  static const String _asset = 'assets/data/basra_places.json';
  static List<GazetteerEntry> _all = const [];
  static List<GazetteerEntry> _areas = const [];
  static List<GazetteerEntry> _places = const [];
  static Future<void>? _loading;

  static bool get isLoaded => _all.isNotEmpty;
  static List<GazetteerEntry> get areas => _areas;

  static Future<void> ensureLoaded() => _loading ??= _load();

  static Future<void> _load() async {
    try {
      final data = json.decode(await rootBundle.loadString(_asset))
          as Map<String, dynamic>;
      final all = <GazetteerEntry>[];
      for (final it in (data['items'] as List).whereType<Map>()) {
        final kind = GazetteerKind.values.asNameMap()[it['k']];
        if (kind == null) continue;
        final loc = LatLng(
            (it['lat'] as num).toDouble(), (it['lng'] as num).toDouble());
        if (!BasraBounds.containsPoint(loc)) continue;
        all.add(
            GazetteerEntry(it['n'] as String, it['d'] as String?, kind, loc));
      }
      _all = all;
      _areas = all.where((e) => e.kind == GazetteerKind.area).toList();
      _places = all.where((e) => e.kind != GazetteerKind.area).toList();
    } catch (e) {
      logSwallowed('basra_gazetteer:load', e);
      _loading = null;
    }
  }

  static final String _cityWord = normalizeArabicText('البصرة');

  /// Entries of [src] that contain every typed word ("البصرة" is noise).
  static List<GazetteerEntry> _matching(
      Iterable<GazetteerEntry> src, String query) {
    final q = normalizeArabicText(query);
    if (q.isEmpty) return const [];
    final tokens = q
        .split(' ')
        .where((t) => t.isNotEmpty && t != '-' && t != _cityWord)
        .toList();
    if (tokens.isEmpty) return src.where((e) => e.norm.contains(q)).toList();
    return src.where((e) => tokens.every(e.norm.contains)).toList();
  }

  /// Areas / districts whose name contains the typed text.
  static List<GazetteerEntry> areasMatching(String query) =>
      _matching(_areas, query);

  /// Streets, squares, landmarks... whose name contains the typed text.
  static List<GazetteerEntry> placesMatching(String query) =>
      _matching(_places, query);

  /// Non-area places of [district] or within [radiusM] of [center],
  /// nearest first.
  static List<GazetteerEntry> around(
    LatLng center, {
    String? district,
    double radiusM = 3000,
  }) {
    const dist = Distance();
    final d = district == null ? null : normalizeArabicText(district);
    final scored = <(GazetteerEntry, double)>[];
    for (final e in _all) {
      if (e.kind == GazetteerKind.area) continue;
      final m = dist.as(LengthUnit.Meter, center, e.location);
      final sameDistrict = d != null &&
          e.district != null &&
          normalizeArabicText(e.district!) == d &&
          m <= radiusM * 2;
      if (m <= radiusM || sameDistrict) scored.add((e, m));
    }
    scored.sort((a, b) => a.$2.compareTo(b.$2));
    return scored.map((s) => s.$1).toList();
  }
}
