import 'package:basra_taksi/core/theme/app_colors.dart';
import 'package:flutter/material.dart';

class PinColors {
  static const String pickup = 'pickup';
  static const String destination = 'destination';
  static const String additionalStop = 'additional_stop';

  static Color getColorForStep(String step) {
    switch (step) {
      case pickup:
        return AppColors.black;
      case destination:
        return AppColors.danger;
      case additionalStop:
        return AppColors.danger;
      default:
        return AppColors.neutral500;
    }
  }

  static String getLabelForStep(String step) {
    switch (step) {
      case pickup:
        return 'انطلاق';
      case destination:
      case additionalStop:
        return 'وصول';
      default:
        return 'الموقع';
    }
  }

  static int getNumberForStep(String step, {int stopIndex = 0}) {
    switch (step) {
      case pickup:
        return 1;
      case destination:
        return 2;
      case additionalStop:
        return 3 + stopIndex;
      default:
        return 0;
    }
  }
}
