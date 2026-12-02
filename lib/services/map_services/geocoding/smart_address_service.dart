import 'dart:async';
import 'dart:convert';
import 'package:basra_taksi/services/map_services/geocoding/area_search_expander.dart';
import 'package:basra_taksi/services/map_services/geocoding/basra_bounds.dart';
import 'package:basra_taksi/services/map_services/geocoding/basra_gazetteer.dart';
import 'package:basra_taksi/utils/safe_log.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import '../map_singleton_service.dart';

class SmartAddressService {
  static bool _isPlusCode(String text) {
    return text.contains('+') &&
        text.contains(RegExp(r'[A-Z0-9]{4}\+[A-Z0-9]{2,}'));
  }

  static String _cleanAddress(String address) {
    if (address.isEmpty) return '';

    address = address
        .split(',')
        .where((part) => !_isPlusCode(part.trim()))
        .join('، ');

    address = address.replaceAll(RegExp(r'\d{6,}'), '');
    address =
        address.replaceAll(RegExp(r'[^\u0600-\u06FFa-zA-Z0-9\s،,\-]'), '');

    address = address.replaceAll(RegExp(r'\s+'), ' ').trim();
    address = address.replaceAll(RegExp(r'،\s*،'), '،');

    return address;
  }

  static Future<Map<String, dynamic>?> _findNearestPOI(
    LatLng location,
  ) async {
    try {
      final apiKey = MapTilerKeyManager.getCurrentKey();
      if (apiKey.isEmpty) return null;

      final url = Uri.parse(
        'https://api.maptiler.com/geocoding/${location.longitude},${location.latitude}.json'
        '?key=$apiKey&language=ar&limit=5&types=poi',
      );

      final response = await http.get(url).timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final data = json.decode(utf8.decode(response.bodyBytes));
        if (data['features'] != null && (data['features'] as List).isNotEmpty) {
          return data['features'][0];
        }
      }
    } catch (e) {
      logSwallowed('smart_address_service:50', e);
    }
    return null;
  }

  static Future<Map<String, dynamic>?> _reverseGeocode(
    LatLng location,
  ) async {
    try {
      final apiKey = MapTilerKeyManager.getCurrentKey();
      if (apiKey.isEmpty) return null;

      final url = Uri.parse(
        'https://api.maptiler.com/geocoding/${location.longitude},${location.latitude}.json'
        '?key=$apiKey&language=ar&limit=1',
      );

      final response = await http.get(url).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = json.decode(utf8.decode(response.bodyBytes));
        if (data['features'] != null && (data['features'] as List).isNotEmpty) {
          return data['features'][0];
        }
      }
    } catch (e) {
      logSwallowed('smart_address_service:74', e);
    }
    return null;
  }

  static String _buildSmartAddress(
    Map<String, dynamic>? geocodeData,
    Map<String, dynamic>? poiData,
  ) {
    List<String> parts = [];

    if (poiData != null) {
      final text = poiData['text'] as String?;
      final placeName = poiData['place_name'] as String?;

      if (text != null && text.isNotEmpty && !_isPlusCode(text)) {
        parts.add('بالقرب من $text');
      } else if (placeName != null) {
        final cleaned = _cleanAddress(placeName);
        if (cleaned.isNotEmpty) {
          final firstPart = cleaned.split('،').first.trim();
          if (firstPart.isNotEmpty) {
            parts.add('بالقرب من $firstPart');
          }
        }
      }
    }

    if (geocodeData != null) {
      final context = geocodeData['context'] as List?;
      final placeName = geocodeData['place_name'] as String?;
      final text = geocodeData['text'] as String?;

      if (context != null) {
        for (var item in context) {
          final id = item['id'] as String?;
          final itemText = item['text'] as String?;

          if (itemText != null && !_isPlusCode(itemText)) {
            if (id != null &&
                (id.contains('place') || id.contains('locality'))) {
              if (!parts.contains(itemText)) {
                parts.add(itemText);
              }
            }
          }
        }
      }

      if (text != null && text.isNotEmpty && !_isPlusCode(text)) {
        final cleaned = _cleanAddress(text);
        if (cleaned.isNotEmpty && !parts.any((p) => p.contains(cleaned))) {
          parts.insert(0, cleaned);
        }
      }

      if (parts.isEmpty && placeName != null) {
        final cleaned = _cleanAddress(placeName);
        if (cleaned.isNotEmpty) {
          parts.add(cleaned);
        }
      }
    }

    if (parts.isEmpty) {
      return 'موقع في البصرة';
    }

    String finalAddress = parts.take(3).join('، ');

    if (!finalAddress.contains('البصرة')) {
      finalAddress += '، البصرة';
    }

    return finalAddress;
  }

  static Future<String> getSmartAddress(LatLng location) async {
    try {
      final poi = await _findNearestPOI(location);

      final geocode = await _reverseGeocode(location);

      String smartAddress = _buildSmartAddress(geocode, poi);

      if (_isPlusCode(smartAddress)) {
        return 'موقع في البصرة';
      }

      return smartAddress;
    } catch (e) {
      return 'موقع في البصرة';
    }
  }

  // Areas/districts come from the bundled OpenStreetMap gazetteer (see BasraGazetteer):
  // real OSM coordinates, instant and offline.

  // يوحّد أشكال الألف/التاء المتقاربة عربياً عشان المقارنة تفهم أي طريقة كتابة
  static String _normalizeArabic(String s) => normalizeArabicText(s);

  static const LatLng _basraCenter = LatLng(30.5085, 47.7835);

  /// The user's position when it is inside Basra province, otherwise the city
  /// centre. Used only to rank / bias results.
  static LatLng _biasPoint(LatLng? near) {
    if (near == null) return _basraCenter;
    return BasraBounds.containsPoint(near) ? near : _basraCenter;
  }

  /// 0 = exact name, 1 = name starts with the query, 2 = a word starts with it,
  /// 3 = contains it, 4 = unrelated to the typed text.
  static int _matchTier(String query, String name) {
    String strip(String s) {
      final n = _normalizeArabic(s);
      return n.startsWith('ال') && n.length > 3 ? n.substring(2) : n;
    }

    final q = strip(query.replaceAll('البصرة', ''));
    final n = strip(name.split(' - ').last);
    if (q.isEmpty || n.isEmpty) return 4;
    if (n == q) return 0;
    if (n.startsWith(q)) return 1;
    if (n.split(' ').any((w) => strip(w).startsWith(q))) return 2;
    if (n.contains(q)) return 3;
    return 4;
  }

  /// Names that match the typed text are all equally relevant, so they are
  /// ordered purely by distance (nearest first); unrelated results go last.
  static List<SmartSearchResult> _rank(
      String query, List<SmartSearchResult> items, LatLng? near) {
    final bias = _biasPoint(near);
    const dist = Distance();
    final scored = items
        .where((r) => BasraBounds.containsPoint(r.location))
        .map((r) => (
              r: r,
              related: _matchTier(query, r.displayName) < 4,
              d: dist.as(LengthUnit.Meter, bias, r.location),
            ))
        .toList()
      ..sort((a, b) {
        if (a.related != b.related) return a.related ? -1 : 1;
        return a.d.compareTo(b.d);
      });
    return scored.map((e) => e.r).toList();
  }

  // بحث فوري محلي بالحرف: يرجع أي منطقة في قاعدة البصرة اسمها يحوي الجزء المكتوب
  // في أي موقع، اللي يمكّن اليوزر يشوف نتائج فوري من الحرف الأول.
  static List<SmartSearchResult> _localAreaSearch(String query) {
    final q = _normalizeArabic(query);
    if (q.isEmpty) return [];

    final found = BasraGazetteer.areas
        .where((area) => area.norm.contains(q))
        .map((area) => SmartSearchResult(
              location: area.location,
              displayName: area.name,
              fullAddress: '${area.name}، البصرة',
            ))
        .toList();
    return _rank(query, found, null);
  }

  static const int _maxResults = 14;
  static const double _nearRadiusM = 3000;
  // At most [_maxNear] rows above the divider (anchor included); the rest of
  // the [_maxResults] rows are kept for farther matches so a same-name district
  // in another town (e.g. "X - Zubair") is never squeezed out.
  static const int _maxNear = 10;
  static const int _maxCachedQueries = 40;
  static const Duration _cacheTtl = Duration(minutes: 10);
  static const List<String> _notAreaPrefixes = [
    'شارع',
    'ساحه',
    'طريق',
    'جسر',
    'شط',
  ];
  static final Map<String, ({DateTime at, List<SmartSearchResult> items})>
      _searchCache = {};

  static List<SmartSearchResult> _remember(
      String key, List<SmartSearchResult> list) {
    final out = list.take(_maxResults).toList();
    // Don't pin degraded (offline / failed) answers in the session cache.
    if (out.length >= 4) {
      _searchCache.remove(key);
      _searchCache[key] = (at: DateTime.now(), items: out);
      while (_searchCache.length > _maxCachedQueries) {
        _searchCache.remove(_searchCache.keys.first);
      }
    }
    return out;
  }

  static List<SmartSearchResult> _mergeUnique(List<SmartSearchResult> all) {
    final seen = <String>{};
    final out = <SmartSearchResult>[];
    for (final r in all) {
      if (!BasraBounds.containsPoint(r.location)) continue;
      final plain = _normalizeArabic(r.displayName.split(' - ').last);
      if (plain.isNotEmpty && seen.add(plain)) out.add(r);
    }
    return out;
  }

  static List<SmartSearchResult> _fromNearby(
          String area, List<NearbyPlace> places) =>
      places
          .map((p) => SmartSearchResult(
                location: p.location,
                displayName: '$area - ${p.name}',
                fullAddress: '${p.name}، $area، البصرة',
              ))
          .toList();

  /// The area the user is clearly asking about, found in the local gazetteer.
  static SmartSearchResult? _localAnchor(
      String query, List<SmartSearchResult> local, LatLng? near) {
    if (local.length == 1) return local.first;
    final q = _normalizeArabic(query);
    for (final r in local) {
      if (_normalizeArabic(r.displayName) == q) return r;
    }
    // Same district name in several towns ("X - Basra" / "X - Zubair"): the
    // one closest to the user wins.
    final same = local
        .where((r) => _normalizeArabic(r.displayName.split(' - ').first) == q)
        .toList();
    if (same.isEmpty) return null;
    final bias = _biasPoint(near);
    const dist = Distance();
    same.sort((a, b) => dist
        .as(LengthUnit.Meter, bias, a.location)
        .compareTo(dist.as(LengthUnit.Meter, bias, b.location)));
    return same.first;
  }

  /// Local anchor first, otherwise an API result that is exactly the typed
  /// area name (e.g. a neighbourhood missing from the gazetteer).
  static SmartSearchResult? _expansionAnchor(
      String query, List<SmartSearchResult> base, LatLng? near) {
    final local = _localAreaSearch(query);
    final fromLocal = _localAnchor(query, local, near);
    if (fromLocal != null) return fromLocal;
    if (local.isNotEmpty) return null;

    final q = _normalizeArabic(query.replaceAll('البصرة', ''));
    for (final r in base) {
      final n = _normalizeArabic(r.displayName);
      if (n != q || _notAreaPrefixes.any(n.startsWith)) continue;
      if (MapService.isLocationAllowed(r.location)) return r;
    }
    return null;
  }

  /// Keeps the matched area (always first in [merged]) on top, then everything
  /// within [_nearRadiusM] of it, then the farther matches (never dropped) with
  /// the first of them flagged so the list can draw a divider above it.
  static List<SmartSearchResult> _anchorFirstRank(
      String query, List<SmartSearchResult> merged, LatLng? near) {
    if (merged.length < 2) return merged;
    final anchor = merged.first;
    const dist = Distance();
    final close = <SmartSearchResult>[];
    final far = <SmartSearchResult>[];
    for (final r in merged.sublist(1)) {
      final inside = dist.as(LengthUnit.Meter, anchor.location, r.location) <=
          _nearRadiusM;
      (inside ? close : far).add(r);
    }
    return _compose(
        [anchor], _rank(query, close, near), _rank(query, far, near));
  }

  /// [head] + up to ([_maxNear] - head) near rows, then the farther rows
  /// (first one flagged) filling every remaining slot up to [_maxResults].
  static List<SmartSearchResult> _compose(
    List<SmartSearchResult> head,
    List<SmartSearchResult> close,
    List<SmartSearchResult> far,
  ) {
    final nearTake = close.length < _maxNear - head.length
        ? close.length
        : _maxNear - head.length;
    final room = _maxResults - head.length - nearTake;
    final farTake = far.length < room ? far.length : room;
    final flagFirst = head.isNotEmpty || nearTake > 0;
    final farRows = far.take(farTake).toList();
    return [
      ...head,
      ...close.take(nearTake),
      for (var i = 0; i < farRows.length; i++)
        (i == 0 && flagFirst) ? farRows[i].asFartherStart() : farRows[i],
    ];
  }

  /// Near / far split around [origin] (the user); without a usable origin the
  /// list is only trimmed.
  static List<SmartSearchResult> _splitByOrigin(
      List<SmartSearchResult> ranked, LatLng? origin) {
    if (origin == null) return ranked.take(_maxResults).toList();
    const dist = Distance();
    final close = <SmartSearchResult>[];
    final far = <SmartSearchResult>[];
    for (final r in ranked) {
      final inside =
          dist.as(LengthUnit.Meter, origin, r.location) <= _nearRadiusM;
      (inside ? close : far).add(r);
    }
    return _compose(const [], close, far);
  }

  /// Synchronous, offline-capable results shown while the network is still
  /// working: gazetteer areas plus any previously cached street list.
  static List<SmartSearchResult> instantSearch(String query, {LatLng? near}) {
    final q = query.trim();
    if (q.isEmpty) return [];
    if (!BasraGazetteer.isLoaded) unawaited(BasraGazetteer.ensureLoaded());
    final hit = _searchCache[_normalizeArabic(q)];
    if (hit != null && DateTime.now().difference(hit.at) < _cacheTtl) {
      return hit.items;
    }
    final local = _localAreaSearch(q);
    final anchor = q.length >= 2 ? _localAnchor(q, local, near) : null;
    final cached = anchor == null
        ? null
        : AreaSearchExpander.cachedSync(anchor.displayName,
            center: anchor.location);
    if (anchor == null || cached == null) {
      final inBasra = near != null && _biasPoint(near) == near;
      return _splitByOrigin(_rank(q, local, near), inBasra ? near : null);
    }
    return _anchorFirstRank(
            q,
            _mergeUnique(
                [anchor, ..._fromNearby(anchor.displayName, cached), ...local]),
            near)
        .take(_maxResults)
        .toList();
  }

  /// Area name -> 8-10 options: the area itself plus the streets, squares and
  /// landmarks around its centre. Other queries behave as before.
  static Future<List<SmartSearchResult>> smartSearch(String query,
      {LatLng? near}) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final key = _normalizeArabic(q);

    final hit = _searchCache[key];
    if (hit != null && DateTime.now().difference(hit.at) < _cacheTtl) {
      return hit.items;
    }

    final base = await _baseSearch(q, near);
    if (q.length < 2) {
      return _remember(key, base);
    }

    final anchor = _expansionAnchor(q, base, near);
    if (anchor == null) return _remember(key, base);

    final nearby = await AreaSearchExpander.expand(
      areaName: anchor.displayName,
      center: anchor.location,
    );
    if (nearby.isEmpty) return _remember(key, base);

    return _remember(
      key,
      _anchorFirstRank(
        q,
        _mergeUnique(
            [anchor, ..._fromNearby(anchor.displayName, nearby), ...base]),
        near,
      ),
    );
  }

  static Future<List<SmartSearchResult>> _baseSearch(
      String query, LatLng? near) async {
    if (query.trim().isEmpty) return [];
    await BasraGazetteer.ensureLoaded();

    // 1) بحث فوري محلي من أول حرف - من الداتا المتضمنة بدون نت
    final localResults = _localAreaSearch(query);

    // لو المستخدم لسه كاتب حرف واحد، النتائج المحلية كافية وأسرع من انتظار رد API
    if (query.trim().length < 2) {
      return localResults.take(10).toList();
    }

    List<SmartSearchResult> apiResults = [];
    try {
      final apiKey = MapTilerKeyManager.getCurrentKey();
      if (apiKey.isNotEmpty) {
        // حدود محافظة البصرة: توجّه البحث، وأي نتيجة خارجها تُرفض أدناه.
        const String basraBBox = BasraBounds.bboxLonLat;

        String searchQuery = query;
        if (!query.contains('البصرة')) {
          searchQuery = '$query البصرة';
        }

        final url = Uri.parse(
          'https://api.maptiler.com/geocoding/${Uri.encodeComponent(searchQuery)}.json'
          '?key=$apiKey'
          '&language=ar'
          '&limit=10'
          '&bbox=$basraBBox'
          '&country=iq'
          '&proximity=${_biasPoint(near).longitude},${_biasPoint(near).latitude}',
        );

        final response =
            await http.get(url).timeout(const Duration(seconds: 10));

        if (response.statusCode == 200) {
          final data = json.decode(utf8.decode(response.bodyBytes));
          final features = data['features'] as List?;

          if (features != null) {
            for (var feature in features) {
              try {
                final geometry = feature['geometry'];
                final coordinates = geometry['coordinates'] as List;
                final lat = coordinates[1].toDouble();
                final lon = coordinates[0].toDouble();
                if (!BasraBounds.contains(lat, lon)) continue;

                final placeName = feature['place_name'] as String?;
                final text = feature['text'] as String?;

                if (placeName != null && !_isPlusCode(placeName)) {
                  String cleanedAddress = _cleanAddress(placeName);
                  String displayName = text ?? cleanedAddress.split('،').first;

                  apiResults.add(SmartSearchResult(
                    location: LatLng(lat, lon),
                    displayName: displayName,
                    fullAddress:
                        cleanedAddress.isNotEmpty ? cleanedAddress : placeName,
                  ));
                }
              } catch (e) {
                continue;
              }
            }
          }
        }
      }
    } catch (e) {
      logSwallowed('smart_address_service:302', e);
    }

    // دمج: النتائج المحلية أولاً (معروفة مسبقًا ودقيقة)، ثم نتائج الAPI بدون تكرار
    final merged = <SmartSearchResult>[...localResults];
    for (final r in apiResults) {
      final exists = merged.any((m) =>
          _normalizeArabic(m.displayName) == _normalizeArabic(r.displayName));
      if (!exists) merged.add(r);
    }

    return _rank(query, merged, near).take(_maxResults).toList();
  }
}

class SmartSearchResult {
  final LatLng location;
  final String displayName;
  final String fullAddress;
  final bool startsFarther;

  SmartSearchResult({
    required this.location,
    required this.displayName,
    required this.fullAddress,
    this.startsFarther = false,
  });

  SmartSearchResult asFartherStart() => SmartSearchResult(
        location: location,
        displayName: displayName,
        fullAddress: fullAddress,
        startsFarther: true,
      );
}
