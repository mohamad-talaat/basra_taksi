import 'dart:async';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/services/backend_adapter.dart';

class TripStreamManager {
  final BackendAdapter backendAdapter = BackendAdapter.instance;
  final Map<String, StreamSubscription> _subscriptions = {};

  void listen(
    String key,
    Query query,
    Function(QuerySnapshot) onData, {
    Function(dynamic)? onError,
  }) {
    if (_subscriptions.containsKey(key)) {
      logger.w('⚠️ Stream موجود بالفعل: $key - تم إلغاف السابق');
      cancel(key);
    }

    logger.w('🎶 بدء stream: $key');
    _subscriptions[key] = query.snapshots().listen(
          onData,
          onError: onError ??
              (error) {
                logger.w('❌ Stream error [$key]: $error');
              },
          cancelOnError: false,
        );
  }

  void listenToStream<T>(
    String key,
    Stream<T> stream,
    Function(T) onData, {
    Function(dynamic)? onError,
  }) {
    if (_subscriptions.containsKey(key)) {
      logger.w('⚠️ Stream موجود بالفعل: $key - تم إلغاء السابق');
      cancel(key);
    }

    logger.w('🎶 بدء generic stream: $key');
    _subscriptions[key] = stream.listen(
      onData,
      onError: onError ??
          (error) {
            logger.w('❌ Stream error [$key]: $error');
          },
      cancelOnError: false,
    );
  }

  void listenToDocument(
    String key,
    String collection,
    String docId,
    Function(DocumentSnapshot) onData, {
    Function(dynamic)? onError,
  }) {
    if (_subscriptions.containsKey(key)) {
      logger.w('⚠️ Document stream موجود: $key - تم إلغاء السابق');
      cancel(key);
    }

    logger.w('📄 بدء document stream: $key ($collection/$docId)');
    _subscriptions[key] =
        backendAdapter.collection(collection).doc(docId).snapshots().listen(
              onData,
              onError: onError ??
                  (error) {
                    logger.w('❌ Document stream error [$key]: $error');
                  },
              cancelOnError: false,
            );
  }

  void cancel(String key) {
    if (_subscriptions.containsKey(key)) {
      _subscriptions[key]?.cancel();
      _subscriptions.remove(key);
      logger.w('🛑 تم إلغاء stream: $key');
    }
  }

  void cancelAll() {
    final count = _subscriptions.length;
    if (count > 0) {
      logger.w('🧹 إلغاء $count stream(s)...');
    }

    for (var sub in _subscriptions.values) {
      sub.cancel();
    }
    _subscriptions.clear();

    if (count > 0) {
      logger.w('✅ تم إلغاء جميع الـ streams');
    }
  }

  bool isListening(String key) => _subscriptions.containsKey(key);

  int get activeStreamsCount => _subscriptions.length;

  List<String> get activeStreams => _subscriptions.keys.toList();

  void cleanupStaleStreams() {
    if (_subscriptions.isEmpty) return;

    final keysToRemove = <String>[];
    _subscriptions.forEach((key, sub) {
      if (sub.isPaused) {
        keysToRemove.add(key);
      }
    });

    for (var key in keysToRemove) {
      cancel(key);
    }

    if (keysToRemove.isNotEmpty) {
      logger.w('🧹 تم تنظيف ${keysToRemove.length} stream غير مستخدم');
    }
  }
}
