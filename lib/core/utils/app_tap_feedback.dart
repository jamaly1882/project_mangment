import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small, optional native click sound for frequently used app controls.
///
/// Material controls keep their platform feedback; shared Azal controls use
/// this service so the audible cue is consistent and can be disabled by users.
class AppTapFeedback {
  AppTapFeedback._();

  static const String _preferenceKey = 'app_tap_sound_enabled';
  static final ValueNotifier<bool> soundEnabled = ValueNotifier<bool>(true);

  static Future<void> loadPreference() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      soundEnabled.value = preferences.getBool(_preferenceKey) ?? true;
    } catch (_) {
      // Sound remains enabled by default if local preferences are unavailable.
    }
  }

  static Future<void> setEnabled(bool enabled) async {
    soundEnabled.value = enabled;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setBool(_preferenceKey, enabled);
    } catch (_) {
      // The current session still follows the selected value.
    }
  }

  static void playTap() {
    if (!soundEnabled.value) return;
    unawaited(
      SystemSound.play(SystemSoundType.click).catchError((Object _) {}),
    );
  }

  static VoidCallback? withTap(VoidCallback? callback) {
    if (callback == null) return null;
    return () {
      playTap();
      callback();
    };
  }
}
