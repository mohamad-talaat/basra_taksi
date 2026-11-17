import 'package:basra_taksi/utils/safe_log.dart';
import 'package:basra_taksi/utils/ui/unified_toast.dart';
import 'package:flutter/material.dart';
import 'package:basra_taksi/utils/ui/app_loading.dart';

mixin UIHelperMixin {
  void showSuccess(String message) {
    UnifiedToast.success(message);
  }

  void showError(String message) {
    UnifiedToast.error(message);
  }

  void showWarning(String message) {
    UnifiedToast.warning(message);
  }

  void showInfo(String message) {
    UnifiedToast.info(message);
  }

  Future<T?> withLoading<T>(
    Future<T> Function() action, {
    String? loadingMessage,
    String? successMessage,
    String? errorTitle,
    bool showSuccessToast = false,
  }) async {
    AppLoading.show(message: loadingMessage);
    try {
      final result = await action();
      AppLoading.dismiss();
      if (showSuccessToast && successMessage != null) {
        showSuccess(successMessage);
      }
      return result;
    } catch (e) {
      AppLoading.dismiss();
      showError(
        e.toString(),
      );
      return null;
    }
  }

  Future<bool> execute(
    Future<void> Function() action, {
    String? loadingMessage,
    String? successMessage,
    String? errorTitle,
  }) async {
    AppLoading.show(message: loadingMessage);
    try {
      await action();
      AppLoading.dismiss();
      if (successMessage != null) {
        showSuccess(successMessage);
      }
      return true;
    } catch (e) {
      AppLoading.dismiss();
      showError(
        e.toString(),
      );
      return false;
    }
  }

  Future<bool> confirm(
    String title,
    String message, {
    String confirmText = 'تأكيد',
    String cancelText = 'إلغاء',
    Color confirmColor = Colors.red,
  }) async {
    return await showDialog<bool>(
          context: _getContext(),
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(cancelText),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: ElevatedButton.styleFrom(backgroundColor: confirmColor),
                child: Text(confirmText),
              ),
            ],
          ),
        ) ??
        false;
  }

  BuildContext _getContext() {
    throw UnimplementedError('Override _getContext() in your controller');
  }
}

mixin CleanupMixin {
  final List<Function> _cleanupCallbacks = [];

  void registerCleanup(Function callback) {
    _cleanupCallbacks.add(callback);
  }

  void performCleanup() {
    for (var callback in _cleanupCallbacks) {
      try {
        callback();
      } catch (e) { logSwallowed('common_ui_mixin:113', e); }
    }
    _cleanupCallbacks.clear();
  }
}

mixin RetryMixin {
  Future<T?> retry<T>(
    Future<T> Function() action, {
    int maxAttempts = 3,
    Duration delayBetweenAttempts = const Duration(seconds: 1),
    bool Function(dynamic error)? shouldRetry,
  }) async {
    int attempts = 0;

    while (attempts < maxAttempts) {
      try {
        return await action();
      } catch (e) {
        attempts++;

        if (attempts >= maxAttempts) {
          rethrow;
        }

        if (shouldRetry != null && !shouldRetry(e)) {
          rethrow;
        }

        await Future.delayed(delayBetweenAttempts);
      }
    }

    return null;
  }

  Future<T?> retryWithBackoff<T>(
    Future<T> Function() action, {
    int maxAttempts = 3,
    Duration initialDelay = const Duration(milliseconds: 500),
  }) async {
    int attempts = 0;

    while (attempts < maxAttempts) {
      try {
        return await action();
      } catch (e) {
        attempts++;

        if (attempts >= maxAttempts) {
          rethrow;
        }

        final delay = initialDelay * (1 << attempts);
        await Future.delayed(delay);
      }
    }

    return null;
  }
}
