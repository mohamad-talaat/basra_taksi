import 'package:get_storage/get_storage.dart';

/// Persistence for the optimisation dialog (rate limiting + autostart bookkeeping).
class FixStorage {
  FixStorage._();

  static const _kHide = 'hide_notification_fix_dialog';
  static const _kLastShown = 'notification_fix_ts';
  static const _kAutostartPrompted = 'notification_fix_autostart_prompted';
  static const _rateLimit = Duration(days: 7);

  static final _box = GetStorage();

  static bool get isHiddenForever => _box.read<bool>(_kHide) == true;

  static bool get isRateLimited {
    final last = _box.read<int>(_kLastShown) ?? 0;
    final elapsed = DateTime.now().millisecondsSinceEpoch - last;
    return elapsed < _rateLimit.inMilliseconds;
  }

  /// "Prompted" means the user was sent to the OEM autostart screen once.
  /// It is NOT "enabled" — that can never be verified.
  static bool get autostartPrompted => _box.read<bool>(_kAutostartPrompted) == true;

  static void hideForever() => _box.write(_kHide, true);

  static void markShown() =>
      _box.write(_kLastShown, DateTime.now().millisecondsSinceEpoch);

  static void markAutostartPrompted() => _box.write(_kAutostartPrompted, true);

  static void reset() {
    _box.remove(_kHide);
    _box.remove(_kLastShown);
    _box.remove(_kAutostartPrompted);
  }
}
