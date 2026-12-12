import 'dart:math' as math;

import '../engine/analysis_profile.dart';
import '../engine/form_program.dart';
import '../engine/phrases.dart';
import '../engine/pose.dart';
import '../engine/pose_view.dart';
import 'common_checks.dart';

/// A body point: the near side when side-on, the middle of both sides when
/// facing the phone.
TrackedPoint _point(Phrase label, JointRole role) => TrackedPoint(
  label,
  (p) => p.isFront ? (p[SideJoints.left.role(role)] + p[SideJoints.right.role(role)]) / 2 : p[p.near.role(role)],
  (p) => p.isFront ? {SideJoints.left.role(role), SideJoints.right.role(role)} : {p.near.role(role)},
);

/// Body points whose height and speed set breakdowns follow.
abstract final class TrackedPoints {
  static final wrist = _point(const Phrase('Hands', 'हाथ'), JointRole.wrist);
  static final shoulder = _point(const Phrase('Shoulders', 'कंधे'), JointRole.shoulder);
  static final hip = _point(const Phrase('Hips', 'कूल्हे'), JointRole.hip);
  static final knee = _point(const Phrase('Knees', 'घुटने'), JointRole.knee);
  static final ankle = _point(const Phrase('Feet', 'पैर'), JointRole.ankle);
  static final heel = _point(const Phrase('Heels', 'एड़ियाँ'), JointRole.heel);

  /// The hand doing the work in one-arm exercises.
  static final workingWrist = TrackedPoint(
    const Phrase('Hand', 'हाथ'),
    (p) => p[workingArm(p).wrist],
    (p) => {workingArm(p).wrist},
  );
}

/// [f] when every joint in [needs] is seen, else null.
double? _ifSeen(PoseView p, Iterable<Joint> needs, double Function() f) {
  for (final j in needs) {
    if (!p.sees(j)) return null;
  }
  return f();
}

/// Joints of [roles] on both sides when facing the phone, else the near side.
Set<Joint> _both(PoseView p, List<JointRole> roles) => {
  for (final r in roles)
    if (p.isFront) ...[SideJoints.left.role(r), SideJoints.right.role(r)] else p.near.role(r),
};

LiveValue _angle(Phrase label, List<JointRole> roles, double Function(PoseView p, SideJoints s) angle, JointRole at) =>
    LiveValue(
      label,
      MeasureUnit.degrees,
      (p, _) => _ifSeen(p, _both(p, roles), () => p.sides((s) => angle(p, s))),
      (p) => _both(p, [at]),
    );

/// Values shown live in set breakdowns.
abstract final class Lives {
  static final elbow = _angle(
    const Phrase('Elbow', 'कोहनी'),
    const [JointRole.shoulder, JointRole.elbow, JointRole.wrist],
    (p, s) => p.elbowAngle(s),
    JointRole.elbow,
  );
  static final knee = _angle(
    const Phrase('Knee', 'घुटना'),
    const [JointRole.hip, JointRole.knee, JointRole.ankle],
    (p, s) => p.kneeAngle(s),
    JointRole.knee,
  );
  static final hip = _angle(
    const Phrase('Hip', 'कूल्हा'),
    const [JointRole.shoulder, JointRole.hip, JointRole.knee],
    (p, s) => p.hipAngle(s),
    JointRole.hip,
  );
  static final shoulder = _angle(
    const Phrase('Shoulder', 'कंधा'),
    const [JointRole.hip, JointRole.shoulder, JointRole.elbow],
    (p, s) => p.armRaise(s),
    JointRole.shoulder,
  );

  static final workingElbow = LiveValue(const Phrase('Elbow', 'कोहनी'), MeasureUnit.degrees, (p, _) {
    final s = workingArm(p);
    return _ifSeen(p, [s.shoulder, s.elbow, s.wrist], () => p.elbowAngle(s));
  }, (p) => {workingArm(p).elbow});

  static final frontKnee = LiveValue(const Phrase('Front knee', 'आगे का घुटना'), MeasureUnit.degrees, (p, _) {
    final s = frontLeg(p);
    return _ifSeen(p, [s.hip, s.knee, s.ankle], () => p.kneeAngle(s));
  }, (p) => {frontLeg(p).knee});

