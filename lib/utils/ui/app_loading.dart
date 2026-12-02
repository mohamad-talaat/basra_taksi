import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/core/theme/app_colors.dart';

class AppLoading {
  AppLoading._();

  static OverlayEntry? _overlayEntry;
  static bool _isShowing = false;

  static void show({String? message}) {
    if (_isShowing) return;

    _isShowing = true;
    Get.dialog(
      PopScope(
        canPop: false,
        child: Center(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  if (message != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      message,
                      style: const TextStyle(fontSize: 16),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
      barrierDismissible: false,
    );
  }

  static void dismiss() {
    if (_isShowing) {
      _isShowing = false;
      Get.back();
    }
  }

  static void showOverlay(BuildContext context, {String? message}) {
    if (_overlayEntry != null) return;

    _overlayEntry = OverlayEntry(
      builder: (context) => Material(
        color: context.palette.textSecondary,
        child: Center(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  if (message != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      message,
                      style: const TextStyle(fontSize: 16),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );

    Overlay.of(context).insert(_overlayEntry!);
  }

  static void dismissOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  static Widget widget({
    String? message,
    double size = 40,
    Color? color,
  }) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: CircularProgressIndicator(
              valueColor:
                  color != null ? AlwaysStoppedAnimation<Color>(color) : null,
            ),
          ),
          if (message != null) ...[
            const SizedBox(height: 16),
            Text(
              message,
              style: TextStyle(fontSize: 14, color: color),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  static Widget listPlaceholder({int itemCount = 5}) {
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: itemCount,
      separatorBuilder: (_, __) => const Divider(),
      itemBuilder: (context, index) => const ListTile(
        leading: CircleAvatar(child: Icon(Icons.hourglass_empty)),
        title: Text('جاري التحميل...'),
        subtitle: Text('يرجى الانتظار'),
      ),
    );
  }

  static Future<T?> withLoading<T>(
    Future<T> Function() future, {
    String? message,
  }) async {
    show(message: message);
    try {
      return await future();
    } finally {
      dismiss();
    }
  }

  static Future<void> execute(
    Future<void> Function() action, {
    String? loadingMessage,
    String? successMessage,
    String? errorTitle = 'خطأ',
  }) async {
    show(message: loadingMessage);
    try {
      await action();
      dismiss();
      if (successMessage != null) {
        Get.snackbar(
          'نجح',
          successMessage,
          backgroundColor: Colors.green,
          colorText: Colors.white,
          icon: const Icon(Icons.check_circle, color: Colors.white),
        );
      }
    } catch (e) {
      dismiss();
      Get.snackbar(
        errorTitle!,
        e.toString(),
        backgroundColor: Colors.red,
        colorText: Colors.white,
        icon: const Icon(Icons.error, color: Colors.white),
      );
    }
  }
}

class LoadingWidget extends StatelessWidget {
  final bool isLoading;
  final Widget child;
  final String? loadingMessage;
  final Widget? loadingWidget;

  const LoadingWidget({
    super.key,
    required this.isLoading,
    required this.child,
    this.loadingMessage,
    this.loadingWidget,
  });

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return loadingWidget ?? AppLoading.widget(message: loadingMessage);
    }
    return child;
  }
}
