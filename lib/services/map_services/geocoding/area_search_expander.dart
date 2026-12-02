import 'dart:async';
import 'dart:convert';

import 'package:basra_taksi/services/map_services/geocoding/basra_bounds.dart';
import 'package:basra_taksi/services/map_services/geocoding/basra_gazetteer.dart';
import 'package:basra_taksi/services/map_services/map_singleton_service.dart';
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

export 'package:basra_taksi/services/map_services/geocoding/basra_gazetteer.dart'
    show normalizeArabicText;

enum NearbyKind { square, street, landmark }

class NearbyPlace {
  const NearbyPlace(this.name, this.location, this.kind);
  final String name;
  final LatLng location;
  final NearbyKind kind;
}

/// Finds the streets, squares and landmarks around an area centre so typing
/// just an area name ("حي الحسين", "العشار") offers 8-10 tappable options.
///
/// Results come first from the bundled OSM gazetteer (instant, offline): the
/// places of the same district or within [_maxRadiusM] of its centre. Only
/// when it yields fewer than [_localEnough] places, three small MapTiler
/// requests run in parallel (streets inside a ~2.5 km
/// box, squares, nearest POIs) with short timeouts, all searched
/// geographically around the centre (bbox + proximity) and dropped when they
/// lie farther than [_maxRadiusM]: a same-name place in another town never
/// leaks in. The outcome is cached on disk for 14 days: street names do not
/// change, so repeat searches are instant and keep working without internet.
class AreaSearchExpander {
  AreaSearchExpander._();

  static const String _prefix = 'area_expand_v2:';
  static const String _indexKey = 'area_expand_v2_keys';
  // Caches written before districts were told apart by town (v1) are stale.
  static const List<String> _legacyIndexKeys = ['area_expand_v1_keys'];
  static const String _legacyPrefix = 'area_expand_v1:';
  static bool _legacyPurged = false;
  static const double _maxRadiusM = 3000;
  static const int _maxCachedAreas = 40;
  static const Duration _ttl = Duration(days: 14);
  static const Duration _timeout = Duration(seconds: 6);

  static const double _halfLon = 0.025;
  static const double _halfLat = 0.02;

  static const int _maxStreets = 5;
  static const int _maxSquares = 2;
  static const int _maxLandmarks = 3;
  static const int _maxNearby = 9;
  static const int _localEnough = 8;

  // Normalised keywords of places worth offering as a pickup/drop-off hint.
  static const List<String> _landmarkWords = [
    'مدرسه', 'مستشفي', 'جامع', 'مسجد', 'اسواق', 'سوق', 'مول', 'سنتر',
    'محطه', 'كليه', 'جامعه', 'فندق', 'مركز', 'مصرف', 'بنك', 'حديقه',
    'متنزه', 'ملعب', 'مجمع', 'مطار', 'جسر', //
  ];

  static final http.Client _client = http.Client();
  static final GetStorage _box = GetStorage();

  static String _cacheKey(String areaName) =>
      '$_prefix${normalizeArabicText(areaName)}';

  /// Synchronous read of a previously expanded area (disk cache only).
  static List<NearbyPlace>? cachedSync(String areaName, {LatLng? center}) {
    List<NearbyPlace> local = const [];
    if (center != null) {
      local = _fromGazetteer(areaName, center);
      if (local.length >= _localEnough) return local;
    }
    try {
      final raw = _box.read<dynamic>(_cacheKey(areaName));
      if (raw is! Map) return local.isEmpty ? null : local;
      final t = raw['t'];
      if (t is! int ||
          DateTime.now().millisecondsSinceEpoch - t > _ttl.inMilliseconds) {
        return local.isEmpty ? null : local;
      }
      final items = raw['i'];
      if (items is! List) return local.isEmpty ? null : local;
      final out = <NearbyPlace>[];
      for (final it in items) {
        if (it is! List || it.length < 4) continue;
        final loc =
            LatLng((it[1] as num).toDouble(), (it[2] as num).toDouble());
        if (!BasraBounds.containsPoint(loc)) continue;
        out.add(NearbyPlace(
          it[0].toString(),
          loc,
          NearbyKind.values[(it[3] as num).toInt().clamp(0, 2)],
        ));
      }
      if (out.length < local.length) return local;
      return out.isEmpty ? null : out;
    } catch (e) {
      logSwallowed('area_search_expander:cachedSync', e);
      return local.isEmpty ? null : local;
    }
  }

