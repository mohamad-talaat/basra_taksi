import 'package:audioplayers/audioplayers.dart';
import 'package:get/get.dart';
import 'package:basra_taksi/main.dart';
import 'package:basra_taksi/utils/safe_log.dart';

class SoundService extends GetxService {
  static SoundService get to => Get.find();
  final AudioPlayer _player = AudioPlayer();
  AudioPlayer? _ringtonePlayer;
  bool _isRingtonePlaying = false;

  Future<void> playMessageSound() async {
    try {
      await _player.stop();
      await _player.play(AssetSource('sounds/message.mp3'));
    } catch (e) {
      logger.d('❌ خطأ: $e');
    }
  }

  /// Chat messages — unified entry point (alias of [playMessageSound]).
  Future<void> playChatSound() => playMessageSound();

  /// Trip milestone updates (accepted / driver_arrived / in_progress /
  /// completed / cancelled) — plays notification.mp3.
  Future<void> playTripUpdateSound() async {
    try {
      await _player.stop();
      await _player.play(AssetSource('sounds/notification.mp3'));
    } catch (e) {
      logger.d('❌ خطأ في صوت تحديث الرحلة: $e');
    }
  }

  Future<void> playNewTripSound() async {
    try {
      await _player.stop();
      await _player.play(AssetSource('sounds/notification.mp3'));
    } catch (e) {
      logger.d('❌ خطأ في صوت الرحلة: $e');
    }
  }

  /// Long custom ride-request ringtone (same file as background). Loops
  /// until [stopRingtone] is called — driver accepts, dismisses, or the
  /// request list drains.
  Future<void> playNewTripRingtone() async {
    if (_isRingtonePlaying) return; // Prevent overlap!
    _isRingtonePlaying = true;
    try {
      // Stop any short one-off sound so it never overlaps the looping ringtone.
      await _player.stop();
      if (_ringtonePlayer != null) {
        await _ringtonePlayer!.stop();
        await _ringtonePlayer!.release();
      }
      _ringtonePlayer = AudioPlayer(); // Fresh clean native instance
      await _ringtonePlayer!.setReleaseMode(ReleaseMode.loop);
      await _ringtonePlayer!.play(AssetSource('sounds/new_trip.mp3'));
    } catch (e) {
      _isRingtonePlaying = false;
      logger.d('❌ خطأ في رنة الطلب: $e');
    }
  }

  Future<void> stopRingtone() async {
    _isRingtonePlaying = false;
    try {
      if (_ringtonePlayer != null) {
        await _ringtonePlayer!.stop();
        await _ringtonePlayer!.release();
        _ringtonePlayer = null;
      }
    } catch (err) { logSwallowed('sound_service.stopRingtone', err); }
  }

  Future<void> playDriverArrivedSound() => playTripUpdateSound();

  @override
  void onClose() {
    _player.dispose();
    _ringtonePlayer?.dispose();
    super.onClose();
  }
}
