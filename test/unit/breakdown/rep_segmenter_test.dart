import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:myfit_tracker/features/form_coach/analysis/rep_segmenter.dart';
import 'package:myfit_tracker/features/form_coach/engine/analysis_profile.dart';

/// A signal sampled every [gapMs] (or alternating [gapsMs]) milliseconds:
/// [rest] seconds at 0, then for each rep a smooth rise to [amp] over `up`
/// seconds, a hold, a smooth fall over `down` seconds and [rest] seconds at 0.
({List<double?> values, List<Duration> times}) signal(
  List<(double up, double hold, double down)> reps, {
  double rest = 0.5,
  double amp = 90,
  double start = 0,
  List<int> gapsMs = const [33],
}) {
  double ease(double f) => (1 - math.cos(math.pi * f)) / 2;
  final pieces = <(double seconds, double Function(double f))>[
    (rest, (_) => start),
    for (final r in reps) ...[
      (r.$1, (f) => start + (amp - start) * ease(f)),
      (r.$2, (_) => amp),
      (r.$3, (f) => amp - amp * ease(f)),
      (rest, (_) => 0),
    ],
  ];
  final total = pieces.fold(0.0, (s, p) => s + p.$1);
  final values = <double?>[], times = <Duration>[];
  var tMs = 0, k = 0;
  while (tMs / 1000 <= total) {
    var t = tMs / 1000;
    var v = 0.0;
    for (final p in pieces) {
      if (t <= p.$1) {
        v = p.$2(p.$1 == 0 ? 1 : t / p.$1);
        break;
      }
      t -= p.$1;
    }
    values.add(v);
    times.add(Duration(milliseconds: tMs));
    tMs += gapsMs[k++ % gapsMs.length];
  }
  return (values: values, times: times);
}

List<RepWindow> reps(({List<double?> values, List<Duration> times}) s, {double minRange = 30}) =>
    segmentReps(values: s.values, times: s.times, workIsLower: false, minRange: minRange);

double seconds(RepWindow r, MovePhase phase, List<Duration> times) => r.phaseTime(phase, times).inMilliseconds / 1000;