  static final standingKnee = LiveValue(const Phrase('Front knee', 'आगे का घुटना'), MeasureUnit.degrees, (p, _) {
    final s = standingLeg(p);
    return _ifSeen(p, [s.hip, s.knee, s.ankle], () => p.kneeAngle(s));
  }, (p) => {standingLeg(p).knee});

  /// Forward lean compared with the start of the set (side-on only).
  static final torsoVsStart = LiveValue(
    const Phrase('Torso vs start', 'शुरुआत से धड़'),
    MeasureUnit.degrees,
    (p, start) => p.isFront ? null : _ifSeen(p, [p.near.shoulder, p.near.hip], () => p.torsoLean - start.torsoLean),
    (p) => {p.near.shoulder},
  );

  /// How far the hips travelled from where they started.
  static final hipsMoved = LiveValue(
    const Phrase('Hips moved', 'कूल्हे हिले'),
    MeasureUnit.torso,
    (p, start) => _ifSeen(p, [p.near.hip], () => (p[p.near.hip] - start[p.near.hip]).distance / p.torsoLength),
    (p) => {p.near.hip},
  );

  static final handsApart = LiveValue(
    const Phrase('Hands apart', 'हाथों की दूरी'),
    MeasureUnit.torso,
    (p, _) => _ifSeen(p, wrists, () => p.across(Joint.leftWrist, Joint.rightWrist)),
    (_) => wrists,
  );

  static final shoulderLift = LiveValue(
    const Phrase('Shoulder lift', 'कंधे उठे'),
    MeasureUnit.torso,
    (p, start) => _ifSeen(p, const [Joint.leftEar, Joint.rightEar, ...shoulders], () => start.neck - p.neck),
    (_) => shoulders,
  );

  static final heelLift = LiveValue(
    const Phrase('Heel lift', 'एड़ी उठी'),
    MeasureUnit.degrees,
    (p, start) => _ifSeen(p, [p.near.heel, p.near.toe], () => p.footTilt - start.footTilt),
    (p) => {p.near.heel},
  );

  static final torsoLift = LiveValue(
    const Phrase('Torso lift', 'धड़ उठा'),
    MeasureUnit.degrees,
    (p, _) => _ifSeen(p, [p.near.hip, p.near.shoulder], () => p.fromLevel(p.near.hip, p.near.shoulder)),
    (p) => {p.near.shoulder},
  );

  static final torsoLean = LiveValue(
    const Phrase('Torso lean', 'धड़ का झुकाव'),
    MeasureUnit.degrees,
    (p, _) => _ifSeen(p, [p.near.hip, p.near.shoulder], () => p.torsoLean),
    (p) => {p.near.shoulder},
  );

  static final bodyAngle = LiveValue(
    const Phrase('Body angle', 'शरीर का कोण'),
    MeasureUnit.degrees,
    (p, _) => _ifSeen(p, [p.near.hip, p.near.shoulder], () => p.fromLevel(p.near.hip, p.near.shoulder)),
    (p) => {p.near.hip},
  );

  static final handsToSide = LiveValue(
    const Phrase('Hands to side', 'हाथ बगल में'),
    MeasureUnit.torso,
    (p, _) => _ifSeen(p, const [...wrists, ...hips], () => (p.midWrist.dx - p.midHip.dx).abs() / p.torsoLength),
    (_) => wrists,
  );

  static final hipLine = LiveValue(
    const Phrase('Hip line', 'कूल्हे की लाइन'),
    MeasureUnit.torso,
    (p, _) => p.isFront
        ? _ifSeen(p, const [
            ...hips,
            ...shoulders,
            Joint.leftAnkle,
            Joint.rightAnkle,
          ], () => p.belowLineOf(p.midHip, p.midShoulder, p.midAnkle))
        : _ifSeen(p, [
            p.near.hip,
            p.near.shoulder,
            p.near.ankle,
          ], () => p.belowLine(p.near.hip, p.near.shoulder, p.near.ankle)),
    (p) => _both(p, const [JointRole.hip]),
  );

  static final stride = LiveValue(
    const Phrase('Stride', 'कदम'),
    MeasureUnit.torso,
    (p, _) => _ifSeen(p, const [Joint.leftAnkle, Joint.rightAnkle], () => p.across(Joint.leftAnkle, Joint.rightAnkle)),
    (_) => const {Joint.leftAnkle, Joint.rightAnkle},
  );

