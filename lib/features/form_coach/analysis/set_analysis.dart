import 'dart:ui' show Offset, Size;

import 'package:flutter/foundation.dart';

import '../engine/analysis_profile.dart';
import '../engine/phrases.dart';
import '../engine/pose.dart';
import '../engine/pose_view.dart';

/// How a number is shown to the user.
enum DisplayUnit {
  degrees,
  cm,
  seconds,
  percent,

  /// A distance as a share of the torso, used when the person's height (and
  /// so the centimetre scale) is unknown.
  torsoPercent,
  perMinute,
}

/// A value with its unit, as shown in a breakdown.
String formatValue(double v, DisplayUnit u, CoachLanguage lang) => switch (u) {
  DisplayUnit.degrees => '${v.round()}°',
  DisplayUnit.cm => '${v.abs() < 10 ? v.toStringAsFixed(1) : v.round()} cm',
  DisplayUnit.seconds => '${v.toStringAsFixed(1)} s',
  DisplayUnit.percent => '${v.round()}%',
  DisplayUnit.torsoPercent => lang == CoachLanguage.hindi ? 'धड़ का ${v.round()}%' : '${v.round()}% of torso',
  DisplayUnit.perMinute => '${v.round()}/min',
};

enum CheckStatus { passed, failed, notChecked }

/// One check of the exercise as it applies to the whole set.
@immutable
class CheckInfo {
  const CheckInfo({
    required this.id,
    required this.label,
    required this.cue,
    required this.priority,
    this.unit,
    this.atLeast,
    this.atMost,
  });
  final String id;

  /// What good looks like ("Full stretch at the bottom").
  final Phrase label;

  /// What to do when it fails.
  final Phrase cue;
  final int priority;

  /// Null when the check was never measured.
  final DisplayUnit? unit;

  /// Target, in [unit].
  final double? atLeast;
  final double? atMost;

  /// "≥ 145°" or "≤ 4.0 cm", or null without a target.
  String? targetText(CoachLanguage lang) {
    final u = unit;
    if (u == null) return null;
    if (atLeast != null && atMost != null) {
      return '${formatValue(atLeast!, u, lang)}–${formatValue(atMost!, u, lang)}';
    }
    if (atMost != null) return '≤ ${formatValue(atMost!, u, lang)}';
    if (atLeast != null) return '≥ ${formatValue(atLeast!, u, lang)}';
    return null;
  }
}

/// How one check went in one rep (or block).
@immutable
class CheckResult {
  const CheckResult(this.id, this.status, {this.value, this.reason});
  final String id;
  final CheckStatus status;

  /// The measured value in the check's [CheckInfo.unit]: the worst one seen
  /// when it failed, the typical one when it passed.
  final double? value;

  /// Why it couldn't be checked.
  final Phrase? reason;
}

/// One rep, or for holds and cardio one 10-second block.
@immutable
class RepResult {
  const RepResult({
    required this.number,
    required this.start,
    required this.end,
    required this.score,
    required this.checks,
    this.workAt,
    this.phaseTimes = const {},
    this.peakSpeed,
    this.avgSpeedUp,
    this.speedVsFirst,
  });

  /// 1-based.
  final int number;
  final Duration start;
  final Duration end;

  /// When the rep reached its deepest or highest point.
  final Duration? workAt;
  final int score;
  final Map<MovePhase, Duration> phaseTimes;

  /// Metres per second of the tracked point, when the scale is known.
  final double? peakSpeed;

  /// Average speed while lifting (the part that isn't the lowering).
  final double? avgSpeedUp;

  /// Peak speed compared with rep 1 (−0.09 = 9% slower).
  final double? speedVsFirst;
  final List<CheckResult> checks;

  CheckResult? check(String id) {
    for (final c in checks) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// At least one check could be judged, so [score] means something.
  bool get scored => checks.any((c) => c.status != CheckStatus.notChecked);
}

/// The one thing to fix, in both languages.
@immutable
class Headline {
  const Headline(this.en, this.hi);
  final String en;
  final String hi;
  String of(CoachLanguage l) => l == CoachLanguage.hindi ? hi : en;
}

/// A live value at one moment of the video.
@immutable
class LiveReading {
  const LiveReading({required this.label, required this.value, required this.unit, required this.joints});
  final Phrase label;
  final double? value;
  final DisplayUnit unit;

