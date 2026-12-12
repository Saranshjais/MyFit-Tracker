import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../engine/form_program.dart';
import '../engine/phrases.dart';
import '../engine/pose_view.dart';
import 'set_analysis.dart';

/// Turns measured values into what the user sees: torso lengths become
/// centimetres when the person's height is known, else a share of the torso.
@immutable
class UnitScale {
  const UnitScale(this.cmPerPixel, this.typicalTorsoPx);
  final double? cmPerPixel;

  /// Median torso length in the set, for converting targets.
  final double typicalTorsoPx;

  DisplayUnit unitOf(MeasureUnit u) => switch (u) {
    MeasureUnit.degrees => DisplayUnit.degrees,
    MeasureUnit.torso => cmPerPixel == null ? DisplayUnit.torsoPercent : DisplayUnit.cm,
    MeasureUnit.seconds => DisplayUnit.seconds,
    MeasureUnit.percent => DisplayUnit.percent,
    MeasureUnit.perMinute => DisplayUnit.perMinute,
  };

  /// [value] in [unit], shown in [unitOf]. Torso lengths use the torso of
  /// [pose] when given (the person may be nearer or further in that frame).
  double convert(double value, MeasureUnit unit, [PoseView? pose]) {
    if (unit != MeasureUnit.torso) return value;
    final cm = cmPerPixel;
    if (cm == null) return value * 100;
    return value * (pose?.torsoLength ?? typicalTorsoPx) * cm;
  }
}

/// Said when the joints a check needs weren't seen.
const notSeenReason = Phrase("Couldn't see this clearly", 'यह साफ़ नहीं दिखा');

/// A check fails when its fault lasts this long in a rep...
const faultTimeToFail = Duration(milliseconds: 500);

/// ...or, in reps shorter than [shortRep], this share of the rep.
const shortRepShare = 0.4;
const shortRep = Duration(milliseconds: 1250);

/// Frames of one rep (or block) and what is known about them.
@immutable
class RepFrames {
  const RepFrames({
    required this.poses,
    required this.times,
    required this.from,
    required this.to,
    required this.peak,
    required this.rest,
    required this.motion,
    required this.moving,
    required this.direction,
  });
  final List<PoseView?> poses;
  final List<Duration> times;

  /// Frames `[from, to)`.
  final int from;
  final int to;

  /// The deepest/highest frame and the frame back at the start position.
  final int peak;
  final int rest;

  /// Rep stats of the program's metrics, for per-rep checks.
  final Motion motion;
  final bool Function(int frame) moving;

  /// +1 moving into the work, −1 back, 0 still.
  final int Function(int frame) direction;

  Duration get duration => times[math.max(from, to - 1)] - times[from];
}

/// How a check went over one rep, and the unit its measure came in.
({CheckResult result, MeasureUnit? unit}) runCheck(FormCheck c, RepFrames rep, UnitScale scale) {
  switch (c.timing) {
    case CheckTiming.atPeak:
      return _atTurn(c, rep.poses[rep.peak], Motion.none, scale);
    case CheckTiming.atRest:
      return _atTurn(c, rep.poses[rep.rest], Motion.none, scale);
    case CheckTiming.perRep:
      return _atTurn(c, rep.poses[rep.rest], rep.motion, scale);
    case CheckTiming.always:
    case CheckTiming.whileMoving:
      return _overFrames(c, rep, scale);
  }
}

({CheckResult result, MeasureUnit? unit}) _atTurn(FormCheck c, PoseView? p, Motion motion, UnitScale scale) {
  if (p == null) return (result: CheckResult(c.id, CheckStatus.notChecked, reason: notSeenReason), unit: null);
  final faulted = c.test(p, motion) != null;
  final measureFn = c.measure;
  if (measureFn == null) {
    return (result: CheckResult(c.id, faulted ? CheckStatus.failed : CheckStatus.passed), unit: null);
  }
  final m = measureFn(p, motion);
  if (m == null) return (result: CheckResult(c.id, CheckStatus.notChecked, reason: notSeenReason), unit: null);
  return (
    result: CheckResult(
      c.id,
      faulted ? CheckStatus.failed : CheckStatus.passed,
      value: scale.convert(m.value, m.unit, p),
    ),
    unit: m.unit,
  );
}

({CheckResult result, MeasureUnit? unit}) _overFrames(FormCheck c, RepFrames rep, UnitScale scale) {
  var faultTime = Duration.zero;
  var seen = 0;
  MeasureUnit? unit;
  final values = <double>[], faultValues = <double>[];
  for (var i = rep.from; i < rep.to; i++) {
    final p = rep.poses[i];
    if (p == null) continue;
    final moving = rep.moving(i);
    if (c.timing == CheckTiming.whileMoving && !moving) continue;
    final motion = Motion(speed: moving ? 100 : 0, direction: rep.direction(i));
    double? value;
    if (c.measure != null) {
      final m = c.measure!(p, motion);
      if (m == null) continue;
      unit = m.unit;
      value = scale.convert(m.value, m.unit, p);
    }
    seen++;
    final faulted = c.test(p, motion) != null;
    final dt = i + 1 < rep.times.length ? rep.times[i + 1] - rep.times[i] : const Duration(milliseconds: 33);
    if (faulted) faultTime += dt > const Duration(milliseconds: 200) ? const Duration(milliseconds: 200) : dt;
    if (value != null) {
      values.add(value);
      if (faulted) faultValues.add(value);
    }
  }
  if (seen == 0) return (result: CheckResult(c.id, CheckStatus.notChecked, reason: notSeenReason), unit: unit);
  final limit = rep.duration < shortRep ? rep.duration * shortRepShare : faultTimeToFail;
  final failed = faultTime > Duration.zero && faultTime >= limit;
  final target = c.target;
  final shownTarget = target == null || unit == null
      ? null
      : CheckTarget(
          atLeast: target.atLeast == null ? null : scale.convert(target.atLeast!, unit),
          atMost: target.atMost == null ? null : scale.convert(target.atMost!, unit),
        );
  final value = failed && faultValues.isNotEmpty ? worstOf(faultValues, shownTarget) : _median(values);
  return (result: CheckResult(c.id, failed ? CheckStatus.failed : CheckStatus.passed, value: value), unit: unit);
}

/// The value furthest on the wrong side of [target]: the highest for an
/// upper limit, the lowest for a lower limit.
double? worstOf(List<double> values, CheckTarget? target) {
  if (values.isEmpty) return null;
  if (target == null) return _median(values);
  if (target.atMost != null && target.atLeast == null) return values.reduce(math.max);
  if (target.atLeast != null && target.atMost == null) return values.reduce(math.min);
  return values.reduce((a, b) => target.miss(a) >= target.miss(b) ? a : b);
}

double? _median(List<double> values) {
  if (values.isEmpty) return null;
  final s = [...values]..sort();
  return s[s.length ~/ 2];
}
