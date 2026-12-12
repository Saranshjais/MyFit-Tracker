import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:myfit_tracker/features/form_coach/analysis/set_analysis.dart';
import 'package:myfit_tracker/features/form_coach/analysis/set_analyzer.dart';
import 'package:myfit_tracker/features/form_coach/engine/analysis_profile.dart';
import 'package:myfit_tracker/features/form_coach/engine/form_program.dart';
import 'package:myfit_tracker/features/form_coach/engine/phrases.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose.dart';
import 'package:myfit_tracker/features/form_coach/programs/form_programs.dart';

import '../../helpers/pose_bodies.dart';
import '../../helpers/set_tracks.dart';

FormProgram _program(String name) => allFormPrograms.firstWhere((p) => p.exercise == name);

SetAnalysis _curls(List<CurlRep> reps, {double? height = 175}) => analyzeSet(
  exercise: 'Barbell Curl',
  program: _program('Barbell Curl'),
  track: curlTrack(reps: reps),
  heightCm: height,
);

CheckStatus _status(RepResult r, String id) => r.check(id)!.status;

/// A bent-over row seen side-on: the upper arm swings back and the elbow
/// bends as [f] goes from 0 to 1.
Map<Joint, Landmark> _row(double f) => sideBody(thigh: 15, torso: 60, upperArm: -70 * f, forearm: 0);

