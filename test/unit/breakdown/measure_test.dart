import 'package:flutter_test/flutter_test.dart';
import 'package:myfit_tracker/features/form_coach/engine/form_program.dart';
import 'package:myfit_tracker/features/form_coach/engine/phrases.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose_view.dart';
import 'package:myfit_tracker/features/form_coach/programs/common_checks.dart';

import '../../helpers/pose_bodies.dart';

PoseView _view(Map<Joint, Landmark> body, {CameraView view = CameraView.side}) => PoseView(
  PoseFrame(landmarks: body, imageSize: poseImageSize, time: Duration.zero),
  view: view,
);

void main() {
  test('hipSag measures the hip drop in torso lengths', () {
    final p = _view(plankBody(hipDrop: 60));
    final check = hipSag();
    final m = check.measure!(p, Motion.none)!;
    expect(m.unit, MeasureUnit.torso);
    expect(m.value, closeTo(p.belowLine(p.near.hip, p.near.shoulder, p.near.ankle), 1e-9));
    expect(m.value, greaterThan(0.15));
    expect(check.target!.atMost, 0.15);
  });

  test('rangeCheck carries its value and target', () {
    final p = _view(sideBody(upperArm: 0, forearm: 120));
    final check = rangeCheck(
      id: 't',
      label: const Phrase('a', 'b'),
      cue: const Phrase('c', 'd'),
      timing: CheckTiming.atPeak,
      value: (p) => p.elbowAngle(),
      atMost: 75,
      joints: (p) => {p.near.elbow},
    );
    final m = check.measure!(p, Motion.none)!;
    expect(m.value, closeTo(p.elbowAngle(), 1e-9));
    expect(m.unit, MeasureUnit.degrees);
    expect(check.target!.atMost, 75);
    expect(check.target!.atLeast, isNull);
  });

  test('unitScale converts the measure', () {
    final p = _view(sideBody());
    final check = rangeCheck(
      id: 't',
      label: const Phrase('a', 'b'),
      cue: const Phrase('c', 'd'),
      timing: CheckTiming.atPeak,
      value: (_) => 40,
      atLeast: 35,
      unit: MeasureUnit.torso,
      unitScale: 0.01,
      joints: (_) => {},
    );
    expect(check.target!.atLeast, closeTo(0.35, 1e-12));
    expect(check.measure!(p, Motion.none)!.value, closeTo(0.4, 1e-12));
    expect(check.measure!(p, Motion.none)!.unit, MeasureUnit.torso);
  });

  test('headInLine is unmeasured when the ear is unseen', () {
    final body = sideBody();
    final hidden = {
      ...body,
      Joint.leftEar: Landmark(body[Joint.leftEar]!.x, body[Joint.leftEar]!.y, likelihood: 0),
      Joint.rightEar: Landmark(body[Joint.rightEar]!.x, body[Joint.rightEar]!.y, likelihood: 0),
    };
    expect(headInLine().measure!(_view(hidden), Motion.none), isNull);
    expect(headInLine().measure!(_view(body), Motion.none), isNotNull);
  });

  test('tempo checks are flagged', () {
    expect(tempo(maxSpeed: 300, direction: -1, joints: (_) => {}).isTempo, isTrue);
    expect(leanBack().isTempo, isFalse);
  });

  test('helpers have default labels', () {
    expect(leanBack().label!.en, 'Not leaning back');
    expect(leanBack().label!.hi, isNotEmpty);
    expect(hipSag().label!.en, 'Hips in line');
    expect(leanBack(label: const Phrase('x', 'y')).label!.en, 'x');
  });

  test('noSwing measures the lean range of the rep', () {
    final check = noSwing(maxRange: 12);
    final m = check.measure!(_view(sideBody()), const Motion(stats: {'lean': (min: 2, max: 20)}))!;
    expect(m.value, 18);
    expect(m.unit, MeasureUnit.degrees);
    expect(check.target!.atMost, 12);
  });
}
