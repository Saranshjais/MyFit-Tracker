import 'package:flutter_test/flutter_test.dart';
import 'package:myfit_tracker/features/form_coach/engine/analysis_profile.dart';
import 'package:myfit_tracker/features/form_coach/engine/form_program.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose_view.dart';
import 'package:myfit_tracker/features/form_coach/programs/form_programs.dart';

import '../../helpers/pose_bodies.dart';

FormProgram _program(String name) => allFormPrograms.firstWhere((p) => p.exercise == name);

void main() {
  test('every program has a profile', () {
    expect(allFormPrograms, hasLength(53));
    for (final p in allFormPrograms) {
      expect(p.analysis, isNotNull, reason: p.exercise);
    }
  });

  test('kinds', () {
    const holds = {'Plank', 'Side Plank'};
    const cyclic = {'Treadmill Run', 'Brisk Walk', 'Jump Rope', 'Cycling', 'Rowing Machine'};
    for (final p in allFormPrograms) {
      final expected = holds.contains(p.exercise)
          ? AnalysisKind.hold
          : cyclic.contains(p.exercise)
          ? AnalysisKind.cyclic
          : AnalysisKind.reps;
      expect(p.analysis!.kind, expected, reason: p.exercise);
    }
  });

  test('reps and cyclic programs can be segmented', () {
    for (final p in allFormPrograms) {
      if (p.analysis!.kind == AnalysisKind.hold) continue;
      expect(p.driver != null || p.analysis!.cycle != null, isTrue, reason: p.exercise);
    }
  });

  test('phase names complete', () {
    for (final p in allFormPrograms) {
      if (p.analysis!.kind != AnalysisKind.reps) continue;
      for (final phase in MovePhase.values) {
        final name = p.analysis!.phases[phase];
        expect(name, isNotNull, reason: '${p.exercise} $phase');
        expect(name!.en.trim(), isNotEmpty, reason: '${p.exercise} $phase');
        expect(name.hi.trim(), isNotEmpty, reason: '${p.exercise} $phase');
      }
    }
  });

  test('tempo only with an eccentric', () {
    for (final p in allFormPrograms) {
      final a = p.analysis!;
      if (a.tempo != null) {
        expect(a.eccentric, isNotNull, reason: p.exercise);
        expect(a.tempo!.min, lessThan(a.tempo!.max), reason: p.exercise);
        expect(a.slowerCue, isNotNull, reason: p.exercise);
      }
    }
    for (final name in ['Kettlebell Swing', 'Burpee', 'Russian Twist']) {
      expect(_program(name).analysis!.tempo, isNull, reason: name);
    }
    expect(_program('Barbell Curl').analysis!.tempo!.min, 1.5);
    expect(_program('Barbell Curl').analysis!.tempo!.max, 3);
    expect(_program('Deadlift').analysis!.tempo!.min, 1);
  });

  test('eccentric direction', () {
    for (final name in ['Skull Crusher', 'Squat', 'Bench Press', 'Push-up', 'Romanian Deadlift']) {
      expect(_program(name).analysis!.eccentric, MovePhase.toWork, reason: name);
    }
    for (final name in ['Barbell Curl', 'Barbell Row', 'Triceps Pushdown', 'Pull-up', 'Lateral Raise', 'Hip Thrust']) {
      expect(_program(name).analysis!.eccentric, MovePhase.back, reason: name);
    }
  });

  test('tracked point is a seen joint', () {
    for (final program in allFormPrograms) {
      final body = program.view == CameraView.front ? frontBody() : sideBody();
      final p = PoseView(
        PoseFrame(landmarks: body, imageSize: poseImageSize, time: Duration.zero),
        view: program.view,
      );
      final joints = program.analysis!.point.joints(p);
      expect(joints, isNotEmpty, reason: program.exercise);
      for (final j in joints) {
        expect(p.sees(j), isTrue, reason: '${program.exercise}: $j');
      }
      final at = program.analysis!.point.at(p);
      expect(at.dx.isFinite && at.dy.isFinite, isTrue, reason: program.exercise);
    }
  });

  test('live values start with the main movement and give numbers', () {
    for (final program in allFormPrograms) {
      final live = program.analysis!.live;
      expect(live, isNotEmpty, reason: program.exercise);
      final body = program.view == CameraView.front ? frontBody() : sideBody();
      final p = PoseView(
        PoseFrame(landmarks: body, imageSize: poseImageSize, time: Duration.zero),
        view: program.view,
      );
      expect(live.first.value(p, p), isNotNull, reason: program.exercise);
      expect(live.first.label.en, isNotEmpty);
    }
    expect(_program('Barbell Curl').analysis!.live.first.label.en, 'Elbow');
    expect(_program('Squat').analysis!.live.first.label.en, 'Knee');
  });
}
