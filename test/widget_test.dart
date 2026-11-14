import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';

void main() {
  setUpAll(() async {
    await GetStorage.init();
  });

  // ─────────────────────────────────────────────
  // App Boot — GetStorage integrity
  // ─────────────────────────────────────────────
  group('GetStorage — app boot integrity', () {
    test('read missing key returns null', () {
      final box = GetStorage();
      final value = box.read<String>('non_existent_key_xyz');
      expect(value, isNull);
    });

    test('write and read string round-trip', () async {
      final box = GetStorage();
      await box.write('test_string', 'basra_taksi');
      expect(box.read<String>('test_string'), equals('basra_taksi'));
      await box.remove('test_string');
    });

    test('write and read bool round-trip', () async {
      final box = GetStorage();
      await box.write('test_bool', true);
      expect(box.read<bool>('test_bool'), isTrue);
      await box.write('test_bool', false);
      expect(box.read<bool>('test_bool'), isFalse);
      await box.remove('test_bool');
    });

    test('write and read int round-trip', () async {
      final box = GetStorage();
      await box.write('test_int', 42);
      expect(box.read<int>('test_int'), equals(42));
      await box.remove('test_int');
    });

    test('remove key clears value', () async {
      final box = GetStorage();
      await box.write('to_remove', 'value');
      await box.remove('to_remove');
      expect(box.read<String>('to_remove'), isNull);
    });

    test('backend_url survives write/read cycle', () async {
      final box = GetStorage();
      const testUrl = 'http://192.168.1.1:3000';
      await box.write('backend_url', testUrl);
      expect(box.read<String>('backend_url'), equals(testUrl));
      await box.remove('backend_url');
    });

    test('use_socket defaults to null before first set', () {
      final box = GetStorage();
      box.remove('use_socket_test_key');
      final value = box.read<bool>('use_socket_test_key') ?? true;
      expect(value, isTrue, reason: 'Default should fall back to true');
    });
  });
}
