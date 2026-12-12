import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../engine/analysis_profile.dart';

/// A turning point of the main movement: the deepest/highest point of a rep
/// ([isWork]) or the start position.
@immutable
class Pivot {
  const Pivot(this.index, this.isWork);
  final int index;
  final bool isWork;

  @override
  String toString() => 'Pivot($index, ${isWork ? 'work' : 'rest'})';
}

/// One rep: frame indices of where it starts, turns and ends, with its
/// phases as `[from, to)` frame ranges.
@immutable
class RepWindow {
  const RepWindow({
    required this.start,
    required this.work,
    required this.end,
    required this.range,
    required this.phases,
  });
  final int start;
  final int work;
  final int end;

  /// How far the movement went, in the driver's units.
  final double range;
  final Map<MovePhase, (int, int)> phases;

  Duration phaseTime(MovePhase phase, List<Duration> times) {
    final (from, to) = phases[phase]!;
    return times[to] - times[from];
  }

  /// First frame after the rep has finished moving back.
  int get finish => phases[MovePhase.back]!.$2;
}

/// Gaps without a person up to this long are bridged; longer ones split the
/// set, so no rep is counted across them.
const _maxGap = Duration(milliseconds: 300);

/// Moving slower than this share of the phase's top speed counts as still.
const _stillShare = 0.1;

/// A still frame only ends or starts a phase this close (share of the range)
/// to the turning point, so a stall halfway doesn't split a phase.
const _nearEnd = 0.25;

/// A continuous stretch of the signal, gaps filled.
class _Run {
  _Run(this.from, this.y);
  final int from;
  final List<double> y;
  int get to => from + y.length - 1;
}

List<_Run> _runs(List<double?> values, List<Duration> times, bool workIsLower) {
  final runs = <_Run>[];
  List<double>? current;
  var currentFrom = 0;
  int? lastSeen;
  for (var i = 0; i < values.length; i++) {
    final v = values[i];
    if (v == null || v.isNaN) continue;
    final y = workIsLower ? -v : v;
    if (current != null && lastSeen != null && i - lastSeen > 1) {
      if (times[i] - times[lastSeen] <= _maxGap) {
        // Bridge a short gap with a straight line.
        final y0 = current.last;
        for (var k = lastSeen + 1; k < i; k++) {
          final f = (times[k] - times[lastSeen]).inMicroseconds / (times[i] - times[lastSeen]).inMicroseconds;
          current.add(y0 + (y - y0) * f);
        }
      } else {
        runs.add(_Run(currentFrom, current));
        current = null;
      }
    }
    if (current == null) {
      current = [];
      currentFrom = i;
    }
    current.add(y);
    lastSeen = i;
  }
  if (current != null) runs.add(_Run(currentFrom, current));
  return runs;
}

/// Turning points of one run, as indices into the run.
List<Pivot> _zigzag(List<double> y, double minRange) {
  final pivots = <Pivot>[];
  if (y.length < 2) return pivots;
  var trend = 0; // +1 moving towards work, −1 back.
  var minI = 0, maxI = 0, ext = 0;
  for (var i = 1; i < y.length; i++) {
    switch (trend) {
      case 0:
        if (y[i] < y[minI]) minI = i;
        if (y[i] > y[maxI]) maxI = i;
        if (y[i] - y[minI] >= minRange) {
          pivots.add(Pivot(minI, false));
          trend = 1;
          ext = i;
        } else if (y[maxI] - y[i] >= minRange) {
          pivots.add(Pivot(maxI, true));
          trend = -1;
          ext = i;
        }
      case 1:
        if (y[i] > y[ext]) {
          ext = i;
        } else if (y[ext] - y[i] >= minRange) {
          pivots.add(Pivot(ext, true));
          trend = -1;
          ext = i;
        }
      default:
        if (y[i] < y[ext]) {
          ext = i;
        } else if (y[i] - y[ext] >= minRange) {
          pivots.add(Pivot(ext, false));
          trend = 1;
          ext = i;
        }
    }
  }
  // The last extreme counts once it is far enough from the previous turn.
  if (trend != 0 && (y[ext] - y[pivots.last.index]).abs() >= minRange) {
    pivots.add(Pivot(ext, trend == 1));
  }
  return pivots;
}

/// Turning points of the main movement over a whole set. [values] has one
/// number per frame (null when the person wasn't seen); [minRange] is the
/// smallest movement that counts, so fidgeting is ignored.
List<Pivot> findPivots({
  required List<double?> values,
  required List<Duration> times,
  required bool workIsLower,
  required double minRange,
}) => [
  for (final run in _runs(values, times, workIsLower))
    for (final p in _zigzag(run.y, minRange)) Pivot(run.from + p.index, p.isWork),
];