  static final jump = LiveValue(
    const Phrase('Jump height', 'कूद की ऊँचाई'),
    MeasureUnit.torso,
    (p, start) => _ifSeen(p, hips, () => math.max(0, (start.midHip.dy - p.midHip.dy) / p.torsoLength)),
    (_) => hips,
  );
}

/// Start of the tempo fix.
abstract final class SlowerCues {
  static const lower = Phrase('Lower slower', 'और धीरे नीचे लाएँ');
  static const goDown = Phrase('Go down slower', 'और धीरे नीचे जाएँ');
  static const returnSlower = Phrase('Return slower', 'और धीरे वापस लाएँ');
  static const controlReturn = Phrase('Control the return', 'वापसी कंट्रोल से करें');
}

/// The four phase names, in [MovePhase] order.
Map<MovePhase, Phrase> phaseNames(Phrase restPause, Phrase toWork, Phrase workPause, Phrase back) => {
  MovePhase.restPause: restPause,
  MovePhase.toWork: toWork,
  MovePhase.workPause: workPause,
  MovePhase.back: back,
};

const _standardTempo = TempoTarget(1.5, 3);

AnalysisProfile _reps({
  required Map<MovePhase, Phrase> phases,
  required TrackedPoint point,
  required LiveValue main,
  MovePhase? eccentric,
  TempoTarget? tempo,
  Phrase? slowerCue,
}) => AnalysisProfile(
  kind: AnalysisKind.reps,
  phases: phases,
  eccentric: eccentric,
  tempo: tempo,
  slowerCue: tempo == null ? null : slowerCue ?? SlowerCues.lower,
  point: point,
  live: [main, Lives.torsoVsStart, Lives.hipsMoved],
);

/// Rows, pulldowns, pull-ups: pull in, lower back.
AnalysisProfile pullPreset({
  TrackedPoint? point,
  LiveValue? main,
  Phrase slowerCue = SlowerCues.lower,
  TempoTarget tempo = _standardTempo,
}) => _reps(
  phases: phaseNames(
    const Phrase('Stretch', 'खिंचाव'),
    const Phrase('Pull', 'खींचना'),
    const Phrase('Squeeze', 'दबाव'),
    const Phrase('Lower', 'नीचे लाना'),
  ),
  point: point ?? TrackedPoints.wrist,
  main: main ?? Lives.elbow,
  eccentric: MovePhase.back,
  tempo: tempo,
  slowerCue: slowerCue,
);

/// Curls (arms or legs): curl up, lower back.
AnalysisProfile curlPreset({TrackedPoint? point, LiveValue? main}) => _reps(
  phases: phaseNames(
    const Phrase('Bottom', 'नीचे'),
    const Phrase('Curl', 'मोड़ना'),
    const Phrase('Squeeze', 'दबाव'),
    const Phrase('Lower', 'नीचे लाना'),
  ),
  point: point ?? TrackedPoints.wrist,
  main: main ?? Lives.elbow,
  eccentric: MovePhase.back,
  tempo: _standardTempo,
);

/// Raises and other moves that lift towards the work and lower back.
AnalysisProfile raisePreset({
  required TrackedPoint point,
  required LiveValue main,
  Map<MovePhase, Phrase>? phases,
  Phrase slowerCue = SlowerCues.lower,
}) => _reps(
  phases:
      phases ??
      phaseNames(
        const Phrase('Start', 'शुरुआत'),
        const Phrase('Raise', 'उठाना'),
        const Phrase('Hold', 'रुकना'),
        const Phrase('Lower', 'नीचे लाना'),
      ),
  point: point,
  main: main,
  eccentric: MovePhase.back,
  tempo: _standardTempo,
  slowerCue: slowerCue,
);

/// Overhead presses: press up, lower back.
AnalysisProfile pressPreset() => _reps(
  phases: phaseNames(
    const Phrase('Rack', 'शुरुआत'),
    const Phrase('Press', 'दबाना'),
    const Phrase('Lockout', 'ऊपर सीधे'),
    const Phrase('Lower', 'नीचे लाना'),
  ),
  point: TrackedPoints.wrist,
  main: Lives.elbow,
  eccentric: MovePhase.back,
  tempo: _standardTempo,
);

