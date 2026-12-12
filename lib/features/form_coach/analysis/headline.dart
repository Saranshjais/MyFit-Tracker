import '../engine/analysis_profile.dart';
import '../engine/form_program.dart';
import '../engine/phrases.dart';
import 'check_runner.dart';
import 'set_analysis.dart';

/// Id of the phase-time tempo check set breakdowns add.
const loweringTimeId = 'lowering_time';

const noRepsHeadline = Headline(
  'No reps found. Keep your whole body in view and the phone still.',
  'कोई रेप नहीं मिला। पूरा शरीर फ़्रेम में रखें और फ़ोन स्थिर रखें।',
);

const noPersonHeadline = Headline(
  'No one was found in this video. Film from 2–3 m away with your whole body in view.',
  'इस वीडियो में कोई नहीं दिखा। 2–3 मीटर दूर से पूरा शरीर फ़्रेम में रखकर रिकॉर्ड करें।',
);

/// A number without needless decimals: 3 → "3", 1.5 → "1.5".
String plainNumber(double v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

/// Which reps a fault was in: "all reps", "rep 3", "reps 2–4" or
/// "3 of 5 reps".
({String en, String hi}) repsText(List<int> failed, int total, {String word = 'rep', String hiWord = 'रेप'}) {
  final sorted = [...failed]..sort();
  if (sorted.length == total && total > 1) return (en: 'all ${word}s', hi: 'सभी $hiWord');
  if (sorted.length == 1) return (en: '$word ${sorted.single}', hi: '$hiWord ${sorted.single}');
  final consecutive = sorted.last - sorted.first == sorted.length - 1;
  if (consecutive) {
    return (en: '${word}s ${sorted.first}–${sorted.last}', hi: '$hiWord ${sorted.first}–${sorted.last}');
  }
  return (en: '${sorted.length} of $total ${word}s', hi: '$total में से ${sorted.length} $hiWord');
}

/// A failed check across the set.
class _Fault {
  _Fault(this.info);
  final CheckInfo info;
  final reps = <int>[];
  final values = <double>[];
  double missTotal = 0;

  double get severity => reps.isEmpty ? 0 : missTotal / reps.length;
}

/// The most important fault in the set, with its numbers, or null when
/// nothing failed. Ranked by priority (safety first), then how many reps it
/// was in, then how far off it was.
Headline? faultHeadline({
  required List<RepResult> reps,
  required List<CheckInfo> checks,
  Phrase? slowerCue,
  TempoTarget? tempo,
  String word = 'rep',
  String hiWord = 'रेप',
}) {
  final faults = <String, _Fault>{};
  for (final r in reps) {
    for (final c in r.checks) {
      if (c.status != CheckStatus.failed) continue;
      final info = checks.where((i) => i.id == c.id).firstOrNull;
      if (info == null) continue;
      final f = faults.putIfAbsent(c.id, () => _Fault(info));
      f.reps.add(r.number);
      final v = c.value;
      if (v != null) {
        f.values.add(v);
        f.missTotal += CheckTarget(atLeast: info.atLeast, atMost: info.atMost).miss(v);
      }
    }
  }
  if (faults.isEmpty) return null;
  final ranked = faults.values.toList()
    ..sort((a, b) {
      final byPriority = a.info.priority.compareTo(b.info.priority);
      if (byPriority != 0) return byPriority;
      final byCount = b.reps.length.compareTo(a.reps.length);
      if (byCount != 0) return byCount;
      return b.severity.compareTo(a.severity);
    });
  final top = ranked.first;
  final where = repsText(top.reps, reps.length, word: word, hiWord: hiWord);

  if (top.info.id == loweringTimeId && tempo != null && top.values.isNotEmpty) {
    final sorted = [...top.values]..sort();
    final median = sorted[sorted.length ~/ 2];
    final cue = slowerCue ?? const Phrase('Lower slower', 'और धीरे नीचे लाएँ');
    final lo = plainNumber(tempo.min), hi = plainNumber(tempo.max);
    return Headline(
      '${cue.en}: ${median.toStringAsFixed(1)} s down, aim for $lo to $hi s (${where.en})',
      '${cue.hi}: ${median.toStringAsFixed(1)} सेकंड में नीचे, लक्ष्य $lo से $hi सेकंड (${where.hi})',
    );
  }

  final unit = top.info.unit;
  final target = CheckTarget(atLeast: top.info.atLeast, atMost: top.info.atMost);
  final worst = worstOf(top.values, target);
  if (unit == null || worst == null) {
    return Headline('${top.info.cue.en} (${where.en})', '${top.info.cue.hi} (${where.hi})');
  }
  final aimEn = top.info.targetText(CoachLanguage.english);
  final aimHi = top.info.targetText(CoachLanguage.hindi);
  final measuredEn = formatValue(worst, unit, CoachLanguage.english);
  final measuredHi = formatValue(worst, unit, CoachLanguage.hindi);
  return Headline(
    '${_sentence(top.info.cue.en)} Measured $measuredEn${aimEn == null ? '' : ', aim $aimEn'} (${where.en})',
    '${top.info.cue.hi}। मापा गया $measuredHi${aimHi == null ? '' : ', लक्ष्य $aimHi'} (${where.hi})',
  );
}

/// [s] ending with a full stop.
String _sentence(String s) => s.endsWith('.') ? s : '$s.';

/// Praise for a set with nothing to fix.
Headline cleanHeadline(List<RepResult> reps) {
  final best = reps.reduce((a, b) => b.score > a.score ? b : a);
  final worst = reps.reduce((a, b) => b.score < a.score ? b : a);
  if (best.score == worst.score) {
    return const Headline('Clean set. Keep this tempo.', 'बढ़िया सेट। यही रफ़्तार रखें।');
  }
  return Headline(
    'Clean set. Keep this tempo. Best rep ${best.number}, lowest ${worst.number}.',
    'बढ़िया सेट। यही रफ़्तार रखें। सबसे अच्छा रेप ${best.number}, सबसे कम ${worst.number}।',
  );
}

/// Points taken off a rep for each failed check, by priority.
int penaltyFor(int priority) => switch (priority) {
  Priority.safety => 25,
  Priority.technique => 15,
  Priority.range => 12,
  _ => 6,
};

/// Points taken off for lowering in [actual] seconds when [min] is the aim.
int tempoPenalty(double actual, double min) => (10 * ((min - actual) / min).clamp(0.0, 1.0)).round();