  /// Joints it is measured at, numbered on the video.
  final Set<Joint> joints;
}

/// Frame-by-frame data for playing the breakdown with the video. Kept in
/// memory only; saved breakdowns don't have it.
class AnalysisSeries {
  AnalysisSeries({
    required this.times,
    required this.poses,
    required this.imageSize,
    required this.pointAt,
    required this.pointHeight,
    required this.heightUnit,
    required this.speed,
    required this.rising,
    required this.phaseAt,
    required this.repAt,
    required this.live,
    this.referenceY,
    this.referenceX,
  });

  final List<Duration> times;

  /// Smoothed poses with the set's view and near side (null = nobody seen).
  final List<PoseView?> poses;

  /// Upright video picture size; poses are in its pixels.
  final Size imageSize;

  /// Where the tracked point is in each frame (null when not seen).
  final List<Offset?> pointAt;

  /// Height of the tracked point above its lowest point in the set.
  final List<double?> pointHeight;
  final DisplayUnit heightUnit;

  /// Metres per second of the tracked point (null without the scale).
  final List<double?> speed;

  /// True while the tracked point moves up the screen.
  final List<bool> rising;
  final List<MovePhase?> phaseAt;

  /// Index into the reps (or blocks) for each frame, or null between reps.
  final List<int?> repAt;

  /// Picture-pixel position of the dotted guide line: a level line at
  /// [referenceY] (hips at the start) or an upright one at [referenceX].
  final double? referenceY;
  final double? referenceX;

  /// Live values at a frame; see [liveAt].
  final List<LiveReading> Function(int frame) live;

  List<LiveReading> liveAt(int frame) => live(frame);

  /// The last frame at or before [t].
  int frameAt(Duration t) {
    if (times.isEmpty) return 0;
    var lo = 0, hi = times.length - 1;
    if (t <= times.first) return 0;
    if (t >= times.last) return hi;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (times[mid] <= t) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }
}

/// The breakdown of one recorded set.
class SetAnalysis {
  SetAnalysis({
    required this.exercise,
    required this.kind,
    required this.duration,
    required this.score,
    required this.reps,
    required this.checks,
    required this.headline,
    required this.notes,
    required this.phaseNames,
    required this.pointLabel,
    this.view,
    this.cmPerPixel,
    this.eccentric,
    this.cadence,
    this.holdTime,
    this.goodFormShare,
    this.series,
  });

  final String exercise;
  final AnalysisKind kind;
  final CameraView? view;

  /// Null when the person's height is unknown: distances are then shown as a
  /// share of the torso and speeds are left out.
  final double? cmPerPixel;
  final Duration duration;

  /// 0–100.
  final int score;

  /// Reps, or 10-second blocks for holds and cardio.
  final List<RepResult> reps;
  final List<CheckInfo> checks;
  final Headline headline;

  /// Limits and set-up problems, shown under the headline.
  final List<Phrase> notes;
  final Map<MovePhase, Phrase> phaseNames;

  /// What the height graph follows ("Hands").
  final Phrase pointLabel;
  final MovePhase? eccentric;

  /// Steps, strokes or jumps per minute (cardio).
  final double? cadence;

  /// Time held (holds).
  final Duration? holdTime;

  /// Share of the time without any fault (holds and cardio), 0–1.
  final double? goodFormShare;
  final AnalysisSeries? series;

