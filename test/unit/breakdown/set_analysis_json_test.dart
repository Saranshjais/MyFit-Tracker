import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:myfit_tracker/features/form_coach/analysis/set_analysis.dart';
import 'package:myfit_tracker/features/form_coach/analysis/set_analyzer.dart';
import 'package:myfit_tracker/features/form_coach/engine/analysis_profile.dart';
import 'package:myfit_tracker/features/form_coach/programs/form_programs.dart';

import '../../helpers/pose_bodies.dart';
import '../../helpers/set_tracks.dart';

void main() {
  test('json round trip', () {
    final a = analyzeSet(
      exercise: 'Barbell Curl',
      program: allFormPrograms.firstWhere((p) => p.exercise == 'Barbell Curl'),
      track: curlTrack(reps: [for (var i = 0; i < 3; i++) const CurlRep(lowerS: 0.6)]),
      heightCm: 175,
    );
    final b = SetAnalysis.fromJson(jsonDecode(jsonEncode(a.toJson())) as Map<String, Object?>);
    expect(b.series, isNull);
    expect(b.exercise, a.exercise);
    expect(b.kind, a.kind);
    expect(b.view, a.view);
    expect(b.score, a.score);
    expect(b.cmPerPixel, a.cmPerPixel);
    expect(b.duration, a.duration);
    expect(b.headline.en, a.headline.en);
    expect(b.headline.hi, a.headline.hi);
    expect(b.notes.map((n) => n.en), a.notes.map((n) => n.en));
    expect(b.phaseNames[MovePhase.back]!.hi, a.phaseNames[MovePhase.back]!.hi);
    expect(b.pointLabel.en, a.pointLabel.en);
    expect(b.eccentric, a.eccentric);
    expect(b.reps, hasLength(a.reps.length));
    for (var i = 0; i < a.reps.length; i++) {
      final ra = a.reps[i], rb = b.reps[i];
      expect(rb.score, ra.score);
      expect(rb.start, ra.start);
      expect(rb.workAt, ra.workAt);
      expect(rb.phaseTimes, ra.phaseTimes);
      expect(rb.peakSpeed, ra.peakSpeed);
      expect(rb.speedVsFirst, ra.speedVsFirst);
      expect(rb.checks.map((c) => (c.id, c.status, c.value)), ra.checks.map((c) => (c.id, c.status, c.value)));
    }
    expect(
      b.checks.map((c) => (c.id, c.unit, c.atLeast, c.atMost, c.label.en, c.cue.hi, c.priority)),
      a.checks.map((c) => (c.id, c.unit, c.atLeast, c.atMost, c.label.en, c.cue.hi, c.priority)),
    );
  });

  test('holds keep their hold time and good-form share', () {
    final a = analyzeSet(
      exercise: 'Plank',
      program: allFormPrograms.firstWhere((p) => p.exercise == 'Plank'),
      track: trackOf([for (var i = 0; i < 400; i++) plankBody()]),
      heightCm: 175,
    );
    final b = SetAnalysis.fromJson(jsonDecode(jsonEncode(a.toJson())) as Map<String, Object?>);
    expect(b.holdTime, a.holdTime);
    expect(b.goodFormShare, a.goodFormShare);
    expect(b.kind, AnalysisKind.hold);
    expect(b.reps.first.check('hip_sag')!.status, CheckStatus.passed);
  });
}
