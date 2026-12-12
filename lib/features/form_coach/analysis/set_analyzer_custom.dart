part of 'set_analyzer.dart';

// -----------------------------------------------------------------------------
// Custom exercises

const _rangeKept = CheckInfo(
  id: 'range_kept',
  label: Phrase('Same range every rep', 'हर रेप में पूरी रेंज'),
  cue: Phrase('Keep the same range on every rep', 'हर रेप में उतनी ही रेंज रखें'),
  priority: Priority.range,
  unit: DisplayUnit.degrees,
);
const _evenPace = CheckInfo(
  id: 'even_pace',
  label: Phrase('Even pace', 'एक जैसी रफ़्तार'),
  cue: Phrase('Keep the same pace on every rep', 'हर रेप एक जैसी रफ़्तार से करें'),
  priority: Priority.detail,
  unit: DisplayUnit.seconds,
);
const _controlled = CheckInfo(
  id: 'controlled',
  label: Phrase('Controlled', 'कंट्रोल'),
  cue: Phrase('Move slower, at least half a second each way', 'धीरे करें, हर तरफ़ कम से कम आधा सेकंड'),
  priority: Priority.detail,
  unit: DisplayUnit.seconds,
  atLeast: 0.5,
);

SetAnalysis _customSet(String exercise, SetFrames f) {
  final auto = autoProfile(f.poses);
  final notes = [...f.notes, customNote];
  if (auto == null) {
    return SetAnalysis(
      exercise: exercise,
      kind: AnalysisKind.reps,
      view: f.view,
      cmPerPixel: f.cmPerPixel,
      duration: f.duration,
      score: 0,
      reps: const [],
      checks: const [],
      headline: noRepsHeadline,
      notes: notes,
      phaseNames: const {},
      pointLabel: const Phrase('Body', 'शरीर'),
    );
  }
  final a = _repsSet(
    exercise,
    f,
    profile: auto.profile,
    driver: auto.driver,
    needs: (_) => auto.joints,
    checks: const [],
    setChecks: (windows) {
      final best = windows.isEmpty ? 0.0 : windows.map((w) => w.range).reduce(math.max);
      double seconds(Duration d) => d.inMicroseconds / 1e6;
      final durations = [for (final w in windows) seconds(f.times[w.finish] - f.times[w.start])];
      final sorted = [...durations]..sort();
      final median = sorted.isEmpty ? 0.0 : sorted[sorted.length ~/ 2];
      return _SetChecks(
        [
          CheckInfo(
            id: _rangeKept.id,
            label: _rangeKept.label,
            cue: _rangeKept.cue,
            priority: _rangeKept.priority,
            unit: _rangeKept.unit,
            atLeast: 0.85 * best,
          ),
          CheckInfo(
            id: _evenPace.id,
            label: _evenPace.label,
            cue: _evenPace.cue,
            priority: _evenPace.priority,
            unit: _evenPace.unit,
            atLeast: 0.65 * median,
            atMost: 1.35 * median,
          ),
          _controlled,
        ],
        (k) {
          final w = windows[k];
          final d = durations[k];
          final slowest = math.min(
            seconds(w.phaseTime(MovePhase.toWork, f.times)),
            seconds(w.phaseTime(MovePhase.back, f.times)),
          );
          CheckResult result(String id, bool ok, double value) =>
              CheckResult(id, ok ? CheckStatus.passed : CheckStatus.failed, value: value);
          return [
            result(_rangeKept.id, w.range >= 0.85 * best, w.range),
            result(_evenPace.id, d >= 0.65 * median && d <= 1.35 * median, d),
            result(_controlled.id, slowest >= 0.5, slowest),
          ];
        },
      );
    },
  );
  return SetAnalysis(
    exercise: a.exercise,
    kind: a.kind,
    view: a.view,
    cmPerPixel: a.cmPerPixel,
    duration: a.duration,
    score: a.score,
    reps: a.reps,
    checks: a.checks,
    headline: a.headline,
    notes: notes,
    phaseNames: a.phaseNames,
    pointLabel: a.pointLabel,
    series: a.series,
  );
}
