import 'dart:convert';
import 'dart:io';

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:myfit_tracker/features/exercises/exercise.dart';
import 'package:myfit_tracker/features/form_coach/device/pose_camera.dart';
import 'package:myfit_tracker/features/form_coach/engine/coach_director.dart';
import 'package:myfit_tracker/features/form_coach/engine/form_analyzer.dart';
import 'package:myfit_tracker/features/form_coach/engine/form_program.dart';
import 'package:myfit_tracker/features/form_coach/engine/movement_tracker.dart';
import 'package:myfit_tracker/features/form_coach/engine/phrases.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose.dart';
import 'package:myfit_tracker/features/form_coach/engine/pose_view.dart';
import 'package:myfit_tracker/features/form_coach/programs/common_checks.dart';
import 'package:myfit_tracker/features/form_coach/programs/form_programs.dart';

import '../helpers/pose_bodies.dart';

/// Feeds frames through the analyzer and coach like the screen does.
class _Session {
  _Session(String exercise)
    : program = allFormPrograms.firstWhere((p) => p.exercise == exercise),
      analyzer = FormAnalyzer(allFormPrograms.firstWhere((p) => p.exercise == exercise)),
      director = CoachDirector(allFormPrograms.firstWhere((p) => p.exercise == exercise));

  final FormProgram program;
  final FormAnalyzer analyzer;
  final CoachDirector director;
  final spoken = <Phrase>[];
  final outputs = <CoachOutput>[];
  Duration t = Duration.zero;

  CoachOutput feed(Map<Joint, Landmark>? body, {int frames = 1}) {
    late CoachOutput out;
    for (var i = 0; i < frames; i++) {
      t += poseFrameGap;
      final a = analyzer.update(body == null ? null : PoseFrame(landmarks: body, imageSize: poseImageSize, time: t), t);
      out = director.update(a);
      if (out.say != null) spoken.add(out.say!);
      outputs.add(out);
    }
    return out;
  }

  /// Moves from one body to another over [frames] frames.
  void move(Map<Joint, Landmark> Function(double f) body, {int frames = 30}) {
    for (var i = 1; i <= frames; i++) {
      feed(body(i / frames));
    }
  }
}

Map<Joint, Landmark> _squatAt(double f, {required double depth}) =>
    sideBody(shin: lerp(5, 30, f), thigh: lerp(0, depth, f), torso: lerp(5, 35, f));

void _squatRep(_Session s, {required double depth}) {
  s.move((f) => _squatAt(f, depth: depth));
  s.feed(_squatAt(1, depth: depth), frames: 3);
  s.move((f) => _squatAt(1 - f, depth: depth));
  s.feed(_squatAt(0, depth: depth), frames: 30);
}