void main() {
  test('four clean curls', () {
    final a = _curls(const [CurlRep(), CurlRep(), CurlRep(), CurlRep()]);
    expect(a.kind, AnalysisKind.reps);
    expect(a.reps, hasLength(4));
    for (final r in a.reps) {
      expect(
        r.score,
        100,
        reason: 'rep ${r.number}: ${r.checks.where((c) => c.status == CheckStatus.failed).map((c) => c.id)}',
      );
    }
    expect(a.score, 100);
    expect(a.scored, isTrue);
    expect(a.headline.en, startsWith('Clean set.'));
    expect(a.headline.hi, isNotEmpty);
  });

  test('fast lowering is the headline', () {
    final a = _curls([for (var i = 0; i < 4; i++) const CurlRep(lowerS: 0.6)]);
    expect(a.reps, hasLength(4));
    for (final r in a.reps) {
      expect(_status(r, 'lowering_time'), CheckStatus.failed);
      expect(r.score, 94);
    }
    // Phase times are good to about a frame or two (±0.1 s) at 30 fps.
    expect(a.headline.en, matches(RegExp(r'^Lower slower: 0\.[5-7] s down, aim for 1\.5 to 3 s \(all reps\)$')));
    expect(a.headline.hi, contains('सेकंड'));
  });

  test('half reps', () {
    final a = _curls([for (var i = 0; i < 4; i++) const CurlRep(topForearm: 60)]);
    expect(a.reps, hasLength(4));
    for (final r in a.reps) {
      expect(_status(r, 'top'), CheckStatus.failed);
      expect(r.check('top')!.value, closeTo(120, 3));
      expect(r.score, 88);
    }
    expect(a.headline.en, startsWith('Curl all the way up'));
    expect(a.headline.en, contains('aim ≤ 75°'));
    expect(a.headline.en, contains('(all reps)'));
  });

  test('leaning back is a technique fault', () {
    final a = _curls(const [CurlRep(), CurlRep(torsoAtTop: -25), CurlRep(torsoAtTop: -25), CurlRep(torsoAtTop: -25)]);
    expect(_status(a.reps[0], 'lean_back'), CheckStatus.passed);
    for (final r in a.reps.skip(1)) {
      expect(_status(r, 'lean_back'), CheckStatus.failed);
      // Leaning back to lift is also swinging the torso.
      expect(_status(r, 'swing'), CheckStatus.failed);
    }
    expect(a.reps[1].score, 70);
    expect(a.headline.en, endsWith('(reps 2–4)'));
  });

  test('unseen joints are not checked, not passed', () {
    final bodies = [
      for (final b in repBodies(_row, reps: 3)) hide(b, {Joint.leftEar, Joint.rightEar}),
    ];
    final a = analyzeSet(
      exercise: 'Barbell Row',
      program: _program('Barbell Row'),
      track: trackOf(bodies),
      heightCm: 175,
    );
    expect(a.reps, hasLength(3));
    for (final r in a.reps) {
      expect(_status(r, 'back_flat'), CheckStatus.notChecked);
      expect(r.check('back_flat')!.reason, isNotNull);
    }
  });

  test('values carry units', () {
    final a = _curls(const [CurlRep(), CurlRep()]);
    final bottom = a.reps.first.check('bottom')!;
    expect(bottom.status, CheckStatus.passed);
    expect(bottom.value, greaterThanOrEqualTo(145));
    final info = a.checks.firstWhere((c) => c.id == 'bottom');
    expect(info.atLeast, 145);
    expect(info.unit, DisplayUnit.degrees);
    expect(info.label.en, 'Full stretch at the bottom');
    expect(a.checks.any((c) => c.id == 'tempo'), isFalse, reason: 'live speed checks are left out');
  });

  test('speed slows over the set', () {
    final a = _curls(const [CurlRep(liftS: 0.8), CurlRep(liftS: 0.9), CurlRep(liftS: 1.0), CurlRep(liftS: 1.2)]);
    expect(a.reps.first.speedVsFirst, 0);
    expect(a.reps.last.speedVsFirst!, lessThan(-0.1));
    for (final r in a.reps) {
      expect(r.peakSpeed!, inInclusiveRange(0.1, 5));
      expect(r.avgSpeedUp!, inInclusiveRange(0.05, r.peakSpeed!));
    }
    expect(a.cmPerPixel, isNotNull);
    expect(a.series!.heightUnit, DisplayUnit.cm);
  });

  test('detector jitter does not inflate the peak speed', () {
    const reps = [CurlRep(), CurlRep()];
    final clean = _curls(reps);
    final bodies = curlBodies(reps: reps);
    // Three frames per rep where the detector puts the wrist 60 px off (the
    // weight hiding it), then back.
    for (final r in clean.reps) {
      final at = clean.series!.frameAt(r.workAt! - const Duration(milliseconds: 400));
      for (var i = at; i < at + 3; i++) {
        final w = bodies[i][Joint.leftWrist]!;
        bodies[i] = {...bodies[i], Joint.leftWrist: Landmark(w.x + 60, w.y - 60, z: w.z, likelihood: w.likelihood)};
      }
    }
    final noisy = analyzeSet(
      exercise: 'Barbell Curl',
      program: _program('Barbell Curl'),
      track: trackOf(bodies),
      heightCm: 175,
    );
    for (var k = 0; k < clean.reps.length; k++) {
      // Without the filtering this glitch read about 75% fast.
      expect(noisy.reps[k].peakSpeed!, lessThan(clean.reps[k].peakSpeed! * 1.3), reason: 'rep ${k + 1}');
    }
  });

  test('detector jitter does not inflate the peak speed at 60 fps', () {
    const reps = [CurlRep(), CurlRep()];
    const gap = Duration(microseconds: 16667);
    final cleanBodies = curlBodies(reps: reps, fps: 60);
    final clean = analyzeSet(
      exercise: 'Barbell Curl',
      program: _program('Barbell Curl'),
      track: trackOf(cleanBodies, gap: gap),
      heightCm: 175,
    );
    final bodies = [...cleanBodies];
    // The same 100 ms slip as at 30 fps: six frames at 60 fps.
    for (final r in clean.reps) {
      final at = clean.series!.frameAt(r.workAt! - const Duration(milliseconds: 400));
      for (var i = at; i < at + 6; i++) {
        final w = bodies[i][Joint.leftWrist]!;
        bodies[i] = {...bodies[i], Joint.leftWrist: Landmark(w.x + 60, w.y - 60, z: w.z, likelihood: w.likelihood)};
      }
    }
    final noisy = analyzeSet(
      exercise: 'Barbell Curl',
      program: _program('Barbell Curl'),
      track: trackOf(bodies, gap: gap),
      heightCm: 175,
    );
    expect(noisy.reps, hasLength(2));
    for (var k = 0; k < clean.reps.length; k++) {
      expect(noisy.reps[k].peakSpeed!, lessThan(clean.reps[k].peakSpeed! * 1.3), reason: 'rep ${k + 1}');
    }
  });

  test('walking across the picture is not counted as reps', () {
    // Side-on walk: knees bend with each step while the body travels.
    final bodies = [
      for (var i = 0; i < 150; i++)
        () {
          final t = i * 0.033;
          final bend = (1 - math.cos(2 * math.pi * 1.2 * t)) / 2;
          final body = sideBody(shin: 35 * bend, thigh: 45 * bend);
          final dx = -400 + 7.0 * i;
          return {
            for (final e in body.entries)
              e.key: Landmark(e.value.x + dx, e.value.y, z: e.value.z, likelihood: e.value.likelihood),
          };
        }(),
    ];
    final a = analyzeSet(
      exercise: 'Walking Lunge',
      program: _program('Walking Lunge'),
      track: trackOf(bodies),
      heightCm: 175,
    );
    expect(a.reps, isEmpty);
    expect(a.headline.en, contains('in one spot'));
  });

  test('a rep seen from its turning point leaves out the phases before it', () {
    // Starts held at the top of a curl for a moment (like a deadlift set-up
    // on the floor), lowers, then one full curl.
    final top = [for (var i = 0; i < 20; i++) sideBody(forearm: 140)];
    final bodies = [
      ...top,
      ...curlBodies(reps: const [CurlRep()], restS: 0.6).skip(0),
    ];
    // Lower from the top to the start first.
    final lowering = [for (var i = 1; i <= 60; i++) sideBody(forearm: 140 * (1 + math.cos(math.pi * i / 60)) / 2)];
    final a = analyzeSet(
      exercise: 'Barbell Curl',
      program: _program('Barbell Curl'),
      track: trackOf([...top, ...lowering, ...bodies.skip(20)]),
      heightCm: 175,
    );
    expect(a.reps, hasLength(2));
    expect(a.reps.first.phaseTimes.containsKey(MovePhase.toWork), isFalse);
    expect(a.reps.first.phaseTimes.containsKey(MovePhase.back), isTrue);
    expect(a.reps.first.check('top')!.status, CheckStatus.passed);
  });

  test('without height values are torso percent and speed is null', () {
    final a = _curls(const [CurlRep(), CurlRep()], height: null);
    expect(a.cmPerPixel, isNull);
    expect(a.reps, hasLength(2));
    for (final r in a.reps) {
      expect(r.peakSpeed, isNull);
    }
    expect(a.series!.heightUnit, DisplayUnit.torsoPercent);
    expect(a.notes.map((n) => n.en), contains('Add your height in Profile to see centimetres and speed.'));
  });

  test('wrong view gives a note and notChecked', () {
    final bodies = repBodies((f) => frontCurlBody(140 * f), reps: 3);
    final a = analyzeSet(
      exercise: 'Barbell Curl',
      program: _program('Barbell Curl'),
      track: trackOf(bodies),
      heightCm: 175,
    );
    expect(a.view, CameraView.front);
    expect(a.notes.map((n) => n.en).any((n) => n.startsWith('Filmed from the front')), isTrue);
    expect(a.reps, hasLength(3));
    for (final r in a.reps) {
      expect(_status(r, 'lean_back'), CheckStatus.notChecked);
      expect(_status(r, 'elbows_pinned'), CheckStatus.notChecked);
      // Checks without a view of their own follow the exercise's views: an
      // elbow angle seen from the front would be wrong, not just rough.
      expect(_status(r, 'top'), CheckStatus.notChecked);
      expect(r.check('top')!.reason!.en, 'Needs a side-on video');
      // So is the timing: the angle changes differently seen from the front.
      expect(_status(r, 'lowering_time'), CheckStatus.notChecked);
    }
    expect(a.headline.en, isNot(startsWith('Clean set')));
    expect(a.headline.en, contains('side-on'));
    // Nothing about form was judged, so there is no score to show.
    expect(a.scored, isFalse);
    expect(a.reps.every((r) => !r.scored), isTrue);
  });

  test('no reps', () {
    final a = analyzeSet(
      exercise: 'Barbell Curl',
      program: _program('Barbell Curl'),
      track: trackOf([for (var i = 0; i < 60; i++) sideBody()]),
      heightCm: 175,
    );
    expect(a.reps, isEmpty);
    expect(a.score, 0);
    expect(a.headline.en, startsWith('No reps found'));
  });

  test('no person', () {
    final a = analyzeSet(
      exercise: 'Barbell Curl',
      program: _program('Barbell Curl'),
      track: trackOf([for (var i = 0; i < 30; i++) null]),
      heightCm: 175,
    );
    expect(a.reps, isEmpty);
    expect(a.score, 0);
    expect(a.headline.en, startsWith('No one was found'));
  });

  test('series follows the video', () {
    final a = _curls(const [CurlRep(), CurlRep()]);
    final s = a.series!;
    expect(s.frameAt(Duration.zero), 0);
    expect(s.frameAt(s.times[10] + const Duration(milliseconds: 5)), 10);
    expect(s.frameAt(const Duration(hours: 1)), s.times.length - 1);
    final work = s.frameAt(a.reps.first.workAt!);
    expect(s.repAt[work], 0);
    final live = s.liveAt(work);
    expect(live.first.label.en, 'Elbow');
    expect(live.first.unit, DisplayUnit.degrees);
    expect(live.first.value, closeTo(40, 5));
    expect(s.pointHeight[work], isNotNull);
  });

  test('phase names and times come with each rep', () {
    final a = _curls(const [CurlRep(liftS: 1, lowerS: 2)]);
    expect(a.phaseNames[MovePhase.toWork]!.en, 'Curl');
    final r = a.reps.single;
    expect(r.phaseTimes[MovePhase.back]!.inMilliseconds / 1000, inInclusiveRange(1.7, 2.1));
    expect(r.phaseTimes[MovePhase.toWork]!.inMilliseconds / 1000, inInclusiveRange(0.8, 1.1));
  });

  test('formatValue', () {
    expect(formatValue(112.4, DisplayUnit.degrees, CoachLanguage.english), '112°');
    expect(formatValue(3.44, DisplayUnit.cm, CoachLanguage.english), '3.4 cm');
    expect(formatValue(24.4, DisplayUnit.cm, CoachLanguage.english), '24 cm');
    expect(formatValue(0.94, DisplayUnit.seconds, CoachLanguage.english), '0.9 s');
    expect(formatValue(18.2, DisplayUnit.percent, CoachLanguage.english), '18%');
    expect(formatValue(18.2, DisplayUnit.torsoPercent, CoachLanguage.english), '18% of torso');
    expect(formatValue(18.2, DisplayUnit.torsoPercent, CoachLanguage.hindi), 'धड़ का 18%');
    expect(formatValue(164.2, DisplayUnit.perMinute, CoachLanguage.english), '164/min');
  });
}
