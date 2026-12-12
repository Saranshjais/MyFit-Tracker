import 'dart:math' as math;
import 'dart:ui' show Size;

import '../engine/analysis_profile.dart';
import '../engine/form_program.dart';
import '../engine/phrases.dart';
import '../engine/pose.dart';
import '../engine/pose_view.dart';
import 'calibration.dart';
import 'check_runner.dart';
import 'custom_profile.dart';
import 'headline.dart';
import 'kinematics.dart';
import 'pose_track.dart';
import 'rep_segmenter.dart';
import 'set_analysis.dart';

part 'set_analyzer_custom.dart';
part 'set_analyzer_over_time.dart';

/// Breaks down a recorded set of [exercise]: finds the reps (or the hold, or
/// the cadence), runs the exercise's checks on each with the measured value
/// behind every verdict, scores them and picks the one thing to fix.
/// [program] is null for custom exercises. Without [heightCm] distances are
/// shown as a share of the torso and speeds are left out.
SetAnalysis analyzeSet({
  required String exercise,
  required FormProgram? program,
  required PoseTrack track,
  double? heightCm,
}) {
  final prep = _prepare(track, heightCm, program);
  final profile = program?.analysis;
  if (prep == null) {
    return SetAnalysis(
      exercise: exercise,
      kind: profile?.kind ?? AnalysisKind.reps,
      duration: track.duration,
      score: 0,
      reps: const [],
      checks: const [],
      headline: noPersonHeadline,
      notes: const [],
      phaseNames: profile?.phases ?? const {},
      pointLabel: profile?.point.label ?? const Phrase('Body', 'शरीर'),
    );
  }
  if (program == null || profile == null) return _customSet(exercise, prep);
  return switch (profile.kind) {
    AnalysisKind.reps => _repsSet(
      exercise,
      prep,
      profile: profile,
      driver: program.driver!,
      needs: (p) => program.requiredJoints(prep.view, p.near),
      checks: breakdownChecks(program),
      metrics: program.metrics,
    ),
    AnalysisKind.hold => _holdSet(exercise, program, profile, prep),
    AnalysisKind.cyclic => _cyclicSet(exercise, program, profile, prep),
  };
}

// -----------------------------------------------------------------------------
// Shared preparation

/// The smoothed set with everything every kind of breakdown needs.
class SetFrames {
  SetFrames({
    required this.times,
    required this.poses,
    required this.view,
    required this.near,
    required this.scale,
    required this.notes,
    required this.start,
    required this.duration,
    required this.imageSize,
    this.programViews,
  });
  final List<Duration> times;
  final List<PoseView?> poses;
  final CameraView view;
  final BodySide near;
  final UnitScale scale;
  final List<Phrase> notes;

  /// The first pose of the set.
  final PoseView start;
  final Duration duration;
  final Size imageSize;

  /// Camera views the exercise is checked in (null for custom exercises).
  final Set<CameraView>? programViews;

  /// Filmed from a view the exercise isn't checked in.
  bool get wrongView => programViews != null && !programViews!.contains(view);

  double? get cmPerPixel => scale.cmPerPixel;
}

const _addHeight = Phrase(
  'Add your height in Profile to see centimetres and speed.',
  'सेंटीमीटर और स्पीड देखने के लिए प्रोफ़ाइल में अपनी लंबाई जोड़ें।',
);
const _noScale = Phrase(
  "Couldn't measure your body size in this video, so distances are shown as a share of your torso.",
  'इस वीडियो में शरीर का माप नहीं हो सका, इसलिए दूरी धड़ के हिस्से में दिखाई गई है।',
);

Phrase _wrongView(CameraView filmed) => filmed == CameraView.front
    ? const Phrase(
        'Filmed from the front; this exercise is best checked side-on. Checks that need that view were skipped.',
        'सामने से रिकॉर्ड हुआ; यह एक्सरसाइज़ साइड से बेहतर जाँची जाती है। उस व्यू वाली जाँचें छोड़ दी गईं।',
      )
    : const Phrase(
        'Filmed from the side; this exercise is best checked from the front. Checks that need that view were skipped.',
        'साइड से रिकॉर्ड हुआ; यह एक्सरसाइज़ सामने से बेहतर जाँची जाती है। उस व्यू वाली जाँचें छोड़ दी गईं।',
      );

