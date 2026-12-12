import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:myfit_tracker/features/form_coach/analysis/set_analysis.dart';
import 'package:myfit_tracker/features/form_coach/analysis/set_analyzer.dart';
import 'package:myfit_tracker/features/form_coach/engine/analysis_profile.dart';
import 'package:myfit_tracker/features/form_coach/engine/form_program.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose.dart';
import 'package:myfit_tracker/features/form_coach/programs/form_programs.dart';

import '../../helpers/pose_bodies.dart';
import '../../helpers/set_tracks.dart';

FormProgram _program(String name) => allFormPrograms.firstWhere((p) => p.exercise == name);

/// [seconds] of frames at about 30 a second, each built from its time.
List<Map<Joint, Landmark>> _timed(double seconds, Map<Joint, Landmark> Function(double t) body) => [
  for (var i = 0; i * 0.033 <= seconds; i++) body(i * 0.033),
];

/// Side-on runner whose ankles swap front and back [swaps] times a second.
Map<Joint, Landmark> _running(double t, {double swaps = 2.8}) {
  final body = sideBody(torso: 8);
  final swing = 80 * math.sin(math.pi * swaps * t);
  Landmark shift(Joint j, double dx) {
    final l = body[j]!;
    return Landmark(l.x + dx, l.y, z: l.z, likelihood: l.likelihood);
  }

  return {
    ...body,
    Joint.leftAnkle: shift(Joint.leftAnkle, swing),
    Joint.leftHeel: shift(Joint.leftHeel, swing),
    Joint.leftToe: shift(Joint.leftToe, swing),
    Joint.rightAnkle: shift(Joint.rightAnkle, -swing),
    Joint.rightHeel: shift(Joint.rightHeel, -swing),
    Joint.rightToe: shift(Joint.rightToe, -swing),
  };
}

void main() {
  test('plank hold with sagging hips', () {
    final bodies = _timed(30, (t) => plankBody(hipDrop: t >= 12 && t < 20 ? 70 : 0));
    final a = analyzeSet(exercise: 'Plank', program: _program('Plank'), track: trackOf(bodies), heightCm: 175);
    expect(a.kind, AnalysisKind.hold);
    expect(a.holdTime!.inMilliseconds / 1000, closeTo(30, 0.2));
    expect(a.goodFormShare!, closeTo(22 / 30, 0.03));
    expect(a.score, closeTo(73, 3));
    expect(a.reps, hasLength(3), reason: 'three 10-second blocks');
    expect(a.reps[1].check('hip_sag')!.status, CheckStatus.failed);
    expect(a.reps[0].check('hip_sag')!.status, CheckStatus.passed);
    expect(a.headline.en, startsWith('Hips are sagging'));
    expect(a.headline.en, endsWith('for 8 s of 30 s'));
    expect(a.checkInfo('hip_sag')!.unit, DisplayUnit.cm);
  });

  test('standing before and after a plank is not hold time', () {
    final bodies = [
      ..._timed(5, (_) => sideBody()),
      ..._timed(20, (_) => plankBody()),
      ..._timed(5, (_) => sideBody()),
    ];
    final a = analyzeSet(exercise: 'Plank', program: _program('Plank'), track: trackOf(bodies), heightCm: 175);
    expect(a.holdTime!.inMilliseconds / 1000, closeTo(20, 0.5));
    expect(a.goodFormShare, closeTo(1, 0.02));
  });

  test('a plank filmed from the front is not scored', () {
    final a = analyzeSet(
      exercise: 'Plank',
      program: _program('Plank'),
      track: trackOf(_timed(15, (_) => frontBody())),
      heightCm: 175,
    );
    expect(a.scored, isFalse);
    expect(a.headline.en, contains("form wasn't checked"));
    expect(a.notes.map((n) => n.en).any((n) => n.startsWith('Filmed from the front')), isTrue);
  });

  test('a clean plank', () {
    final a = analyzeSet(
      exercise: 'Plank',
      program: _program('Plank'),
      track: trackOf(_timed(20, (_) => plankBody())),
      heightCm: 175,
    );
    expect(a.score, 100);
    expect(a.goodFormShare, closeTo(1, 0.01));
    expect(a.headline.en, startsWith('Good form'));
  });

  test('treadmill cadence', () {
    final a = analyzeSet(
      exercise: 'Treadmill Run',
      program: _program('Treadmill Run'),
      track: trackOf(_timed(20, _running)),
      heightCm: 175,
    );
    expect(a.kind, AnalysisKind.cyclic);
    expect(a.cadence!, closeTo(168, 6));
    expect(a.reps, hasLength(2));
    expect(a.notes.map((n) => n.en), contains(startsWith('Cadence 1')));
    expect(a.score, 100);
  });

  test('cycling counts pedal strokes', () {
    final bodies = _timed(20, (t) => sideBody(shin: 10, thigh: 50 + 30 * math.sin(2 * math.pi * 1.5 * t)));
    final a = analyzeSet(exercise: 'Cycling', program: _program('Cycling'), track: trackOf(bodies), heightCm: 175);
    expect(a.cadence!, closeTo(90, 4));
  });

  test('custom exercise finds the moving joint', () {
    Map<Joint, Landmark> squat(double f) => sideBody(shin: 25 * f, thigh: 80 * f, torso: 5 + 30 * f);
    final a = analyzeSet(exercise: 'My Squat', program: null, track: trackOf(repBodies(squat, reps: 3)), heightCm: 175);
    expect(a.kind, AnalysisKind.reps);
    expect(a.reps, hasLength(3));
    expect(a.checks.map((c) => c.id).toSet(), {'range_kept', 'even_pace', 'controlled'});
    expect(a.notes.map((n) => n.en), contains(contains("doesn't know this exercise")));
    expect(a.score, 100);
    expect(a.phaseNames[MovePhase.toWork]!.en, 'Move');
    expect(a.series!.liveAt(0).first.value, isNotNull);
  });

  test('custom half rep fails range_kept', () {
    Map<Joint, Landmark> squat(double f) => sideBody(shin: 25 * f, thigh: 80 * f, torso: 5 + 30 * f);
    final a = analyzeSet(
      exercise: 'My Squat',
      program: null,
      track: trackOf(repBodies(squat, reps: 3, depths: [1, 1, 0.5])),
      heightCm: 175,
    );
    expect(a.reps, hasLength(3));
    expect(a.reps[2].check('range_kept')!.status, CheckStatus.failed);
    expect(a.reps[0].check('range_kept')!.status, CheckStatus.passed);
    expect(a.headline.en, contains('(rep 3)'));
  });
}
