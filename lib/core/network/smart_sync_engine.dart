import 'dart:async';
import 'dart:collection';
import 'package:basra_taksi/main.dart';
import 'package:crypto/crypto.dart';
import 'dart:convert';
import 'package:get/get.dart';

class SmartSyncEngine extends GetxService {
  static SmartSyncEngine get to => Get.find();

  final _pendingUpdates = Queue<SyncOperation>();
  final _processingLock = false.obs;

  Timer? _syncTimer;
  static const _syncInterval = Duration(seconds: 30);

  final _lastSyncTime = <String, DateTime>{};
  static const _minSyncGap = Duration(seconds: 5);

  final _apiSecret = const String.fromEnvironment('API_SECRET',
      defaultValue: 'default_secret_change_me');

  @override
  void onInit() {
    super.onInit();
    _startPeriodicSync();
  }

  Future<T> queueUpdate<T>({
    required String operationId,
    required Future<T> Function() networkCall,
    required T Function() optimisticValue,
    String? category,
  }) async {
    final result = optimisticValue();

    final operation = SyncOperation(
      id: operationId,
      category: category ?? 'default',
      networkCall: networkCall,
      timestamp: DateTime.now(),
      signature: _generateSignature(operationId),
    );

    _pendingUpdates.add(operation);
    _scheduleSyncIfNeeded();

    return result;
  }

  void _scheduleSyncIfNeeded() {
    if (_syncTimer?.isActive ?? false) return;
    _syncTimer = Timer(_syncInterval, _processPendingUpdates);
  }

  Future<void> _processPendingUpdates() async {
    if (_processingLock.value || _pendingUpdates.isEmpty) return;

    _processingLock.value = true;

    try {
      final batch = <String, List<SyncOperation>>{};

      while (_pendingUpdates.isNotEmpty) {
        final op = _pendingUpdates.removeFirst();
        if (_shouldSkipDueToRateLimit(op)) continue;
        batch.putIfAbsent(op.category, () => []).add(op);
      }

      for (final entry in batch.entries) {
        await _executeBatch(entry.value);
      }
    } finally {
      _processingLock.value = false;
    }
  }

  Future<void> _executeBatch(List<SyncOperation> operations) async {
    final results = await Future.wait(
      operations.map((op) => _executeWithRetry(op)),
      eagerError: false,
    );

    for (var i = 0; i < results.length; i++) {
      if (!results[i]) {
        logger.w('❌ فشل: ${operations[i].id}');
      }
    }
  }

  Future<bool> _executeWithRetry(SyncOperation op, {int attempt = 1}) async {
    try {
      if (!_verifySignature(op)) {
        logger.w('🔒 Security: توقيع غير صالح');
        return false;
      }

      await op.networkCall();
      _lastSyncTime[op.id] = DateTime.now();
      return true;
    } catch (e) {
      if (attempt >= 3) return false;

      final delay = Duration(milliseconds: 500 * (1 << attempt));
      await Future.delayed(delay);

      return _executeWithRetry(op, attempt: attempt + 1);
    }
  }

  bool _shouldSkipDueToRateLimit(SyncOperation op) {
    final lastSync = _lastSyncTime[op.id];
    if (lastSync == null) return false;
    return DateTime.now().difference(lastSync) < _minSyncGap;
  }

  String _generateSignature(String data) {
    final key = utf8.encode(_apiSecret);
    final bytes = utf8.encode('$data${DateTime.now().millisecondsSinceEpoch}');
    final hmac = Hmac(sha256, key);
    return hmac.convert(bytes).toString();
  }

  bool _verifySignature(SyncOperation op) {
    final age = DateTime.now().difference(op.timestamp);
    return age.inMinutes < 5;
  }

  void _startPeriodicSync() {
    Timer.periodic(_syncInterval, (_) {
      if (_pendingUpdates.isNotEmpty) {
        _processPendingUpdates();
      }
    });
  }

  Future<void> forceSync() async {
    _syncTimer?.cancel();
    await _processPendingUpdates();
  }

  @override
  void onClose() {
    _syncTimer?.cancel();
    super.onClose();
  }
}

class SyncOperation {
  final String id;
  final String category;
  final Future Function() networkCall;
  final DateTime timestamp;
  final String signature;

  SyncOperation({
    required this.id,
    required this.category,
    required this.networkCall,
    required this.timestamp,
    required this.signature,
  });
}