  CheckInfo? checkInfo(String id) {
    for (final c in checks) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Some rep's checks could be judged, so [score] means something. Holds
  /// and cardio are scored on time in good form whenever there is a block.
  bool get scored => kind == AnalysisKind.reps ? reps.any((r) => r.scored) : reps.isNotEmpty;

  /// A saved breakdown (without the frame-by-frame series).
  factory SetAnalysis.fromJson(Map<String, Object?> json) => _fromJson(json);
}

// -----------------------------------------------------------------------------
// Saving: everything but the frame-by-frame series.

Map<String, String> _phrase(Phrase p) => {'en': p.en, 'hi': p.hi};
Phrase _readPhrase(Object? m) {
  final map = (m as Map?) ?? const {};
  return Phrase((map['en'] as String?) ?? '', (map['hi'] as String?) ?? '');
}

double? _double(Object? v) => (v as num?)?.toDouble();
Duration? _ms(Object? v) => v == null ? null : Duration(microseconds: ((v as num) * 1000).round());
num _toMs(Duration d) => d.inMicroseconds / 1000;

T? _byName<T extends Enum>(List<T> values, Object? name) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return null;
}

extension SetAnalysisJson on SetAnalysis {
  Map<String, Object?> toJson() => {
    'v': 1,
    'exercise': exercise,
    'kind': kind.name,
    'view': view?.name,
    'cmPerPixel': cmPerPixel,
    'durationMs': _toMs(duration),
    'score': score,
    'reps': [
      for (final r in reps)
        {
          'number': r.number,
          'startMs': _toMs(r.start),
          'endMs': _toMs(r.end),
          'workAtMs': r.workAt == null ? null : _toMs(r.workAt!),
          'score': r.score,
          'phases': {for (final e in r.phaseTimes.entries) e.key.name: _toMs(e.value)},
          'peakSpeed': r.peakSpeed,
          'avgSpeedUp': r.avgSpeedUp,
          'speedVsFirst': r.speedVsFirst,
          'checks': [
            for (final c in r.checks)
              {
                'id': c.id,
                'status': c.status.name,
                'value': c.value,
                'reason': c.reason == null ? null : _phrase(c.reason!),
              },
          ],
        },
    ],
    'checks': [
      for (final c in checks)
        {
          'id': c.id,
          'label': _phrase(c.label),
          'cue': _phrase(c.cue),
          'priority': c.priority,
          'unit': c.unit?.name,
          'atLeast': c.atLeast,
          'atMost': c.atMost,
        },
    ],
    'headline': {'en': headline.en, 'hi': headline.hi},
    'notes': [for (final n in notes) _phrase(n)],
    'phaseNames': {for (final e in phaseNames.entries) e.key.name: _phrase(e.value)},
    'pointLabel': _phrase(pointLabel),
    'eccentric': eccentric?.name,
    'cadence': cadence,
    'holdMs': holdTime == null ? null : _toMs(holdTime!),
    'goodFormShare': goodFormShare,
  };
}

SetAnalysis _fromJson(Map<String, Object?> m) {
  List<Map> list(Object? v) => ((v as List?) ?? const []).cast<Map>();
  return SetAnalysis(
    exercise: (m['exercise'] as String?) ?? '',
    kind: _byName(AnalysisKind.values, m['kind']) ?? AnalysisKind.reps,
    view: _byName(CameraView.values, m['view']),
    cmPerPixel: _double(m['cmPerPixel']),
    duration: _ms(m['durationMs']) ?? Duration.zero,
    score: (m['score'] as num?)?.toInt() ?? 0,
    reps: [
      for (final r in list(m['reps']))
        RepResult(
          number: (r['number'] as num).toInt(),
          start: _ms(r['startMs']) ?? Duration.zero,
          end: _ms(r['endMs']) ?? Duration.zero,
          workAt: _ms(r['workAtMs']),
          score: (r['score'] as num).toInt(),
          phaseTimes: {
            for (final e in ((r['phases'] as Map?) ?? const {}).entries)
              ?_byName(MovePhase.values, e.key): _ms(e.value)!,
          },
          peakSpeed: _double(r['peakSpeed']),
          avgSpeedUp: _double(r['avgSpeedUp']),
          speedVsFirst: _double(r['speedVsFirst']),
          checks: [
            for (final c in list(r['checks']))
              CheckResult(
                c['id'] as String,
                _byName(CheckStatus.values, c['status']) ?? CheckStatus.notChecked,
                value: _double(c['value']),
                reason: c['reason'] == null ? null : _readPhrase(c['reason']),
              ),
          ],
        ),
    ],
    checks: [
      for (final c in list(m['checks']))
        CheckInfo(
          id: c['id'] as String,
          label: _readPhrase(c['label']),
          cue: _readPhrase(c['cue']),
          priority: (c['priority'] as num?)?.toInt() ?? 4,
          unit: _byName(DisplayUnit.values, c['unit']),
          atLeast: _double(c['atLeast']),
          atMost: _double(c['atMost']),
        ),
    ],
    headline: () {
      final h = (m['headline'] as Map?) ?? const {};
      return Headline((h['en'] as String?) ?? '', (h['hi'] as String?) ?? '');
    }(),
    notes: [for (final n in list(m['notes'])) _readPhrase(n)],
    phaseNames: {
      for (final e in ((m['phaseNames'] as Map?) ?? const {}).entries)
        ?_byName(MovePhase.values, e.key): _readPhrase(e.value),
    },
    pointLabel: _readPhrase(m['pointLabel']),
    eccentric: _byName(MovePhase.values, m['eccentric']),
    cadence: _double(m['cadence']),
    holdTime: _ms(m['holdMs']),
    goodFormShare: _double(m['goodFormShare']),
  );
}
