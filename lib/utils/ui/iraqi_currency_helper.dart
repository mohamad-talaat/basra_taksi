class IraqiCurrencyHelper {
  static const int minUnit = 250;

  static const List<int> availableUnits = [
    250,
    500,
    750,
    1000,
    1250,
    1500,
    1750,
    2000,
  ];

  static double roundUpTo250(double amount) {
    if (amount.isNaN || amount.isInfinite || amount <= 0) return 0.0;
    final remainder = amount % minUnit;
    if (remainder == 0) return amount;
    return amount + (minUnit - remainder);
  }

  static double roundDownTo250(double amount) {
    final remainder = amount % minUnit;
    return amount - remainder;
  }

  static bool isValidAmount(double amount) {
    return amount >= 2000 && (amount % minUnit == 0);
  }

  static List<int> getSuggestedAmounts() {
    return [
      2000,
      5000,
      10000,
      20000,
      50000,
      100000,
    ];
  }
}