void main() {
  group('every exercise has a form coach', () {
    final bundled = (jsonDecode(File('assets/data/exercises.json').readAsStringSync()) as List)
        .map((e) => (e as Map)['name'] as String)
        .toList();

    test('all 53 bundled exercises are covered, and nothing else', () {
      expect(bundled, hasLength(53));
      final names = allFormPrograms.map((p) => p.exercise).toList();
      expect(names.toSet(), hasLength(names.length), reason: 'duplicate programs');
      expect(names.toSet(), bundled.toSet());
    });

    test('lookup ignores case and skips custom exercises', () {
      const squat = Exercise(id: 1, name: 'squat', muscle: 'Legs', equipment: 'Barbell');
      expect(formProgramFor(squat)?.exercise, 'Squat');
      const custom = Exercise(id: 2, name: 'Squat', muscle: 'Legs', equipment: 'Barbell', isCustom: true);
      expect(formProgramFor(custom), isNull);
      const unknown = Exercise(id: 3, name: 'Zercher Squat', muscle: 'Legs', equipment: 'Barbell');
      expect(formProgramFor(unknown), isNull);
    });

    final devanagari = RegExp(r'[ऀ-ॿ]');
    for (final p in allFormPrograms) {
      test('${p.exercise}: checks are complete and bilingual', () {
        expect(p.checks, isNotEmpty);
        final ids = p.checks.map((c) => c.id).toList();
        expect(ids.toSet(), hasLength(ids.length), reason: 'duplicate check ids');
        final phrases = [p.setup, ?p.viewCue, ?p.limited, ?p.goodRep, for (final c in p.checks) c.cue];
        for (final phrase in phrases) {
          expect(phrase.en.trim(), isNotEmpty);
          expect(phrase.hi, contains(devanagari), reason: 'Hindi missing for "${phrase.en}"');
        }
        for (final c in p.checks) {
          if (c.views != null) {
            expect(c.views!.intersection(p.views), isNotEmpty, reason: '${c.id} never runs');
          }
          if (c.timing == CheckTiming.atPeak || c.timing == CheckTiming.atRest || c.timing == CheckTiming.perRep) {
            expect(p.driver, isNotNull, reason: '${c.id} needs reps but there is no movement to follow');
          }
          if (c.timing == CheckTiming.perRep && c.id == 'swing') {
            expect(p.metrics.containsKey('lean'), isTrue, reason: 'swing check needs the lean metric');
          }
        }
        expect(p.isHold && p.driver != null, isFalse);
      });
    }
  });

  group('geometry', () {
    test('joint angles and lean', () {
      final p = PoseView(PoseFrame(landmarks: sideBody(torso: 30), imageSize: poseImageSize, time: Duration.zero));
      expect(p.near, SideJoints.left);
      expect(p.facing, 1);
      expect(p.kneeAngle(), closeTo(175, 0.5));
      expect(p.torsoLean, closeTo(30, 0.5));
      expect(p.shoulderWidth, lessThan(0.1));
    });

    test('below-line is measured towards the floor, whichever way the line runs', () {
      final sag = PoseView(PoseFrame(landmarks: plankBody(hipDrop: 60), imageSize: poseImageSize, time: Duration.zero));
      expect(sag.belowLine(Joint.leftHip, Joint.leftShoulder, Joint.leftAnkle), greaterThan(0.2));
      expect(sag.belowLine(Joint.leftHip, Joint.leftAnkle, Joint.leftShoulder), greaterThan(0.2));
      final pike = PoseView(
        PoseFrame(landmarks: plankBody(hipDrop: -90), imageSize: poseImageSize, time: Duration.zero),
      );
      expect(pike.belowLine(Joint.leftHip, Joint.leftShoulder, Joint.leftAnkle), lessThan(-0.3));
    });
  });

  group('movement tracker', () {
    final driver = Driver((p) => p[Joint.nose].dx, workIsLower: true, minRange: 30);

    List<MovementEvent> run(List<double> values) {
      final tracker = MovementTracker(driver);
      final events = <MovementEvent>[];
      for (var i = 0; i < values.length; i++) {
        final frame = PoseFrame(
          landmarks: {Joint.nose: Landmark(values[i], 0)},
          imageSize: poseImageSize,
          time: poseFrameGap * i,
        );
        events.addAll(tracker.update(PoseView(frame)));
      }
      return events;
    }

    List<double> ramp(double from, double to, int n) => [for (var i = 0; i <= n; i++) lerp(from, to, i / n)];

    test('finds the deepest point and the return of each rep', () {
      final events = run([...ramp(100, 100, 5), ...ramp(100, 40, 20), ...ramp(40, 100, 20), ...ramp(100, 100, 30)]);
      expect(events.map((e) => e.type), [MovementEventType.peak, MovementEventType.rest]);
      expect(events.first.value, closeTo(40, 0.1));
      expect(events.last.value, closeTo(100, 0.1));
    });

    test('ignores fidgeting smaller than a rep', () {
      final events = run([...ramp(100, 85, 10), ...ramp(85, 100, 10), ...ramp(100, 88, 10), ...ramp(88, 100, 10)]);
      expect(events, isEmpty);
    });

    test('pausing halfway down and then going deeper judges the deepest point', () {
      final events = run([
        ...ramp(100, 70, 15),
        ...List.filled(30, 70.0), // 1 s pause halfway
        ...ramp(70, 40, 15),
        ...ramp(40, 100, 20),
        ...List.filled(30, 100.0),
      ]);
      final peaks = events.where((e) => e.type == MovementEventType.peak).toList();
      expect(peaks.last.value, closeTo(40, 0.1));
      expect(events.last.type, MovementEventType.rest);
    });

    test('holding still while the value creeps (smoothing) still counts as a pause', () {
      // Halving the gap each frame, like the landmark smoothing does.
      final creep = [for (var i = 0; i < 40; i++) 100 - 60 / (1 << (i + 1).clamp(0, 30))];
      final events = run([...ramp(100, 40, 20), ...ramp(40, 99, 20), ...creep]);
      expect(events.map((e) => e.type), [MovementEventType.peak, MovementEventType.rest]);
    });

    test('a pause at the bottom counts as the turn, once', () {
      final events = run([...ramp(100, 40, 20), ...List.filled(60, 40.0)]);
      expect(events.map((e) => e.type), [MovementEventType.peak]);
    });
  });

  group('setup', () {
    test('asks to see the feet when they are cut off', () {
      final s = _Session('Squat');
      final body = sideBody()
        ..[Joint.leftAnkle] = const Landmark(500, 1000, likelihood: 0.1)
        ..[Joint.leftKnee] = const Landmark(510, 800, likelihood: 0.2);
      final out = s.feed(body, frames: 30);
      expect(out.assessment.ready, isFalse);
      expect(out.message.phrase, CoachPhrases.feetHidden);
      expect(s.spoken.first, CoachPhrases.feetHidden);
    });

    test('asks to turn sideways for a side-on exercise', () {
      final s = _Session('Push-up');
      final out = s.feed(frontBody(), frames: 30);
      expect(out.assessment.view, CameraView.front);
      expect(out.message.phrase, s.program.viewCue);
    });

    test('asks to step into view when nobody is there', () {
      final s = _Session('Plank');
      expect(s.feed(null, frames: 5).message.phrase, CoachPhrases.stepIntoView);
    });

    test('becomes ready and says so', () {
      final s = _Session('Squat');
      final out = s.feed(sideBody(), frames: 30);
      expect(out.assessment.ready, isTrue);
      expect(s.spoken, [CoachPhrases.ready]);
    });
  });

  group('squat', () {
    test('a shallow squat gets "go lower" with hip and knee in red', () {
      final s = _Session('Squat');
      s.feed(sideBody(), frames: 40);
      _squatRep(s, depth: 60);
      final goLower = s.program.checks.firstWhere((c) => c.id == 'depth').cue;
      expect(s.spoken, contains(goLower));
      final shown = s.outputs.firstWhere((o) => o.message.phrase == goLower);
      expect(shown.message.tone, CoachTone.fault);
      expect(shown.faultJoints, containsAll([Joint.leftHip, Joint.leftKnee]));
    });

    test('a deep, upright squat is praised and gets no corrections', () {
      final s = _Session('Squat');
      s.feed(sideBody(), frames: 40);
      _squatRep(s, depth: 95);
      expect(s.outputs.where((o) => o.message.tone == CoachTone.fault), isEmpty);
      expect(s.spoken, contains(s.program.goodRep));
    });

    test('heels lifting is caught against the starting stance', () {
      final s = _Session('Squat');
      s.feed(sideBody(), frames: 40);
      final out = s.feed(sideBody(heelLift: 40), frames: 30);
      expect(out.message.phrase, Cues.heelsDown);
      expect(out.faultJoints, {Joint.leftHeel});
    });

    test('knees caving in is caught from the front, on the knee that caves', () {
      final s = _Session('Squat');
      s.feed(frontBody(), frames: 40);
      s.move((f) => frontBody(drop: 150 * f, cave: 50 * f), frames: 40);
      final caving = s.outputs.where((o) => o.message.phrase == Cues.kneesOut);
      expect(caving, isNotEmpty);
      expect(caving.last.faultJoints, containsAll([Joint.leftKnee, Joint.rightKnee]));
    });
  });

  group('push-up and plank', () {
    test('sagging hips are corrected, then praised when fixed', () {
      final s = _Session('Plank');
      s.feed(plankBody(), frames: 40);
      final out = s.feed(plankBody(hipDrop: 60), frames: 120);
      expect(out.message.phrase, Cues.hipsSag);
      expect(out.faultJoints, {Joint.leftHip});
      expect(s.spoken, contains(Cues.hipsSag));

      s.feed(plankBody(), frames: 60);
      expect(s.spoken.last, CoachPhrases.goodFix);
      expect(s.outputs.last.message.tone, CoachTone.good);
    });

    test('a short wobble is not called out', () {
      final s = _Session('Plank');
      s.feed(plankBody(), frames: 40);
      s.feed(plankBody(hipDrop: 60), frames: 8); // about 0.26 s
      s.feed(plankBody(), frames: 40);
      expect(s.spoken, isNot(contains(Cues.hipsSag)));
    });

    test('the same fix is not repeated every frame', () {
      final s = _Session('Plank');
      s.feed(plankBody(), frames: 40);
      s.feed(plankBody(hipDrop: 60), frames: 90); // 3 s of sagging
      expect(s.spoken.where((p) => p == Cues.hipsSag), hasLength(1));
    });
  });

  group('curls', () {
    test('elbows drifting forward are flagged', () {
      final s = _Session('Biceps Curl');
      s.feed(sideBody(), frames: 40);
      final out = s.feed(sideBody(upperArm: 50, forearm: 90), frames: 30);
      expect(out.message.phrase, Cues.elbowsPinned);
      expect(out.faultJoints, {Joint.leftElbow});
    });
  });

  group('coach', () {
    final check = FormCheck(id: 'x', cue: Cues.chestUp, test: (_, _) => null);
    final other = FormCheck(id: 'y', cue: Cues.hipsSag, priority: Priority.safety, test: (_, _) => null);
    final program = allFormPrograms.first;

    Assessment at(int ms, {List<ActiveFault> faults = const []}) => Assessment(
      pose: null,
      ready: true,
      faults: faults,
      time: Duration(milliseconds: ms),
    );

    test('talks about the most important fault and paces its lines', () {
      final d = CoachDirector(program);
      expect(d.update(at(0)).say, CoachPhrases.ready);
      final both = [
        ActiveFault(other, {Joint.leftHip}, Duration.zero),
        ActiveFault(check, {Joint.leftShoulder}, Duration.zero),
      ];
      // Still saying "ready": shown but not said yet, so it isn't cut off.
      final early = d.update(at(500, faults: both));
      expect(early.message.phrase, Cues.hipsSag);
      expect(early.say, isNull);
      expect(CoachPhrases.ready.speakTime, lessThan(const Duration(milliseconds: 3100)));
      expect(d.update(at(3100, faults: both)).say, Cues.hipsSag);
      expect(d.update(at(4000, faults: both)).say, isNull);
      expect(d.update(at(8200, faults: both)).say, Cues.hipsSag, reason: 'repeated after 5 s if still wrong');
    });

    test('praises a fix only after the check has run again and passed', () {
      final d = CoachDirector(program);
      d.update(at(0));
      final sag = [
        ActiveFault(other, {Joint.leftHip}, Duration.zero),
      ];
      expect(d.update(at(3100, faults: sag)).say, Cues.hipsSag);
      // Fault gone from the list, but the check wasn't run (e.g. not moving).
      for (var ms = 3200; ms < 6000; ms += 100) {
        expect(d.update(at(ms)).say, isNull);
      }
      Assessment passing(int ms) => Assessment(
        pose: null,
        ready: true,
        passed: {'y'},
        time: Duration(milliseconds: ms),
      );
      final said = [for (var ms = 6000; ms <= 7000; ms += 33) d.update(passing(ms)).say].whereType<Phrase>().toList();
      expect(said, [CoachPhrases.goodFix]);
    });

    test('a once-per-rep fix is praised when the next rep passes', () {
      final depth = FormCheck(id: 'depth', cue: Cues.raiseToShoulder, timing: CheckTiming.atPeak, test: (_, _) => null);
      final d = CoachDirector(program);
      d.update(at(0));
      expect(
        d
            .update(
              at(
                3100,
                faults: [
                  ActiveFault(depth, {Joint.leftElbow}, Duration.zero),
                ],
              ),
            )
            .say,
        Cues.raiseToShoulder,
      );
      expect(d.update(at(6000)).say, isNull, reason: 'the fault only expired from the screen');
      final next = d.update(Assessment(pose: null, ready: true, passed: {'depth'}, time: const Duration(seconds: 7)));
      expect(next.say, CoachPhrases.goodFix);
    });
  });

  group('review regressions', () {
    test('a shallow squat followed by standing still is not praised as fixed', () {
      final s = _Session('Squat');
      s.feed(sideBody(), frames: 40);
      _squatRep(s, depth: 60);
      s.feed(sideBody(), frames: 150); // 5 s standing
      final goLower = s.program.checks.firstWhere((c) => c.id == 'depth').cue;
      expect(s.spoken, contains(goLower));
      expect(s.spoken, isNot(contains(CoachPhrases.goodFix)));

      _squatRep(s, depth: 95);
      expect(s.spoken, contains(CoachPhrases.goodFix), reason: 'the next rep reached depth');
    });

    test('knees that cave on every rep are not praised when the set ends', () {
      final s = _Session('Squat');
      s.feed(frontBody(), frames: 40);
      for (var rep = 0; rep < 3; rep++) {
        s.move((f) => frontBody(drop: 150 * f, cave: 50 * f), frames: 30);
        s.move((f) => frontBody(drop: 150 * (1 - f), cave: 50 * (1 - f)), frames: 30);
      }
      s.feed(frontBody(), frames: 150);
      expect(s.spoken, contains(Cues.kneesOut));
      expect(s.spoken, isNot(contains(CoachPhrases.goodFix)));
    });

    test('a correct wide-stance squat is not told to push the knees out', () {
      final s = _Session('Squat');
      s.feed(frontBody(stance: 60), frames: 40);
      s.move((f) => frontBody(stance: 60, drop: 150 * f, cave: -10 * f), frames: 40);
      s.move((f) => frontBody(stance: 60, drop: 150 * (1 - f), cave: -10 * (1 - f)), frames: 40);
      expect(s.outputs.where((o) => o.message.phrase == Cues.kneesOut), isEmpty);
    });

    Map<Joint, Landmark> curl(double f, {double lean = 5}) => sideBody(torso: lean, forearm: 140 * f);

    test('picking up the weights before the first curl is not called a swing', () {
      final s = _Session('Biceps Curl');
      s.feed(sideBody(), frames: 40);
      s.move((f) => sideBody(torso: lerp(5, 50, f)), frames: 20); // bend down for the dumbbells
      s.move((f) => sideBody(torso: lerp(50, 5, f)), frames: 20);
      s.feed(sideBody(), frames: 15);
      s.move((f) => curl(f), frames: 25);
      s.move((f) => curl(1 - f), frames: 25);
      s.feed(curl(0), frames: 40);
      expect(s.spoken, isNot(contains(Cues.noSwing)));

      // A later rep that rocks the body is still caught.
      s.move((f) => curl(f, lean: lerp(5, -12, f)), frames: 25);
      s.move((f) => curl(1 - f, lean: lerp(-12, 5, f)), frames: 25);
      s.feed(curl(0), frames: 120);
      expect(s.outputs.any((o) => o.message.phrase == Cues.noSwing), isTrue);
    });

    test('the near side follows depth and does not flip on a stray frame', () {
      final right = PoseView(
        PoseFrame(
          landmarks: sideBody(nearSide: BodySide.right),
          imageSize: poseImageSize,
          time: Duration.zero,
        ),
      );
      expect(right.naturalNear, SideJoints.right);

      final s = _Session('Squat');
      expect(s.feed(sideBody(), frames: 40).assessment.pose!.near, SideJoints.left);
      expect(s.feed(sideBody(nearSide: BodySide.right), frames: 5).assessment.pose!.near, SideJoints.left);
      expect(s.feed(sideBody(nearSide: BodySide.right), frames: 15).assessment.pose!.near, SideJoints.right);
    });
  });

  group('checks point the right way', () {
    PoseView pose(Map<Joint, Landmark> body) => PoseView(
      PoseFrame(landmarks: body, imageSize: poseImageSize, time: Duration.zero),
      view: CameraView.side,
    );
    FormCheck check(String exercise, String id) =>
        allFormPrograms.firstWhere((p) => p.exercise == exercise).checks.firstWhere((c) => c.id == id);
    Map<Joint, Landmark> lying({required double hipLift}) => {
      for (final s in SideJoints.both) ...{
        s.shoulder: Landmark(300, 700, z: s == SideJoints.left ? -30 : 30),
        s.hip: Landmark(520, 700 - hipLift, z: s == SideJoints.left ? -30 : 30),
        s.knee: Landmark(740, 700, z: s == SideJoints.left ? -30 : 30),
      },
    };

    test('hip thrust: hips pushed above the straight line is an arch', () {
      final arch = check('Hip Thrust', 'no_arch');
      expect(arch.test(pose(lying(hipLift: 60)), Motion.none), {Joint.leftHip});
      expect(arch.test(pose(lying(hipLift: 0)), Motion.none), isNull);
    });

    test('bench press: hips lifting off the bench', () {
      final hips = check('Bench Press', 'hips_on_bench');
      expect(hips.test(pose(lying(hipLift: 60)), Motion.none), {Joint.leftHip});
      expect(hips.test(pose(lying(hipLift: 0)), Motion.none), isNull);
    });

    test('overhead press: bar finishing in front of the head', () {
      final overHead = check('Overhead Press', 'bar_over_head');
      final body = sideBody();
      final shoulder = body[Joint.leftShoulder]!;
      body[Joint.leftWrist] = Landmark(shoulder.x + 100, shoulder.y - 250, z: -30, likelihood: 0.95);
      expect(overHead.test(pose(body), Motion.none), {Joint.leftWrist});
      body[Joint.leftWrist] = Landmark(shoulder.x + 10, shoulder.y - 250, z: -30, likelihood: 0.95);
      expect(overHead.test(pose(body), Motion.none), isNull);
    });
  });

  test('ML Kit poses map onto the coach joints', () {
    final pose = Pose(
      landmarks: {
        PoseLandmarkType.leftKnee: PoseLandmark(type: PoseLandmarkType.leftKnee, x: 1, y: 2, z: 3, likelihood: 0.9),
        PoseLandmarkType.rightFootIndex: PoseLandmark(
          type: PoseLandmarkType.rightFootIndex,
          x: 4,
          y: 5,
          z: 6,
          likelihood: 0.8,
        ),
        PoseLandmarkType.leftPinky: PoseLandmark(type: PoseLandmarkType.leftPinky, x: 0, y: 0, z: 0, likelihood: 1),
      },
    );
    final frame = toPoseFrame(pose, const Size(720, 1280), const Duration(seconds: 1));
    expect(frame.landmarks.keys, unorderedEquals([Joint.leftKnee, Joint.rightToe]));
    expect(frame.landmarks[Joint.leftKnee]!.z, 3);
    expect(frame.landmarks[Joint.rightToe]!.likelihood, 0.8);
    expect(frame.imageSize, const Size(720, 1280));
  });
}
