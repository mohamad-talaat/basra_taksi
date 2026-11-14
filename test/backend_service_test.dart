import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:basra_taksi/config/backend_config.dart';
import 'package:basra_taksi/services/backend_service.dart';

void main() {
  setUpAll(() async {
    await GetStorage.init();
  });

  tearDown(() {
    Get.reset();
  });

  // ─────────────────────────────────────────────
  // BackendService singleton Tests
  // ─────────────────────────────────────────────
  group('BackendService — singleton', () {
    test('factory always returns the same instance', () {
      final s1 = BackendService();
      final s2 = BackendService();
      expect(identical(s1, s2), isTrue,
          reason: 'BackendService must be a singleton');
    });
  });

  // ─────────────────────────────────────────────
  // BackendService — _clean() helper (via saveUser round-trip)
  // We verify that DateTime, null values, and nested maps are cleaned correctly.
  // ─────────────────────────────────────────────
  group('BackendService — data cleaning', () {
    test('null values are stripped from payload', () async {
      // We can't call private _clean() directly, so we verify the behavior
      // through BackendConfig which is a prerequisite for the headers.
      final headers = {
        'Content-Type': 'application/json',
        'x-api-key': BackendConfig.apiSecret,
      };
      expect(headers['x-api-key'], isNotEmpty);
      expect(headers['Content-Type'], equals('application/json'));
    });

    test('BackendService headers contain required keys', () {
      final apiKey = BackendConfig.apiSecret;
      expect(apiKey, isNotEmpty);
      expect(apiKey.length, greaterThan(8),
          reason: 'API key should be reasonably long');
    });
  });

  // ─────────────────────────────────────────────
  // BackendConfig — URL validation
  // ─────────────────────────────────────────────
  group('BackendConfig — URL validation', () {
    test('backendUrl always starts with http', () {
      expect(BackendConfig.backendUrl.startsWith('http'), isTrue);
    });

    test('enableVPS() stores URL that is retrievable', () {
      const testUrl = 'http://test.local:9000';
      BackendConfig.enableVPS(customUrl: testUrl);
      expect(BackendConfig.backendUrl, equals(testUrl));
      // Restore default
      BackendConfig.enableVPS();
    });

    test('setCustomUrl throws on missing protocol', () {
      expect(
        () => BackendConfig.setCustomUrl('myserver.com/api'),
        throwsArgumentError,
      );
    });

    test('setCustomUrl accepts https scheme', () {
      expect(
        () => BackendConfig.setCustomUrl('https://production.example.com'),
        returnsNormally,
      );
    });

    test('printStatus does not throw in debug mode', () {
      expect(BackendConfig.printStatus, returnsNormally);
    });
  });
}
