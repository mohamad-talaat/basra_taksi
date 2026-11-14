import 'package:basra_taksi/mixins/common_ui_mixin.dart';

mixin ErrorHandlingMixin {
  UIHelperMixin get uiHelpers => this as UIHelperMixin;

  void showError(String message) {
    uiHelpers.showError(message);
  }

  void showSuccess(String message) {
    uiHelpers.showSuccess(message);
  }

  void showWarning(String message) {
    uiHelpers.showWarning(message);
  }

  void showInfo(String message) {
    uiHelpers.showInfo(message);
  }

  void handleCommonError(dynamic error, {String? customMessage}) {
    final message = customMessage ?? 'حدث خطأ غير متوقع';
    showError(message);
  }
}