  static Future<List<NearbyPlace>> expand({
    required String areaName,
    required LatLng center,
  }) async {
    await BasraGazetteer.ensureLoaded();
    _purgeLegacy();
    final local = _fromGazetteer(areaName, center);
    if (local.length >= _localEnough) return local;

    final cached = cachedSync(areaName);
    if (cached != null) return cached.length > local.length ? cached : local;

    final key = MapTilerKeyManager.getCurrentKey();
    if (key.isEmpty) return local;

    final res = await Future.wait([
      _features(_forward('شارع', key, center, 10)),
      _features(_forward('ساحة', key, center, 5)),
      _features(_reverseNearbyPois(key, center)),
    ]);

    final seen = <String>{
      normalizeArabicText(areaName),
      normalizeArabicText(splitAreaName(areaName).base),
      ...local.map((p) => normalizeArabicText(p.name)),
    };
    final streets = _pick(res[0], NearbyKind.street, seen, center, _maxStreets);
    final squares = _pick(res[1], NearbyKind.square, seen, center, _maxSquares);
    final landmarks = _pickLandmarks(res[2], seen, center);

    final all = [...local, ...streets, ...squares, ...landmarks];
    if (all.isNotEmpty) _write(areaName, all);
    return all;
  }

  /// Streets, squares and landmarks around [center] from the OSM gazetteer.
  static List<NearbyPlace> _fromGazetteer(String areaName, LatLng center) {
    if (!BasraGazetteer.isLoaded) return const [];
    final seen = <String>{
      normalizeArabicText(areaName),
      normalizeArabicText(splitAreaName(areaName).base),
    };
    final streets = <NearbyPlace>[];
    final squares = <NearbyPlace>[];
    final major = <NearbyPlace>[];
    final minor = <NearbyPlace>[];
    for (final e in BasraGazetteer.around(center, district: areaName)) {
      if (!seen.add(e.norm)) continue;
      switch (e.kind) {
        case GazetteerKind.street:
          streets.add(NearbyPlace(e.name, e.location, NearbyKind.street));
        case GazetteerKind.square:
          squares.add(NearbyPlace(e.name, e.location, NearbyKind.square));
        case GazetteerKind.mosque || GazetteerKind.park:
          minor.add(NearbyPlace(e.name, e.location, NearbyKind.landmark));
        case GazetteerKind.area:
          break;
        default:
          major.add(NearbyPlace(e.name, e.location, NearbyKind.landmark));
      }
    }
    final landmarks = [...major, ...minor];
    final primary = [
      ...streets.take(_maxStreets),
      ...squares.take(_maxSquares),
      ...landmarks.take(_maxLandmarks),
    ];
    final rest = [
      ...streets.skip(_maxStreets),
      ...squares.skip(_maxSquares),
      ...landmarks.skip(_maxLandmarks),
    ]..sort((a, b) =>
        _dist(a.location, center).compareTo(_dist(b.location, center)));
    final room = (_maxNearby - primary.length).clamp(0, _maxNearby);
    return [...primary, ...rest.take(room)];
  }

  static Uri _forward(String term, String key, LatLng c, int limit) {
    final bbox = '${c.longitude - _halfLon},${c.latitude - _halfLat},'
        '${c.longitude + _halfLon},${c.latitude + _halfLat}';
    return Uri.parse(
      'https://api.maptiler.com/geocoding/${Uri.encodeComponent(term)}.json'
      '?key=$key&language=ar&limit=$limit&country=iq&bbox=$bbox'
      '&proximity=${c.longitude},${c.latitude}',
    );
  }

  static Uri _reverseNearbyPois(String key, LatLng c) => Uri.parse(
        'https://api.maptiler.com/geocoding/${c.longitude},${c.latitude}.json'
        '?key=$key&language=ar&limit=10&types=poi',
      );