const _needsSide = Phrase('Needs a side-on video', 'साइड से वीडियो चाहिए');
const _needsFront = Phrase('Needs a video from the front', 'सामने से वीडियो चाहिए');

/// Smooths the track and works out view, near side, baseline and scale.
/// Null when nobody is in the video.
SetFrames? _prepare(PoseTrack track, double? heightCm, FormProgram? program) {
  final smooth = smoothTrack(track);
  final decided = decideView(smooth);
  if (decided == null) return null;
  final view = decided.view, near = decided.near;
  final times = [for (final f in smooth.frames) f.time];

  // Baseline from the first frames where the body is seen, as the live coach
  // does.
  const core = [Joint.leftShoulder, Joint.rightShoulder, Joint.leftHip, Joint.rightHip];
  final early = <PoseView>[];
  for (final f in smooth.frames) {
    if (f.pose == null) continue;
    final p = PoseView(f.pose!, view: view, nearSide: near);
    if (core.where((j) => p.likelihood(j) >= 0.5).length < 2) continue;
    early.add(p);
    if (early.length >= 15) break;
  }
  double? median(double? Function(PoseView) f) {
    final v = early.map(f).whereType<double>().toList()..sort();
    return v.isEmpty ? null : v[v.length ~/ 2];
  }

  final front = view == CameraView.front;
  final baseline = Baseline(
    neck: front ? median((v) => v.neck) : null,
    footTilt: front ? null : median((v) => v.sees(v.near.heel) && v.sees(v.near.toe) ? v.footTilt : null),
    shoulderTurn: front ? null : median((v) => v.shoulderWidth),
  );
  final poses = [
    for (final f in smooth.frames)
      f.pose == null ? null : PoseView(f.pose!, baseline: baseline, view: view, nearSide: near),
  ];
  final torsos = [for (final p in poses) ?p?.torsoLength]..sort();
  final typicalTorso = torsos.isEmpty ? 1.0 : torsos[torsos.length ~/ 2];
  final calibration = Calibration.fromTrack(smooth, heightCm, near: near, bothSides: front);

  final notes = <Phrase>[
    if (program?.limited != null) program!.limited!,
    if (program != null && !program.views.contains(view)) _wrongView(view),
    if (calibration == null) heightCm == null ? _addHeight : _noScale,
  ];
  return SetFrames(
    times: times,
    poses: poses,
    view: view,
    near: near,
    scale: UnitScale(calibration?.cmPerPixel, typicalTorso),
    notes: notes,
    start: poses.firstWhere((p) => p != null)!,
    duration: smooth.duration,
    imageSize: smooth.imageSize,
    programViews: program?.views,
  );
}

/// Live readings for one frame: the profile's values, then the tracked
/// point's height.
List<LiveReading> Function(int) liveReadings(SetFrames f, AnalysisProfile profile, PointMotion point) => (i) {
  final p = i < f.poses.length ? f.poses[i] : null;
  return [
    for (final lv in profile.live)
      () {
        final v = p == null ? null : lv.value(p, f.start);
        return LiveReading(
          label: lv.label,
          value: v == null ? null : f.scale.convert(v, lv.unit, p),
          unit: f.scale.unitOf(lv.unit),
          joints: p == null ? const {} : lv.joints(p),
        );
      }(),
    LiveReading(
      label: Phrase('${profile.point.label.en} height', '${profile.point.label.hi} की ऊँचाई'),
      value: i < point.height.length ? point.height[i] : null,
      unit: point.heightUnit,
      joints: p == null ? const {} : profile.point.joints(p),
    ),
  ];
};

/// Where the dotted guide line goes.
({double? y, double? x}) referenceLine(SetFrames f, AnalysisProfile profile) {
  final line = profile.line ?? (f.view == CameraView.side ? ReferenceLine.hip : ReferenceLine.centre);
  return line == ReferenceLine.hip ? (y: f.start[f.start.near.hip].dy, x: null) : (y: null, x: f.start.midHip.dx);
}

