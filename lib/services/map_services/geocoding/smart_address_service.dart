import 'dart:convert';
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
    } catch (e) { logSwallowed('smart_address_service:50', e); }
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
    } catch (e) { logSwallowed('smart_address_service:74', e); }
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

  // قاعدة محلية بأهم مناطق/أحياء محافظة البصرة للبحث الفوري من الحرف الأول (من الذاكرة، بدون نت).
  // المواقع تقريبية لمركز المنطقة فقط (لتوسيط الخريطة)، والمستخدم يضبط الموقع
  // الدقيق بعد ذلك عبر تحريك الدبوس على الخريطة (نفس السلوك الموجود للعناوين المرتجعة من API).
  static const List<Map<String, dynamic>> _basraAreas = [
    {'name': 'العشار', 'lat': 30.5200, 'lon': 47.8100},
    {'name': 'المعقل', 'lat': 30.5450, 'lon': 47.8250},
    {'name': 'الجمهورية', 'lat': 30.5300, 'lon': 47.7700},
    {'name': 'الأصدقاء', 'lat': 30.5230, 'lon': 47.7750},
    {'name': 'الجزائر', 'lat': 30.5000, 'lon': 47.7600},
    {'name': 'الخليج العربي', 'lat': 30.5000, 'lon': 47.7900},
    {'name': 'البصرة القديمة', 'lat': 30.4950, 'lon': 47.8050},
    {'name': 'البصرة الجديدة', 'lat': 30.4800, 'lon': 47.7950},
    {'name': 'حي الجامعة', 'lat': 30.5085, 'lon': 47.7450},
    {'name': 'المهندسين', 'lat': 30.5000, 'lon': 47.7500},
    {'name': 'القبلة', 'lat': 30.4900, 'lon': 47.7550},
    {'name': 'الأمن الداخلي', 'lat': 30.5050, 'lon': 47.7600},
    {'name': 'التاميم', 'lat': 30.5150, 'lon': 47.7300},
    {'name': 'الزبير', 'lat': 30.3950, 'lon': 47.7150},
    {'name': 'أبو الخصيب', 'lat': 30.4300, 'lon': 47.9950},
    {'name': 'القرنة', 'lat': 31.0000, 'lon': 47.4300},
    {'name': 'الفاو', 'lat': 29.9800, 'lon': 48.4800},
    {'name': 'الهارثة', 'lat': 30.6300, 'lon': 47.6800},
    {'name': 'كرمة علي', 'lat': 30.5850, 'lon': 47.7100},
    {'name': 'الشعيبة', 'lat': 30.4000, 'lon': 47.6500},
    {'name': 'أم قصر', 'lat': 29.9500, 'lon': 48.0500},
    {'name': 'خور الزبير', 'lat': 29.9000, 'lon': 47.9500},
    {'name': 'حي الاندلس', 'lat': 30.4950, 'lon': 47.7350},
    {'name': 'الطويسة', 'lat': 30.5350, 'lon': 47.8100},
    {'name': 'حي الحسين', 'lat': 30.5100, 'lon': 47.7550},
    {'name': 'الميناء', 'lat': 30.5500, 'lon': 47.8200},
    {'name': 'السيف', 'lat': 30.4700, 'lon': 47.8300},
    {'name': 'التونيسية', 'lat': 30.4600, 'lon': 47.7800},
    {'name': 'حي الزيتون', 'lat': 30.4650, 'lon': 47.7500},
    {'name': 'الرباط', 'lat': 30.5400, 'lon': 47.8300},
  ];

  // يوحّد أشكال الألف/التاء المتقاربة عربياً عشان المقارنة تفهم أي طريقة كتابة
  static String _normalizeArabic(String s) {
    return s
        .replaceAll(RegExp(r'[\u0623\u0625\u0622]'), '\u0627')
        .replaceAll('\u0649', '\u064a')
        .replaceAll('\u0629', '\u0647')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
  }

  // بحث فوري محلي بالحرف: يرجع أي منطقة في قاعدة البصرة اسمها يحوي الجزء المكتوب
  // في أي موقع، اللي يمكّن اليوزر يشوف نتائج فوري من الحرف الأول.
  static List<SmartSearchResult> _localAreaSearch(String query) {
    final q = _normalizeArabic(query);
    if (q.isEmpty) return [];

    return _basraAreas
        .where((area) => _normalizeArabic(area['name'] as String).contains(q))
        .map((area) => SmartSearchResult(
              location: LatLng(area['lat'] as double, area['lon'] as double),
              displayName: area['name'] as String,
              fullAddress: '${area['name']}، البصرة',
            ))
        .toList();
  }

  static Future<List<SmartSearchResult>> smartSearch(String query) async {
    if (query.trim().isEmpty) return [];

    // 1) بحث فوري محلي من أول حرف - مضمون داخل البصرة، من الداتا مباشرة وبدون نت
    final localResults = _localAreaSearch(query);

    // لو المستخدم لسه كاتب حرف واحد، النتائج المحلية كافية وأسرع من انتظار رد API
    if (query.trim().length < 2) {
      return localResults.take(10).toList();
    }

    List<SmartSearchResult> apiResults = [];
    try {
      final apiKey = MapTilerKeyManager.getCurrentKey();
      if (apiKey.isNotEmpty) {
        // حدود محافظة البصرة الفعلية تقريبياً - تستعمل لتوجيه البحث فقط، مش لرفض النتائج.
        const String basraBBox = "46.5,29.03,48.60,31.05";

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
          '&proximity=47.7835,30.5085',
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

                final placeName = feature['place_name'] as String?;
                final text = feature['text'] as String?;

                if (placeName != null && !_isPlusCode(placeName)) {
                  String cleanedAddress = _cleanAddress(placeName);
                  String displayName =
                      text ?? cleanedAddress.split('،').first;

                  apiResults.add(SmartSearchResult(
                    location: LatLng(lat, lon),
                    displayName: displayName,
                    fullAddress: cleanedAddress.isNotEmpty
                        ? cleanedAddress
                        : placeName,
                  ));
                }
              } catch (e) {
                continue;
              }
            }
          }
        }
      }
    } catch (e) { logSwallowed('smart_address_service:302', e); }

    // دمج: النتائج المحلية أولاً (معروفة مسبقًا ودقيقة)، ثم نتائج الAPI بدون تكرار
    final merged = <SmartSearchResult>[...localResults];
    for (final r in apiResults) {
      final exists =
          merged.any((m) => _normalizeArabic(m.displayName) == _normalizeArabic(r.displayName));
      if (!exists) merged.add(r);
    }

    return merged.take(10).toList();
  }
}

class SmartSearchResult {
  final LatLng location;
  final String displayName;
  final String fullAddress;

  SmartSearchResult({
    required this.location,
    required this.displayName,
    required this.fullAddress,
  });
}