  static Future<List<Map<String, dynamic>>> _features(Uri url) async {
    try {
      final res = await _client.get(url).timeout(_timeout);
      if (res.statusCode != 200) return const [];
      final data = json.decode(utf8.decode(res.bodyBytes));
      final f = data['features'];
      return f is List
          ? f.whereType<Map<String, dynamic>>().toList()
          : const [];
    } catch (e) {
      logSwallowed('area_search_expander:features', e);
      return const [];
    }
  }

  static NearbyPlace? _parse(Map<String, dynamic> f, NearbyKind kind) {
    final text = (f['text'] as String?)?.trim() ?? '';
    final center = f['center'];
    if (text.length < 3 || center is! List || center.length < 2) return null;
    if (RegExp(r'[A-Z0-9]{4}\+[A-Z0-9]{2,}').hasMatch(text)) return null;
    final name = text.replaceAll(RegExp(r'\s+\d{3,}$'), '');
    final generic = normalizeArabicText(name);
    if (generic == 'شارع' || generic == 'ساحه') return null;
    final loc =
        LatLng((center[1] as num).toDouble(), (center[0] as num).toDouble());
    if (!BasraBounds.containsPoint(loc)) return null;
    return NearbyPlace(name, loc, kind);
  }

  static double _dist(LatLng a, LatLng b) =>
      const Distance().as(LengthUnit.Meter, a, b);

  static List<NearbyPlace> _pick(
    List<Map<String, dynamic>> features,
    NearbyKind kind,
    Set<String> seen,
    LatLng center,
    int max,
  ) {
    final parsed = <NearbyPlace>[];
    for (final f in features) {
      final p = _parse(f, kind);
      if (p != null && _dist(p.location, center) <= _maxRadiusM) parsed.add(p);
    }
    parsed.sort((a, b) =>
        _dist(a.location, center).compareTo(_dist(b.location, center)));
    final out = <NearbyPlace>[];
    for (final p in parsed) {
      if (out.length >= max) break;
      if (seen.add(normalizeArabicText(p.name))) out.add(p);
    }
    return out;
  }

  static List<NearbyPlace> _pickLandmarks(
    List<Map<String, dynamic>> features,
    Set<String> seen,
    LatLng center,
  ) {
    final parsed = <NearbyPlace>[];
    for (final f in features) {
      final p = _parse(f, NearbyKind.landmark);
      if (p != null && _dist(p.location, center) <= _maxRadiusM) parsed.add(p);
    }
    bool isLandmark(NearbyPlace p) {
      final n = normalizeArabicText(p.name);
      return _landmarkWords.any(n.contains);
    }

    final preferred = parsed.where(isLandmark).toList();
    final pool = preferred.isNotEmpty ? preferred : parsed.take(2).toList();
    pool.sort((a, b) =>
        _dist(a.location, center).compareTo(_dist(b.location, center)));
    final out = <NearbyPlace>[];
    for (final p in pool) {
      if (out.length >= _maxLandmarks) break;
      if (seen.add(normalizeArabicText(p.name))) out.add(p);
    }
    return out;
  }

  /// Drops the stale v1 cache entries once per session.
  static void _purgeLegacy() {
    if (_legacyPurged) return;
    _legacyPurged = true;
    try {
      for (final indexKey in _legacyIndexKeys) {
        final keys = _box.read<List<dynamic>>(indexKey);
        if (keys != null) {
          for (final k in keys) {
            if (k.toString().startsWith(_legacyPrefix)) {
              _box.remove(k.toString());
            }
          }
        }
        _box.remove(indexKey);
      }
    } catch (e) {
      logSwallowed('area_search_expander:purgeLegacy', e);
    }
  }

  static void _write(String areaName, List<NearbyPlace> items) {
    try {
      final k = _cacheKey(areaName);
      _box.write(k, {
        't': DateTime.now().millisecondsSinceEpoch,
        'i': items
            .map((p) => [
                  p.name,
                  p.location.latitude,
                  p.location.longitude,
                  p.kind.index,
                ])
            .toList(),
      });
      final index = (_box.read<List<dynamic>>(_indexKey) ?? <dynamic>[])
          .map((e) => e.toString())
          .toList()
        ..remove(k)
        ..add(k);
      while (index.length > _maxCachedAreas) {
        _box.remove(index.removeAt(0));
      }
      _box.write(_indexKey, index);
    } catch (e) {
      logSwallowed('area_search_expander:write', e);
    }
  }
}
