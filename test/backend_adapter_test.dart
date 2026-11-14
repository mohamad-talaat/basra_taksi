import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/services/backend_adapter.dart';

void main() {
  setUpAll(() async {
    await GetStorage.init();
  });

  tearDown(() {
    Get.reset();
  });

  // ─────────────────────────────────────────────
  // BackendConfig Tests
  // ─────────────────────────────────────────────
  group('BackendConfig', () {
    test('backendUrl returns non-empty string starting with http', () {
      final url = BackendConfig.backendUrl;
      expect(url, isNotEmpty);
      expect(url.startsWith('http'), isTrue);
    });

    test('apiSecret returns non-empty string', () {
      expect(BackendConfig.apiSecret, isNotEmpty);
    });

    test('isBackendEnabled is always true', () {
      expect(BackendConfig.isBackendEnabled, isTrue);
    });

    test('enableVPS with custom URL stores it', () {
      BackendConfig.enableVPS(customUrl: 'http://test-server.local:3000');
      expect(BackendConfig.backendUrl, equals('http://test-server.local:3000'));
      BackendConfig.enableVPS(); // restore
    });

    test('getStatus returns required keys', () {
      final status = BackendConfig.getStatus();
      expect(status.containsKey('backend_url'), isTrue);
      expect(status.containsKey('backend_enabled'), isTrue);
    });
  });

  // ─────────────────────────────────────────────
  // Timestamp Tests
  // ─────────────────────────────────────────────
  group('Timestamp', () {
    test('constructor stores seconds', () {
      final ts = Timestamp(1700000000);
      expect(ts.seconds, equals(1700000000));
    });

    test('fromDate round-trips correctly', () {
      final now = DateTime(2025, 6, 15, 10, 30);
      final ts = Timestamp.fromDate(now);
      expect(ts.toDate().year, equals(2025));
      expect(ts.toDate().month, equals(6));
      expect(ts.toDate().day, equals(15));
    });

    test('now() is close to current time', () {
      final before = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final ts = Timestamp.now();
      final after = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      expect(ts.seconds, greaterThanOrEqualTo(before));
      expect(ts.seconds, lessThanOrEqualTo(after));
    });

    test('tryParse handles ISO string', () {
      final ts = Timestamp.tryParse('2025-06-15T10:30:00.000');
      expect(ts, isNotNull);
      expect(ts!.toDate().year, equals(2025));
    });

    test('tryParse returns null for garbage', () {
      expect(Timestamp.tryParse('not-a-date'), isNull);
    });

    test('tryParse handles int', () {
      final ts = Timestamp.tryParse(1700000000);
      expect(ts, isNotNull);
      expect(ts!.seconds, equals(1700000000));
    });

    test('equality works', () {
      expect(Timestamp(1000), equals(Timestamp(1000)));
      expect(Timestamp(1000), isNot(equals(Timestamp(2000))));
    });

    test('compareTo sorts ascending', () {
      expect(Timestamp(1000).compareTo(Timestamp(2000)), isNegative);
      expect(Timestamp(2000).compareTo(Timestamp(1000)), isPositive);
      expect(Timestamp(1000).compareTo(Timestamp(1000)), isZero);
    });
  });

  // ─────────────────────────────────────────────
  // GeoPoint Tests
  // ─────────────────────────────────────────────
  group('GeoPoint', () {
    test('stores lat/lng', () {
      final p = GeoPoint(30.5, 47.8);
      expect(p.latitude, equals(30.5));
      expect(p.longitude, equals(47.8));
    });

    test('equality', () {
      expect(GeoPoint(30.5, 47.8), equals(  GeoPoint(30.5, 47.8)));
      expect(GeoPoint(30.5, 47.8), isNot(equals(  GeoPoint(31.0, 47.0))));
    });
  });

  // ─────────────────────────────────────────────
  // FieldValue Tests
  // ─────────────────────────────────────────────
  group('FieldValue', () {
    test('serverTimestamp value is non-null', () {
      expect(FieldValue.serverTimestamp().value, isNotNull);
    });

    test('delete returns DELETE_FIELD', () {
      expect(FieldValue.delete().value, equals('DELETE_FIELD'));
    });

    test('increment stores value', () {
      expect(FieldValue.increment(5).value, isNotNull);
    });

    test('arrayUnion stores values', () {
      expect(FieldValue.arrayUnion([1, 2, 3]).value, isNotNull);
    });
  });

  // ─────────────────────────────────────────────
  // SetOptions Tests
  // ─────────────────────────────────────────────
  group('SetOptions', () {
    test('merge() sets shouldMerge = true', () {
      expect(SetOptions.merge().shouldMerge, isTrue);
    });
  });
}
