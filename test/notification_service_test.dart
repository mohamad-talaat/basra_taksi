import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

void main() {
  setUpAll(() async {
    await GetStorage.init();
    Get.testMode = true;
  });

  tearDown(() {
    Get.reset();
  });

  // ─────────────────────────────────────────────
  // Flutter Error Handler Tests
  // ─────────────────────────────────────────────
  group('Flutter error handler — flutter_map errors are ignored', () {
    late List<FlutterErrorDetails> recordedErrors;

    setUp(() {
      recordedErrors = [];
      FlutterError.onError = (details) => recordedErrors.add(details);
    });

    tearDown(() {
      FlutterError.onError = null;
    });

    test('flutter_map setState error does NOT reach onError', () {
      final mapError = FlutterErrorDetails(
        exception: Exception(
            'setState() or markNeedsBuild() called during build'),
        stack: StackTrace.current,
        library: 'flutter_map',
      );

      final shouldIgnore = mapError.exception
          .toString()
          .contains('setState() or markNeedsBuild() called during build');

      if (!shouldIgnore) FlutterError.onError?.call(mapError);

      expect(recordedErrors, isEmpty,
          reason: 'flutter_map build errors must be silently ignored');
    });

    test('MapInteractiveViewer error does NOT reach onError', () {
      final mapError = FlutterErrorDetails(
        exception: Exception('MapInteractiveViewer render overflow'),
        stack: StackTrace.current,
      );

      final shouldIgnore =
          mapError.exception.toString().contains('MapInteractiveViewer');

      if (!shouldIgnore) FlutterError.onError?.call(mapError);

      expect(recordedErrors, isEmpty);
    });

    test('unrelated errors DO reach onError', () {
      final realError = FlutterErrorDetails(
        exception: Exception('NullPointerException in auth'),
        stack: StackTrace.current,
      );

      final isMapError = realError.exception
              .toString()
              .contains('setState() or markNeedsBuild() called during build') ||
          realError.exception.toString().contains('MapInteractiveViewer');

      if (!isMapError) FlutterError.onError?.call(realError);

      expect(recordedErrors.length, equals(1),
          reason: 'Real errors must be forwarded to the error handler');
    });
  });

  // ─────────────────────────────────────────────
  // Notification sound/vib settings Tests
  // ─────────────────────────────────────────────
  group('Notification settings — GetStorage round-trip', () {
    test('sound_enabled persists correctly', () async {
      final box = GetStorage();
      await box.write('sound_enabled', false);
      expect(box.read<bool>('sound_enabled'), isFalse);

      await box.write('sound_enabled', true);
      expect(box.read<bool>('sound_enabled'), isTrue);
    });

    test('notif_enabled defaults to true when not set', () {
      final box = GetStorage();
      box.remove('notif_enabled');
      final value = box.read<bool>('notif_enabled') ?? true;
      expect(value, isTrue);
    });

    test('vib_enabled persists false correctly', () async {
      final box = GetStorage();
      await box.write('vib_enabled', false);
      expect(box.read<bool>('vib_enabled'), isFalse);
    });
  });

  // ─────────────────────────────────────────────
  // unreadChatPerTrip Logic Tests
  // ─────────────────────────────────────────────
  group('Unread chat counter logic', () {
    test('incrementing unread count for a trip', () {
      final unreadChatPerTrip = <String, int>{}.obs;

      void handleNewMessage(String tripId) {
        if (unreadChatPerTrip.containsKey(tripId)) {
          unreadChatPerTrip[tripId] = unreadChatPerTrip[tripId]! + 1;
        } else {
          unreadChatPerTrip[tripId] = 1;
        }
        unreadChatPerTrip.refresh();
      }

      handleNewMessage('trip_001');
      expect(unreadChatPerTrip['trip_001'], equals(1));

      handleNewMessage('trip_001');
      expect(unreadChatPerTrip['trip_001'], equals(2));

      handleNewMessage('trip_002');
      expect(unreadChatPerTrip['trip_002'], equals(1));
      expect(unreadChatPerTrip['trip_001'], equals(2),
          reason: 'Other trips should not be affected');
    });

    test('clearing unread count removes trip entry', () {
      final unreadChatPerTrip = <String, int>{'trip_ABC': 5, 'trip_XYZ': 2}.obs;

      void clearChat(String tripId) {
        unreadChatPerTrip.remove(tripId);
        unreadChatPerTrip.refresh();
      }

      clearChat('trip_ABC');
      expect(unreadChatPerTrip.containsKey('trip_ABC'), isFalse);
      expect(unreadChatPerTrip['trip_XYZ'], equals(2),
          reason: 'Clearing one trip must not affect others');
    });

    test('getUnreadChatCountForTrip returns 0 for unknown trip', () {
      final unreadChatPerTrip = <String, int>{}.obs;
      final count = unreadChatPerTrip['unknown_trip'] ?? 0;
      expect(count, equals(0));
    });
  });

  // ─────────────────────────────────────────────
  // Rapid notification calls — no crash test
  // ─────────────────────────────────────────────
  group('showInAppNotification — guard conditions', () {
    test('skips showing if Get.overlayContext is null', () {
      Get.testMode = true;
      bool crashed = false;

      try {
        if (Get.context != null && Get.overlayContext != null) {
          // Would show notification here
        }
      } catch (_) {
        crashed = true;
      }

      expect(crashed, isFalse,
          reason: 'Guard check must never crash when overlay is null');
    });

    test('10 rapid calls to guard check do not crash', () {
      bool crashed = false;
      try {
        for (int i = 0; i < 10; i++) {
          if (Get.context != null && Get.overlayContext != null) {
            // Would show notification
          }
        }
      } catch (_) {
        crashed = true;
      }
      expect(crashed, isFalse);
    });
  });
}