/// Values of [signal] for each frame where [needs] are all seen.
List<double?> signalOf(SetFrames f, double Function(PoseView p) signal, Set<Joint> Function(PoseView p) needs) => [
  for (final p in f.poses)
    () {
      if (p == null || !needs(p).every(p.sees)) return null;
      final v = signal(p);
      return v.isNaN || v.isInfinite ? null : v;
    }(),
];

/// Rep stats of [metrics] over frames `[from, to)`.
Motion repMotion(SetFrames f, Map<String, double Function(PoseView p)> metrics, int from, int to) {
  final stats = <String, ({double min, double max})>{};
  for (final m in metrics.entries) {
    double? lo, hi;
    for (var i = from; i < to; i++) {
      final p = f.poses[i];
      if (p == null) continue;
      final v = m.value(p);
      if (v.isNaN) continue;
      lo = lo == null ? v : math.min(lo, v);
      hi = hi == null ? v : math.max(hi, v);
    }
    if (lo != null) stats[m.key] = (min: lo, max: hi!);
  }
  return Motion(stats: stats);
}

/// Checks that a breakdown runs (live-only speed checks left out), and why a
/// check can't run in this view.
List<FormCheck> breakdownChecks(FormProgram program) => [
  for (final c in program.checks)
    if (!c.isTempo) c,
];

/// Why [c] can't run on this video, or null when it can. A check without
/// views of its own only runs in the exercise's views: measured from another
/// angle its number would be wrong, not just rough.
Phrase? viewReason(FormCheck c, SetFrames f) {
  final views = c.views ?? f.programViews;
  if (views == null || views.contains(f.view)) return null;
  return views.contains(CameraView.side) ? _needsSide : _needsFront;
}

const _walkedHeadline = Headline(
  "Moving across the picture isn't counted as reps. Do the set in one spot, side-on to the phone.",
  'तस्वीर में आगे-पीछे चलना रेप नहीं गिना जाता। सेट एक ही जगह पर, फ़ोन की ओर साइड से करें।',
);
const _walkedNote = Phrase(
  "Moments where you walked across the picture weren't counted as reps.",
  'जिन पलों में आप तस्वीर में चल रहे थे, वे रेप नहीं गिने गए।',
);

/// The whole body moved sideways between frames [from] and [to]: the hips
/// and the feet both ended up more than half a torso further the same way.
/// A squat moves the hips but not the feet; a leg raise the feet but not the
/// hips; walking moves both.
bool _travelled(SetFrames f, int from, int to) {
  PoseView? near(int i, int step) {
    for (var j = i; j >= from && j <= to; j += step) {
      final p = f.poses[j];
      if (p != null) return p;
    }
    return null;
  }

  final a = near(from, 1), b = near(to, -1);
  if (a == null || b == null) return false;
  double? feet(PoseView p) {
    final seen = [Joint.leftAnkle, Joint.rightAnkle].where(p.sees).toList();
    return seen.isEmpty ? null : seen.map((j) => p[j].dx).reduce((x, y) => x + y) / seen.length;
  }

  final fa = feet(a), fb = feet(b);
  if (fa == null || fb == null || !a.sees(a.near.hip) || !b.sees(b.near.hip)) return false;
  final hips = b[b.near.hip].dx - a[a.near.hip].dx;
  final steps = fb - fa;
  if (hips.sign != steps.sign) return false;
  return math.min(hips.abs(), steps.abs()) > 0.5 * f.scale.typicalTorsoPx;
}

Headline _formNotChecked(CameraView filmed) => filmed == CameraView.front
    ? const Headline(
        "Reps counted, but your form wasn't checked: film side-on for the full check.",
        'रेप गिने गए, पर फ़ॉर्म नहीं जाँचा जा सका: पूरी जाँच के लिए साइड से रिकॉर्ड करें।',
      )
    : const Headline(
        "Reps counted, but your form wasn't checked: film from the front for the full check.",
        'रेप गिने गए, पर फ़ॉर्म नहीं जाँचा जा सका: पूरी जाँच के लिए सामने से रिकॉर्ड करें।',
      );