void main() {
  test('three reps found', () {
    final s = signal([(1, 0.3, 1.5), (1, 0.3, 1.5), (1, 0.3, 1.5)]);
    final found = reps(s);
    expect(found, hasLength(3));
    for (final r in found) {
      expect(s.values[r.work], closeTo(90, 2));
      expect(r.range, closeTo(90, 2));
      expect(r.start, lessThan(r.work));
      expect(r.work, lessThan(r.end));
    }
  });

  test('work can be the lower end of the signal', () {
    final s = signal([(1, 0.3, 1.5), (1, 0.3, 1.5)]);
    final inverted = segmentReps(
      values: [for (final v in s.values) v == null ? null : 180 - v],
      times: s.times,
      workIsLower: true,
      minRange: 30,
    );
    expect(inverted, hasLength(2));
  });

  test('fidgeting is not a rep', () {
    expect(reps(signal([(1, 0.3, 1.5), (1, 0.3, 1.5)], amp: 20)), isEmpty);
  });

  test('starting at the work end counts the first rep', () {
    // Starts at the top, lowers, then does one more full rep.
    final s = signal([(1, 0.3, 1.5)], rest: 0.5);
    final top = [for (var i = 0; i < 15; i++) 90.0];
    final falling = [for (var i = 1; i <= 45; i++) 90 - 90 * (1 - math.cos(math.pi * i / 45)) / 2];
    final values = <double?>[...top, ...falling, ...s.values];
    final times = [for (var i = 0; i < values.length; i++) Duration(milliseconds: 33 * i)];
    final found = segmentReps(values: values, times: times, workIsLower: false, minRange: 30);
    expect(found, hasLength(2));
    expect(found.first.start, 0);
  });

  test('a video that starts mid-rep does not count that rep', () {
    // Starts just past the top, already on the way down, then one full rep.
    final s = signal([(1, 0.3, 1.5)], rest: 0.5);
    final falling = [for (var i = 1; i <= 45; i++) 90 - 90 * (1 - math.cos(math.pi * i / 45)) / 2];
    final values = <double?>[...falling, ...s.values];
    final times = [for (var i = 0; i < values.length; i++) Duration(milliseconds: 33 * i)];
    expect(segmentReps(values: values, times: times, workIsLower: false, minRange: 30), hasLength(1));
  });

  test('one short return in the middle keeps every rep', () {
    // 0 → 90 → 0 → 90 → 27 → 90 → 0 → 90 → 0: one return falls 30% short.
    double ease(double f) => (1 - math.cos(math.pi * f)) / 2;
    final values = <double?>[];
    void move(double from, double to, int frames) {
      for (var i = 1; i <= frames; i++) {
        values.add(from + (to - from) * ease(i / frames));
      }
    }

    void hold(double v, int frames) => values.addAll(List.filled(frames, v));
    hold(0, 15);
    for (final (top, bottom) in [(90.0, 0.0), (90.0, 27.0), (90.0, 0.0), (90.0, 0.0)]) {
      move(values.last!, top, 30);
      move(top, bottom, 45);
    }
    hold(0, 15);
    final times = [for (var i = 0; i < values.length; i++) Duration(milliseconds: 33 * i)];
    expect(segmentReps(values: values, times: times, workIsLower: false, minRange: 30), hasLength(4));
  });

  test('an unfinished last rep is dropped', () {
    final s = signal([(1, 0.3, 1.5), (1, 0.3, 1.5)]);
    final rise = [for (var i = 1; i <= 30; i++) 90 * (1 - math.cos(math.pi * i / 30)) / 2];
    final values = <double?>[...s.values, ...rise, ...List.filled(10, 90.0)];
    final times = [for (var i = 0; i < values.length; i++) Duration(milliseconds: 33 * i)];
    expect(segmentReps(values: values, times: times, workIsLower: false, minRange: 30), hasLength(2));
  });

  test('gaps longer than 0.3 s split the signal', () {
    final s = signal([(1, 0.3, 1.5), (1, 0.3, 1.5), (1, 0.3, 1.5)]);
    final values = [...s.values];
    final second = reps(s)[1];
    // 0.5 s without a person in the middle of rep 2.
    final mid = (second.start + second.work) ~/ 2;
    for (var i = mid; i < mid + 15; i++) {
      values[i] = null;
    }
    final found = segmentReps(values: values, times: s.times, workIsLower: false, minRange: 30);
    expect(found, hasLength(2));
    expect(found.every((r) => r.end < mid || r.start > mid + 15), isTrue);
  });

  test('short gaps are bridged', () {
    final s = signal([(1, 0.3, 1.5), (1, 0.3, 1.5)]);
    final values = [...s.values];
    values[40] = null;
    values[41] = null;
    expect(segmentReps(values: values, times: s.times, workIsLower: false, minRange: 30), hasLength(2));
  });

  test('phase durations', () {
    final s = signal([(1.0, 0.5, 2.0)], rest: 0.8);
    final r = reps(s).single;
    expect(seconds(r, MovePhase.toWork, s.times), inInclusiveRange(0.85, 1.1));
    expect(seconds(r, MovePhase.workPause, s.times), inInclusiveRange(0.4, 0.75));
    expect(seconds(r, MovePhase.back, s.times), inInclusiveRange(1.75, 2.1));
    expect(seconds(r, MovePhase.restPause, s.times), inInclusiveRange(0.6, 1.0));
  });

  test('irregular timestamps give phase times in seconds', () {
    final s = signal([(1.0, 0.5, 2.0)], rest: 0.8, gapsMs: const [20, 46]);
    final r = reps(s).single;
    expect(seconds(r, MovePhase.toWork, s.times), inInclusiveRange(0.85, 1.1));
    expect(seconds(r, MovePhase.back, s.times), inInclusiveRange(1.75, 2.1));
  });

  test('pivots alternate between rest and work', () {
    final s = signal([(1, 0.3, 1.5), (1, 0.3, 1.5)]);
    final pivots = findPivots(values: s.values, times: s.times, workIsLower: false, minRange: 30);
    expect(pivots.map((p) => p.isWork).toList(), [false, true, false, true, false]);
  });
}
