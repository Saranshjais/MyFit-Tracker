import 'package:flutter/foundation.dart';

/// Language the form coach speaks and writes in.
enum CoachLanguage {
  english('en', 'English', 'en-IN'),
  hindi('hi', 'हिन्दी (Hindi)', 'hi-IN');

  const CoachLanguage(this.code, this.label, this.voiceLocale);

  /// Stored in the database.
  final String code;
  final String label;

  /// Locale passed to the phone's text-to-speech engine.
  final String voiceLocale;

  static CoachLanguage fromCode(Object? code) =>
      CoachLanguage.values.firstWhere((l) => l.code == code, orElse: () => CoachLanguage.english);
}

/// A coaching line in both languages. Kept short: it is spoken aloud while
/// the person is mid-exercise.
@immutable
class Phrase {
  const Phrase(this.en, this.hi);
  final String en;
  final String hi;

  String of(CoachLanguage language) => language == CoachLanguage.hindi ? hi : en;

  /// Rough time to say this line in either language, so the next line
  /// doesn't cut it off.
  Duration get speakTime => Duration(milliseconds: 500 + 65 * (en.length > hi.length ? en.length : hi.length));

  @override
  bool operator ==(Object other) => other is Phrase && other.en == en && other.hi == hi;

  @override
  int get hashCode => Object.hash(en, hi);

  @override
  String toString() => en;
}

/// Lines the coach uses for every exercise.
abstract final class CoachPhrases {
  static const stepIntoView = Phrase('Step into view so I can see you', 'कैमरे के सामने आएँ ताकि मैं आपको देख सकूँ');
  static const wholeBody = Phrase('Step back so your whole body is in view', 'थोड़ा पीछे जाएँ, पूरा शरीर दिखना चाहिए');
  static const feetHidden = Phrase(
    "I can't see your feet. Move the phone further back",
    'आपके पैर नहीं दिख रहे, फ़ोन थोड़ा दूर रखें',
  );
  static const headHidden = Phrase(
    "I can't see your head. Move back or tilt the phone up",
    'आपका सिर नहीं दिख रहा, पीछे जाएँ या फ़ोन को थोड़ा ऊपर की ओर तिरछा करें',
  );
  static const armsHidden = Phrase(
    "I can't see your arms clearly. Turn a little towards the phone",
    'आपके हाथ साफ़ नहीं दिख रहे, फ़ोन की ओर थोड़ा मुड़ें',
  );
  static const turnSideways = Phrase(
    'Turn sideways so your side faces the phone',
    'साइड से खड़े हों, आपका बगल फ़ोन की तरफ़ हो',
  );
  static const faceCamera = Phrase('Face the phone straight on', 'सीधे फ़ोन की तरफ़ मुँह करें');
  static const holdStill = Phrase('Hold still a moment', 'एक पल स्थिर रहें');
  static const ready = Phrase('I can see you. Start when you are ready', 'आप दिख रहे हैं, तैयार हों तो शुरू करें');
  static const goodFix = Phrase('Good, that is it', 'बढ़िया, बिल्कुल ऐसे ही');
  static const goodRep = Phrase('Good rep', 'बढ़िया');
  static const keepHolding = Phrase('Great form, keep holding', 'बढ़िया फ़ॉर्म, ऐसे ही रुके रहें');
  static const looksGood = Phrase('Form looks good', 'फ़ॉर्म सही है');
}
