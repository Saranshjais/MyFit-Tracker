import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../engine/phrases.dart';

/// Speaks the coach's lines with the phone's own text-to-speech voice. No
/// internet is needed when the phone has the voice installed.
abstract class CoachVoice {
  /// Picks the voice for [language]. Returns false when the phone has none.
  Future<bool> setLanguage(CoachLanguage language);

  /// Says [text], cutting off anything still being said.
  Future<void> say(String text);
  Future<void> stop();
}

class DeviceCoachVoice implements CoachVoice {
  final _tts = FlutterTts();

  static const _fallbacks = {
    CoachLanguage.english: ['en-IN', 'en-GB', 'en-US', 'en'],
    CoachLanguage.hindi: ['hi-IN', 'hi'],
  };

  @override
  Future<bool> setLanguage(CoachLanguage language) async {
    try {
      for (final locale in _fallbacks[language]!) {
        if (await _tts.isLanguageAvailable(locale) == true) {
          await _tts.setLanguage(locale);
          await _tts.setSpeechRate(0.5);
          await _tts.setQueueMode(0); // A new line replaces the old one.
          await _tts.awaitSpeakCompletion(false);
          return true;
        }
      }
    } catch (e) {
      debugPrint('Text-to-speech is not available: $e');
    }
    return false;
  }

  @override
  Future<void> say(String text) async {
    try {
      await _tts.speak(text);
    } catch (e) {
      debugPrint('Could not speak: $e');
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}

final coachVoiceFactoryProvider = Provider<CoachVoice Function()>((ref) => DeviceCoachVoice.new);