/// The reps of a set: start position → deepest/highest point → back. A set
/// that starts at the work end (a deadlift from the floor) counts its first
/// rep from there; a last rep that never comes back is left out.
List<RepWindow> segmentReps({
  required List<double?> values,
  required List<Duration> times,
  required bool workIsLower,
  required double minRange,
}) {
  final reps = <RepWindow>[];
  final runs = _runs(values, times, workIsLower);
  for (final run in runs) {
    final pivots = _zigzag(run.y, minRange);
    final runTimes = times.sublist(run.from, run.to + 1);
    final v = _velocity(run.y, runTimes);
    for (var k = 0; k < pivots.length; k++) {
      if (!pivots[k].isWork) continue;
      final next = k + 1 < pivots.length ? pivots[k + 1] : null;
      if (next == null || next.isWork) continue;
      final prev = k > 0 ? pivots[k - 1] : null;
      if (prev != null && prev.isWork) continue;
      // Starting at the work end is a real first rep only at the start of
      // the set, and only when the person was holding there (a deadlift
      // set up on the floor). Otherwise the video began mid-rep.
      if (prev == null && (!identical(run, runs.first) || !_heldAtStart(run, runTimes, pivots[k].index, next.index))) {
        continue;
      }
      final s = prev?.index ?? pivots[k].index;
      final w = pivots[k].index, e = next.index;
      final y = run.y;
      final range = y[w] - math.min(y[s], y[e]);
      // A rep at the very start or end of a stretch of video that doesn't
      // start and end at about the same place was only partly seen (the
      // video or a gap began or ended mid-rep). Reps in the middle are whole
      // even when one return falls short.
      final atStartEdge = k - 1 == 0 && runTimes[s] - runTimes.first <= _edge;
      final atEndEdge = k + 1 == pivots.length - 1 && runTimes.last - runTimes[e] <= _edge;
      if (s != w && (atStartEdge || atEndEdge) && (y[s] - y[e]).abs() > _nearEnd * range) continue;
      final phases = _phases(y, v, s, w, e, range);
      reps.add(
        RepWindow(
          start: run.from + s,
          work: run.from + w,
          end: run.from + e,
          range: range,
          phases: {for (final p in phases.entries) p.key: (run.from + p.value.$1, run.from + p.value.$2)},
        ),
      );
    }
  }
  return reps;
}

/// A turning point this close to the start or end of a stretch of video may
/// be where the video (or a gap) cut in, not where the person turned.
const _edge = Duration(milliseconds: 200);

/// How long someone must hold the work position at the very start for a
/// rep starting there to count.
const _startHold = Duration(milliseconds: 300);

/// True when the run's first [_startHold] stays near the turning point [w]
/// (within a tenth of the way to [e]).
bool _heldAtStart(_Run run, List<Duration> times, int w, int e) {
  final y = run.y;
  final range = (y[w] - y[e]).abs();
  if (times.last - times.first < _startHold) return false;
  for (var i = 0; i < y.length && times[i] - times.first <= _startHold; i++) {
    if ((y[i] - y[w]).abs() > 0.1 * range) return false;
  }
  return true;
}

/// Units per second, by central difference.
List<double> _velocity(List<double> y, List<Duration> times) {
  final n = y.length;
  return [
    for (var i = 0; i < n; i++)
      () {
        final a = math.max(0, i - 1), b = math.min(n - 1, i + 1);
        final dt = (times[b] - times[a]).inMicroseconds / 1e6;
        return dt <= 0 ? 0.0 : (y[b] - y[a]) / dt;
      }(),
  ];
}

/// Splits rep (s → w → e) into its phases by speed: a phase ends where the
/// movement slows to under a tenth of its top speed near a turning point.
Map<MovePhase, (int, int)> _phases(List<double> y, List<double> v, int s, int w, int e, double range) {
  var a = s, b = w;
  if (w > s) {
    var pu = s;
    for (var i = s; i <= w; i++) {
      if (v[i] > v[pu]) pu = i;
    }
    final still = _stillShare * math.max(v[pu], 1e-9);
    for (var i = pu; i >= s; i--) {
      if (v[i] < still && y[i] <= y[s] + _nearEnd * range) {
        a = i;
        break;
      }
    }
    for (var i = pu; i <= w; i++) {
      if (v[i] < still && y[i] >= y[w] - _nearEnd * range) {
        b = i;
        break;
      }
    }
  }
  var pd = w;
  for (var i = w; i <= e; i++) {
    if (v[i] < v[pd]) pd = i;
  }
  final still = _stillShare * math.max(-v[pd], 1e-9);
  var c = w, d = e;
  for (var i = pd; i >= w; i--) {
    if (-v[i] < still && y[i] >= y[w] - _nearEnd * range) {
      c = i;
      break;
    }
  }
  for (var i = pd; i <= e; i++) {
    if (-v[i] < still && y[i] <= y[e] + _nearEnd * range) {
      d = i;
      break;
    }
  }
  c = math.max(c, b);
  d = math.max(d, c);
  return {MovePhase.restPause: (s, a), MovePhase.toWork: (a, b), MovePhase.workPause: (b, c), MovePhase.back: (c, d)};
}
