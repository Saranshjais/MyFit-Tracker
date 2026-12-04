import 'form_analyzer.dart';
import 'form_program.dart';
import 'phrases.dart';
import 'pose.dart';

enum CoachTone { setup, good, fault }

class CoachMessage {
  const CoachMessage(this.phrase, this.tone);
  final Phrase phrase;
  final CoachTone tone;
}

/// What to show and say for one frame.
class CoachOutput {
  const CoachOutput({required this.assessment, required this.message, this.faultJoints = const {}, this.say});
  final Assessment assessment;
  final CoachMessage message;

  /// Joints to draw in red: always the ones the message is about.
  final Set<Joint> faultJoints;

  /// A line to speak now, if any.
  final Phrase? say;
}

/// Decides what the coach says and when, like a trainer standing next to you:
/// one fix at a time (most important first), no repeating the same line
/// every few seconds, and a word of praise when you fix something.
class CoachDirector {
  CoachDirector(this.program);
  final FormProgram program;

  /// Minimum gap between any two spoken lines (longer lines wait until they
  /// have been said: see [Phrase.speakTime]).
  static const anyLineGap = Duration(milliseconds: 1500);

  /// The same fix is not repeated sooner than this.
  static const sameLineGap = Duration(seconds: 5);
  static const setupRepeat = Duration(seconds: 7);
  static const praiseGap = Duration(seconds: 8);
  static const goodRepGap = Duration(seconds: 12);
  static const holdPraiseEvery = Duration(seconds: 15);

  /// A spoken fault must be checked and pass for this long (frame by frame
  /// checks) before "Good, that's it". A once-per-rep check must pass at the
  /// next rep instead.
  static const fixedFor = Duration(milliseconds: 800);
  static const praiseShown = Duration(seconds: 2);

  Duration _quietUntil = Duration.zero;
  final Map<Phrase, Duration> _lastSaid = {};
  CoachMessage? _flash;
  Duration _flashUntil = Duration.zero;
  bool _wasReady = false;

  /// The check the coach last spoke about, waiting to see it fixed.
  FormCheck? _spokenCheck;
  Duration _passedFor = Duration.zero;

  /// The spoken fault is fixed; praise waits for the coach to finish talking.
  bool _fixPending = false;
  Duration? _lastFrame;
  Duration? _holdingWellSince;
  Duration? _lastRepPraise;

  CoachOutput update(Assessment a) {
    final t = a.time;
    Phrase? say;

    bool trySay(Phrase phrase, Duration sameGap) {
      if (say != null || t < _quietUntil) return false;
      final last = _lastSaid[phrase];
      if (last != null && t - last < sameGap) return false;
      say = phrase;
      _quietUntil = t + (phrase.speakTime > anyLineGap ? phrase.speakTime : anyLineGap);
      _lastSaid[phrase] = t;
      return true;
    }

    final step = _lastFrame == null ? Duration.zero : t - _lastFrame!;
    _lastFrame = t;

    void flash(Phrase phrase, CoachTone tone) {
      _flash = CoachMessage(phrase, tone);
      _flashUntil = t + praiseShown;
    }

    if (!a.ready) {
      _wasReady = false;
      _spokenCheck = null;
      _fixPending = false;
      _holdingWellSince = null;
      final cue = a.setupCue;
      if (cue == null) {
        return CoachOutput(assessment: a, message: const CoachMessage(CoachPhrases.holdStill, CoachTone.setup));
      }
      trySay(cue, setupRepeat);
      return CoachOutput(assessment: a, message: CoachMessage(cue, CoachTone.setup), say: say);
    }

    if (!_wasReady) {
      _wasReady = true;
      trySay(CoachPhrases.ready, Duration.zero);
      flash(CoachPhrases.ready, CoachTone.good);
    }

    // Has the fault the coach talked about really been fixed? Only checks
    // that were run and passed count; a check that wasn't run proves nothing.
    final spoken = _spokenCheck;
    if (spoken != null) {
      if (a.faults.any((f) => f.check.id == spoken.id)) {
        _passedFor = Duration.zero;
        _fixPending = false;
      } else if (a.passed.contains(spoken.id)) {
        final everyFrame = spoken.timing == CheckTiming.always || spoken.timing == CheckTiming.whileMoving;
        _passedFor += step > const Duration(milliseconds: 100) ? const Duration(milliseconds: 100) : step;
        if (!everyFrame || _passedFor >= fixedFor) _fixPending = true;
      }
    }

    final top = a.faults.isEmpty ? null : a.faults.first;
    if (top != null) {
      _holdingWellSince = null;
      if (trySay(top.check.cue, sameLineGap)) {
        _spokenCheck = top.check;
        _passedFor = Duration.zero;
        _fixPending = false;
      }
      return CoachOutput(
        assessment: a,
        message: CoachMessage(top.check.cue, CoachTone.fault),
        faultJoints: top.joints,
        say: say,
      );
    }

    if (_fixPending && t >= _quietUntil) {
      _spokenCheck = null;
      _fixPending = false;
      if (trySay(CoachPhrases.goodFix, praiseGap)) flash(CoachPhrases.goodFix, CoachTone.good);
    }

    if (a.repWasClean && (_lastRepPraise == null || t - _lastRepPraise! >= goodRepGap)) {
      final praise = program.goodRep ?? CoachPhrases.goodRep;
      if (trySay(praise, goodRepGap)) {
        _lastRepPraise = t;
        flash(praise, CoachTone.good);
      }
    }

    if (program.isHold) {
      _holdingWellSince ??= t;
      if (t - _holdingWellSince! >= holdPraiseEvery) {
        _holdingWellSince = t;
        if (trySay(CoachPhrases.keepHolding, holdPraiseEvery)) flash(CoachPhrases.keepHolding, CoachTone.good);
      }
    }

    final message = _flash != null && t < _flashUntil
        ? _flash!
        : const CoachMessage(CoachPhrases.looksGood, CoachTone.good);
    return CoachOutput(assessment: a, message: message, say: say);
  }
}
