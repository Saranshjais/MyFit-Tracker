import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:myfit_tracker/features/form_coach/engine/form_program.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose_view.dart';
import 'package:myfit_tracker/features/form_coach/programs/form_programs.dart';

import '../../helpers/pose_bodies.dart';

/// Checks whose verdict depends on the order of movement, so no single
/// number describes them.
const unmeasured = {'legs_first'};

double _rad(double d) => d * math.pi / 180;

/// Facing the phone with arms placed by angle from hanging down: [upper] for
/// the upper arm, [fore] for the forearm (both outwards from the body), and
/// the shoulders raised by [shrug] pixels.
Map<Joint, Landmark> frontArms(
  Map<Joint, Landmark> base, {
  required (double, double) left,
  required (double, double) right,
  double shrug = 0,
}) {
  final out = Map.of(base);
  void arm(SideJoints s, double dir, (double, double) a) {
    final sh = base[s.shoulder]!;
    final shoulder = Landmark(sh.x, sh.y - shrug);
    final elbow = Landmark(shoulder.x + dir * math.sin(_rad(a.$1)) * 120, shoulder.y + math.cos(_rad(a.$1)) * 120);
    final wrist = Landmark(elbow.x + dir * math.sin(_rad(a.$2)) * 110, elbow.y + math.cos(_rad(a.$2)) * 110);
    out[s.shoulder] = shoulder;
    out[s.elbow] = elbow;
    out[s.wrist] = wrist;
  }

  arm(SideJoints.left, 1, left);
  arm(SideJoints.right, -1, right);
  return out;
}

List<Map<Joint, Landmark>> sideSamples() => [
  for (final shin in <double>[5.0, 30])
    for (final thigh in <double>[0.0, 45, 90])
      for (final torso in <double>[-30.0, 5, 40, 80])
        for (final upperArm in <double>[0.0, 60, 150])
          for (final forearm in <double>[0.0, 90, 150])
            for (final heelLift in <double>[0.0, 25])
              sideBody(
                shin: shin,
                thigh: thigh,
                torso: torso,
                upperArm: upperArm,
                forearm: forearm,
                heelLift: heelLift,
              ),
  for (final hipDrop in <double>[-80.0, -40, 0, 40, 80])
    for (final bend in <double>[0.0, 60]) plankBody(hipDrop: hipDrop, elbowBend: bend),
];

List<Map<Joint, Landmark>> frontSamples() {
  const arms = [(0.0, 0.0), (45.0, 45.0), (90.0, 90.0), (90.0, 180.0), (170.0, 175.0), (60.0, 140.0), (110.0, 110.0)];
  return [
    for (final drop in <double>[0.0, 200])
      for (final cave in <double>[-20.0, 0, 30])
        for (final a in arms)
          for (final b in [arms.first, arms[2], arms[4]])
            for (final shrug in <double>[0.0, 30])
              frontArms(
                frontBody(drop: drop, cave: cave),
                left: a,
                right: b,
                shrug: shrug,
              ),
  ];
}

PoseView _pose(Map<Joint, Landmark> body, CameraView view, Baseline baseline) => PoseView(
  PoseFrame(landmarks: body, imageSize: poseImageSize, time: Duration.zero),
  view: view,
  baseline: baseline,
);

Baseline _baselineFor(CameraView view) {
  final side = PoseView(PoseFrame(landmarks: sideBody(), imageSize: poseImageSize, time: Duration.zero));
  final front = PoseView(PoseFrame(landmarks: frontBody(), imageSize: poseImageSize, time: Duration.zero));
  return view == CameraView.front
      ? Baseline(neck: front.neck)
      : Baseline(footTilt: side.footTilt, shoulderTurn: side.shoulderWidth);
}

void main() {
  test('every check has a two-language label', () {
    for (final program in allFormPrograms) {
      for (final c in program.checks) {
        final where = '${program.exercise} / ${c.id}';
        expect(c.label, isNotNull, reason: where);
        expect(c.label!.en.trim(), isNotEmpty, reason: where);
        expect(c.label!.hi.trim(), isNotEmpty, reason: where);
        expect(c.label!.en, isNot(c.cue.en), reason: '$where: the label names what good looks like, not the fix');
      }
    }
  });

  test('every check has a measure and target', () {
    for (final program in allFormPrograms) {
      for (final c in program.checks) {
        if (unmeasured.contains(c.id)) continue;
        final where = '${program.exercise} / ${c.id}';
        expect(c.measure, isNotNull, reason: where);
        expect(c.target, isNotNull, reason: where);
        expect(c.target!.atLeast != null || c.target!.atMost != null, isTrue, reason: where);
      }
    }
  });

  test('check ids are unique within a program', () {
    for (final program in allFormPrograms) {
      final ids = program.checks.map((c) => c.id).toList();
      expect(ids.toSet().length, ids.length, reason: program.exercise);
    }
  });

  test('targets agree with tests on sample bodies', () {
    final samples = {CameraView.side: sideSamples(), CameraView.front: frontSamples()};
    var compared = 0;
    for (final program in allFormPrograms) {
      for (final view in program.views) {
        final baseline = _baselineFor(view);
        final poses = [for (final b in samples[view]!) _pose(b, view, baseline)];
        for (final c in program.checksFor(view)) {
          if (c.isTempo || c.measure == null || c.target == null) continue;
          var checkedThis = 0;
          for (var i = 0; i < poses.length; i++) {
            final p = poses[i];
            // Rep stats over a short run of poses, for per-rep checks.
            final window = poses.sublist(i, math.min(poses.length, i + 3));
            final stats = <String, ({double min, double max})>{};
            for (final m in program.metrics.entries) {
              final values = window.map(m.value).where((v) => !v.isNaN).toList();
              if (values.isEmpty) continue;
              stats[m.key] = (min: values.reduce(math.min), max: values.reduce(math.max));
            }
            for (final direction in [-1, 0, 1]) {
              final motion = Motion(speed: 100, direction: direction, stats: stats);
              final m = c.measure!(p, motion);
              if (m == null) continue;
              final faulted = c.test(p, motion) != null;
              expect(
                !faulted,
                c.target!.accepts(m.value),
                reason:
                    '${program.exercise} / ${c.id} ($view, sample $i, direction $direction): '
                    'measured ${m.value} ${m.unit.name}, target ≥${c.target!.atLeast} ≤${c.target!.atMost}, '
                    'test ${faulted ? 'failed' : 'passed'}',
              );
              compared++;
              checkedThis++;
            }
          }
          expect(checkedThis, greaterThan(0), reason: '${program.exercise} / ${c.id} ($view) was never measured');
        }
      }
    }
    expect(compared, greaterThan(1000));
  });

  test('a curl that stops short reports the elbow angle against the target', () {
    final curl = allFormPrograms.firstWhere((p) => p.exercise == 'Barbell Curl');
    final top = curl.checks.firstWhere((c) => c.id == 'top');
    final baseline = _baselineFor(CameraView.side);
    final full = _pose(sideBody(forearm: 150), CameraView.side, baseline);
    final half = _pose(sideBody(forearm: 60), CameraView.side, baseline);
    expect(top.target!.atMost, 75);
    expect(top.measure!(full, Motion.none)!.value, closeTo(30, 1));
    expect(top.measure!(half, Motion.none)!.value, closeTo(120, 1));
    expect(top.test(half, Motion.none), isNotNull);
  });
}