/// Bench presses, push-ups, dips: lower first, then press.
AnalysisProfile pressDownPreset({required TrackedPoint point, LiveValue? main, Map<MovePhase, Phrase>? phases}) =>
    _reps(
      phases:
          phases ??
          phaseNames(
            const Phrase('Lockout', 'ऊपर सीधे'),
            const Phrase('Lower', 'नीचे लाना'),
            const Phrase('Bottom', 'नीचे'),
            const Phrase('Press', 'दबाना'),
          ),
      point: point,
      main: main ?? Lives.elbow,
      eccentric: MovePhase.toWork,
      tempo: _standardTempo,
    );

/// Squats and lunges: down, then up.
AnalysisProfile squatPreset({TrackedPoint? point, LiveValue? main}) => _reps(
  phases: phaseNames(
    const Phrase('Top', 'ऊपर'),
    const Phrase('Down', 'नीचे जाना'),
    const Phrase('Bottom', 'नीचे'),
    const Phrase('Up', 'ऊपर आना'),
  ),
  point: point ?? TrackedPoints.hip,
  main: main ?? Lives.knee,
  eccentric: MovePhase.toWork,
  tempo: _standardTempo,
  slowerCue: SlowerCues.goDown,
);

/// Deadlifts: hinge down, stand up.
AnalysisProfile hingePreset({TempoTarget tempo = _standardTempo}) => _reps(
  phases: phaseNames(
    const Phrase('Lockout', 'ऊपर सीधे'),
    const Phrase('Hinge down', 'झुकना'),
    const Phrase('Bottom', 'नीचे'),
    const Phrase('Stand up', 'खड़े होना'),
  ),
  point: TrackedPoints.wrist,
  main: Lives.hip,
  eccentric: MovePhase.toWork,
  tempo: tempo,
);

/// Fast, explosive moves with no lowering to time.
AnalysisProfile ballisticPreset({
  required TrackedPoint point,
  required LiveValue main,
  required Map<MovePhase, Phrase> phases,
}) => AnalysisProfile(
  kind: AnalysisKind.reps,
  phases: phases,
  point: point,
  live: [main, Lives.torsoVsStart, Lives.hipsMoved],
  allowsTravel: true,
);

/// Crunches and leg raises.
AnalysisProfile crunchPreset({
  TrackedPoint? point,
  required LiveValue main,
  Map<MovePhase, Phrase>? phases,
  bool timed = true,
  TempoTarget tempo = const TempoTarget(1, 3),
  Phrase slowerCue = SlowerCues.returnSlower,
}) => _reps(
  phases:
      phases ??
      phaseNames(
        const Phrase('Start', 'शुरुआत'),
        const Phrase('Crunch', 'मोड़ना'),
        const Phrase('Hold', 'रुकना'),
        const Phrase('Return', 'वापस'),
      ),
  point: point ?? TrackedPoints.shoulder,
  main: main,
  eccentric: timed ? MovePhase.back : null,
  tempo: timed ? tempo : null,
  slowerCue: slowerCue,
);

/// Held positions.
AnalysisProfile holdPreset() =>
    AnalysisProfile(kind: AnalysisKind.hold, point: TrackedPoints.hip, live: [Lives.hipLine]);

/// Continuous cardio.
AnalysisProfile cyclicPreset({
  required TrackedPoint point,
  required LiveValue main,
  Driver? cycle,
  bool countPivots = false,
}) => AnalysisProfile(
  kind: AnalysisKind.cyclic,
  point: point,
  live: [main, Lives.torsoLean],
  cycle: cycle,
  countPivots: countPivots,
);

/// Ankles passing each other, for counting running and walking steps.
final stepCycle = Driver(
  (p) => 100 * p.ahead(Joint.leftAnkle, Joint.rightAnkle),
  workIsLower: false,
  minRange: 30,
  reversal: 10,
);

/// Hips bouncing up, for counting rope jumps (torso lengths × 100, up is
/// larger).
final jumpCycle = Driver((p) => -100 * p.midHip.dy / p.torsoLength, workIsLower: false, minRange: 6, reversal: 3);
