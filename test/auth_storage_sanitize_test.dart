import 'package:basra_taksi/services/auth/auth_storage_helper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sanitizeForStorage keeps profile fields and nested containers intact', () {
    final out = AuthStorageHelper.sanitizeForStorage({
      'name': 'Ali',
      'phone': '07700000000',
      'profileImage': 'http://img',
      'isProfileComplete': true,
      'createdAt': DateTime.utc(2026, 1, 2),
      'additionalData': {'carImages': ['a', 'b'], 'nested': {'x': 1}},
    }) as Map;

    expect(out['name'], 'Ali');
    expect(out['phone'], '07700000000');
    expect(out['profileImage'], 'http://img');
    expect(out['isProfileComplete'], true);
    expect(out['createdAt'], '2026-01-02T00:00:00.000Z');
    expect((out['additionalData'] as Map)['carImages'], ['a', 'b']);
    expect(((out['additionalData'] as Map)['nested'] as Map)['x'], 1);
  });
}