/// What the user sees about each check: its unit (from what was measured)
/// and its target in that unit.
List<CheckInfo> checkInfos(List<FormCheck> checks, Map<String, MeasureUnit> units, UnitScale scale) => [
  for (final c in checks)
    () {
      final u = units[c.id];
      final t = c.target;
      return CheckInfo(
        id: c.id,
        label: c.label ?? c.cue,
        cue: c.cue,
        priority: c.priority,
        unit: u == null ? null : scale.unitOf(u),
        atLeast: u == null || t?.atLeast == null ? null : scale.convert(t!.atLeast!, u),
        atMost: u == null || t?.atMost == null ? null : scale.convert(t!.atMost!, u),
      );
    }(),
];

// -----------------------------------------------------------------------------
// Reps

const _loweringLabel = Phrase('Lowering time', 'नीचे लाने का समय');

/// Checks a breakdown works out from the whole set rather than from form
/// rules (custom exercises): their descriptions, and each rep's results.
class _SetChecks {
  _SetChecks(this.infos, this.forRep);
  final List<CheckInfo> infos;
  final List<CheckResult> Function(int k) forRep;
}

SetAnalysis _repsSet(
  String exercise,
  SetFrames f, {
  required AnalysisProfile profile,
  required Driver driver,
  required Set<Joint> Function(PoseView p) needs,
  required List<FormCheck> checks,
  Map<String, double Function(PoseView p)> metrics = const {},
  _SetChecks Function(List<RepWindow> windows)? setChecks,
}) {
  final values = signalOf(f, driver.signal, needs);
  final found = segmentReps(values: values, times: f.times, workIsLower: driver.workIsLower, minRange: driver.minRange);
  // Walking into or across the picture bends the knees like a rep; it isn't.
  final windows = [
    for (final w in found)
      if (profile.allowsTravel || !_travelled(f, w.start, w.finish)) w,
  ];
  final walked = found.length - windows.length;
  final point = trackPoint(
    f.poses,
    f.times,
    profile.point,
    cmPerPixel: f.cmPerPixel,
    typicalTorsoPx: f.scale.typicalTorsoPx,
  );

  final n = f.times.length;
  final phaseAt = List<MovePhase?>.filled(n, null);
  final repAt = List<int?>.filled(n, null);
  for (var k = 0; k < windows.length; k++) {
    for (final e in windows[k].phases.entries) {
      for (var i = e.value.$1; i < e.value.$2; i++) {
        phaseAt[i] = e.key;
        repAt[i] = k;
      }
    }
  }

  final units = <String, MeasureUnit>{};
  final extra = setChecks?.call(windows);
  final timed = profile.eccentric != null && profile.tempo != null;
  final concentric = switch (profile.eccentric) {
    MovePhase.toWork => MovePhase.back,
    _ => MovePhase.toWork,
  };

  final reps = <RepResult>[];
  double? firstPeak;
  for (var k = 0; k < windows.length; k++) {
    final w = windows[k];
    final from = w.start, to = w.finish + 1;
    final frames = RepFrames(
      poses: f.poses,
      times: f.times,
      from: from,
      to: math.min(to, n),
      peak: w.work,
      rest: w.end,
      motion: repMotion(f, metrics, from, math.min(to, n)),
      moving: (i) => phaseAt[i] == MovePhase.toWork || phaseAt[i] == MovePhase.back,
      direction: (i) => phaseAt[i] == MovePhase.toWork ? 1 : (phaseAt[i] == MovePhase.back ? -1 : 0),
    );
    final results = <CheckResult>[];
    var score = 100;
    for (final c in checks) {
      final reason = viewReason(c, f);
      if (reason != null) {
        results.add(CheckResult(c.id, CheckStatus.notChecked, reason: reason));
        continue;
      }
      final out = runCheck(c, frames, f.scale);
      if (out.unit != null) units.putIfAbsent(c.id, () => out.unit!);
      results.add(out.result);
      if (out.result.status == CheckStatus.failed) score -= penaltyFor(c.priority);
    }
    if (extra != null) {
      for (final r in extra.forRep(k)) {
        results.add(r);
        if (r.status == CheckStatus.failed) {
          score -= penaltyFor(extra.infos.firstWhere((i) => i.id == r.id).priority);
        }
      }
    }
    // A rep seen from its turning point (a deadlift from the floor) has no
    // start pause or way in to time.
    final fromTurn = w.start == w.work;
    final phaseTimes = {
      for (final p in MovePhase.values)
        if (!fromTurn || (p != MovePhase.restPause && p != MovePhase.toWork)) p: w.phaseTime(p, f.times),
    };
    if (timed) {
      final ecc = w.phases[profile.eccentric]!;
      if (f.wrongView) {
        // The movement looks different from another angle, so its timing
        // can't be trusted either.
        results.add(
          CheckResult(
            loweringTimeId,
            CheckStatus.notChecked,
            reason: f.programViews!.contains(CameraView.side) ? _needsSide : _needsFront,
          ),
        );
      } else if (ecc.$2 <= ecc.$1) {
        results.add(const CheckResult(loweringTimeId, CheckStatus.notChecked, reason: notSeenReason));
      } else {
        final seconds = w.phaseTime(profile.eccentric!, f.times).inMicroseconds / 1e6;
        final fast = seconds < profile.tempo!.min;
        results.add(CheckResult(loweringTimeId, fast ? CheckStatus.failed : CheckStatus.passed, value: seconds));
        if (fast) score -= tempoPenalty(seconds, profile.tempo!.min);
      }
    }
    final up = w.phases[concentric]!;
    final peak = peakSpeed(point.speed, from, math.min(to, n));
    firstPeak ??= peak;
    reps.add(
      RepResult(
        number: k + 1,
        start: f.times[from],
        end: f.times[math.min(to, n) - 1],
        workAt: f.times[w.work],
        score: score.clamp(0, 100),
        phaseTimes: phaseTimes,
        peakSpeed: peak,
        avgSpeedUp: meanSpeed(point.speed, up.$1, up.$2),
        speedVsFirst: peak == null || firstPeak == null || firstPeak == 0 ? null : (peak - firstPeak) / firstPeak,
        checks: results,
      ),
    );
  }

  final infos = [
    ...checkInfos(checks, units, f.scale),
    ...?extra?.infos,
    if (timed)
      CheckInfo(
        id: loweringTimeId,
        label: _loweringLabel,
        cue: profile.slowerCue ?? const Phrase('Lower slower', 'और धीरे नीचे लाएँ'),
        priority: Priority.range,
        unit: DisplayUnit.seconds,
        atLeast: profile.tempo!.min,
      ),
  ];
  final headline = reps.isEmpty
      ? (walked > 0 ? _walkedHeadline : noRepsHeadline)
      : faultHeadline(reps: reps, checks: infos, slowerCue: profile.slowerCue, tempo: profile.tempo) ??
            (f.wrongView ? _formNotChecked(f.view) : cleanHeadline(reps));
  final line = referenceLine(f, profile);
  return SetAnalysis(
    exercise: exercise,
    kind: AnalysisKind.reps,
    view: f.view,
    cmPerPixel: f.cmPerPixel,
    duration: f.duration,
    score: reps.isEmpty ? 0 : (reps.fold(0, (s, r) => s + r.score) / reps.length).round(),
    reps: reps,
    checks: infos,
    headline: headline,
    notes: [...f.notes, if (walked > 0 && reps.isNotEmpty) _walkedNote],
    phaseNames: profile.phases,
    pointLabel: profile.point.label,
    eccentric: profile.eccentric,
    series: AnalysisSeries(
      times: f.times,
      poses: f.poses,
      imageSize: f.imageSize,
      pointAt: point.at,
      pointHeight: point.height,
      heightUnit: point.heightUnit,
      speed: point.speed,
      rising: point.rising,
      phaseAt: phaseAt,
      repAt: repAt,
      live: liveReadings(f, profile, point),
      referenceY: line.y,
      referenceX: line.x,
    ),
  );
}
