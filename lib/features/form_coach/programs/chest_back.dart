import 'dart:math' as math;

import '../engine/analysis_profile.dart';
import '../engine/form_program.dart';
import '../engine/phrases.dart';
import '../engine/pose.dart';
import '../engine/pose_view.dart';
import 'analysis_presets.dart';
import 'common_checks.dart';

const _pressLimited = Phrase(
  'From the side the camera cannot see how wide your elbows flare. Depth, lockout, wrists and hips are checked.',
  'साइड से कैमरा यह नहीं देख सकता कि कोहनियाँ कितनी फैली हैं। गहराई, हाथ सीधे होना, कलाई और कूल्हे चेक होते हैं।',
);

/// Bench-style presses, filmed side-on.
FormProgram _benchPress(String name, {required bool hipsOnBench, required Phrase depthCue}) => FormProgram(
  exercise: name,
  analysis: pressDownPreset(point: TrackedPoints.wrist),
  view: CameraView.side,
  needs: {JointRole.shoulder, JointRole.elbow, JointRole.wrist, if (hipsOnBench) JointRole.hip},
  setup: Setups.benchSide,
  viewCue: Setups.seeFromSide,
  limited: _pressLimited,
  driver: Driver((p) => p.elbowAngle(), workIsLower: true, minRange: 30),
  goodRep: const Phrase('Good rep, nice control', 'बढ़िया, अच्छा कंट्रोल'),
  checks: [
    if (hipsOnBench)
      FormCheck(
        id: 'hips_on_bench',
        cue: const Phrase('Keep your hips on the bench', 'कूल्हे बेंच पर टिकाए रखें'),
        label: const Phrase('Hips on the bench', 'कूल्हे बेंच पर'),
        priority: Priority.safety,
        test: (p, _) {
          final s = p.near;
          if (!p.sees(s.knee)) return null;
          return faultIf(p.belowLine(s.hip, s.shoulder, s.knee) < -0.2, {s.hip});
        },
        measure: (p, _) => measureIf(
          p,
          [p.near.hip, p.near.shoulder, p.near.knee],
          () => -p.belowLine(p.near.hip, p.near.shoulder, p.near.knee),
          MeasureUnit.torso,
        ),
        target: const CheckTarget(atMost: 0.2),
      ),
    FormCheck(
      id: 'wrists_stacked',
      cue: Cues.wristsOverElbows,
      label: const Phrase('Wrists over elbows', 'कलाई कोहनी के ऊपर'),
      timing: CheckTiming.atPeak,
      test: (p, _) => faultIf(p.fromUp(p.near.elbow, p.near.wrist) > 25, {p.near.wrist, p.near.elbow}),
      measure: (p, _) =>
          measureIf(p, [p.near.elbow, p.near.wrist], () => p.fromUp(p.near.elbow, p.near.wrist), MeasureUnit.degrees),
      target: const CheckTarget(atMost: 25),
    ),
    rangeCheck(
      label: const Phrase('Lowered to the chest', 'छाती तक नीचे'),
      id: 'depth',
      cue: depthCue,
      timing: CheckTiming.atPeak,
      value: (p) => p.elbowAngle(),
      atMost: 105,
      joints: (p) => {p.near.elbow},
    ),
    rangeCheck(
      label: const Phrase('Arms straight at the top', 'ऊपर हाथ सीधे'),
      id: 'lockout',
      cue: const Phrase('Press until your arms are straight', 'हाथ सीधे होने तक ऊपर दबाएँ'),
      timing: CheckTiming.atRest,
      value: (p) => p.elbowAngle(),
      atLeast: 150,
      joints: (p) => {p.near.elbow},
    ),
    tempo(
      maxSpeed: 300,
      direction: 1,
      cue: const Phrase('Lower slowly, with control', 'धीरे और कंट्रोल से नीचे लाएँ'),
      joints: (p) => {p.near.elbow},
    ),
  ],
);

const _barToChest = Phrase('Lower the bar all the way to your chest', 'बार को छाती तक पूरा नीचे लाएँ');
const _dumbbellsToChest = Phrase('Lower the weights to chest level', 'डम्बल छाती के स्तर तक नीचे लाएँ');

// Arms opening wide and closing (fly-type), filmed from the front.
double _wristSpread(PoseView p) => 100 * p.spread(Joint.leftWrist, Joint.rightWrist);
double _elbowSpread(PoseView p) => 100 * p.spread(Joint.leftElbow, Joint.rightElbow);
double _minElbow(PoseView p) => math.min(p.elbowAngle(SideJoints.left), p.elbowAngle(SideJoints.right));

const _softElbows = Phrase(
  "Keep a slight bend in your elbows, don't press",
  'कोहनियों में हल्का मोड़ रखें, प्रेस न करें',
);

/// How far a hand has dropped below its shoulder, as a share of the
/// distance between the shoulders (front view, lying on a bench).
double _handDrop(PoseView p, SideJoints s) {
  final shoulderGap = math.max(1.0, (p[Joint.leftShoulder] - p[Joint.rightShoulder]).distance);
  return 100 * (p[s.wrist].dy - p[s.shoulder].dy) / shoulderGap;
}

FormCheck _softElbowsCheck(double minAngle) => FormCheck(
  id: 'soft_elbows',
  cue: _softElbows,
  label: const Phrase('Slight bend in the elbows', 'कोहनियों में हल्का मोड़'),
  timing: CheckTiming.whileMoving,
  test: (p, _) => faultIf(_minElbow(p) < minAngle, elbows),
  measure: (p, _) => measureIf(p, const [...elbows, ...wrists, ...shoulders], () => _minElbow(p), MeasureUnit.degrees),
  target: CheckTarget(atLeast: minAngle),
);

final chestBackPrograms = <FormProgram>[
  _benchPress('Bench Press', hipsOnBench: true, depthCue: _barToChest),
  _benchPress('Incline Dumbbell Press', hipsOnBench: false, depthCue: _dumbbellsToChest),
  _benchPress('Decline Bench Press', hipsOnBench: false, depthCue: _barToChest),
  _benchPress('Dumbbell Bench Press', hipsOnBench: true, depthCue: _dumbbellsToChest),
  _benchPress('Close-Grip Bench Press', hipsOnBench: true, depthCue: _barToChest),

  FormProgram(
    exercise: 'Chest Fly',
    analysis: pressDownPreset(
      point: TrackedPoints.wrist,
      main: Lives.handsApart,
      phases: phaseNames(
        const Phrase('Top', 'ऊपर'),
        const Phrase('Open', 'खोलना'),
        const Phrase('Stretch', 'खिंचाव'),
        const Phrase('Squeeze', 'दबाना'),
      ),
    ),
    view: CameraView.front,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist},
    setup: const Phrase(
      'Put the phone at the foot of the bench, facing you, so it sees both arms',
      'फ़ोन को बेंच के पैरों की तरफ़ रखें, आपकी ओर, ताकि दोनों हाथ दिखें',
    ),
    viewCue: Setups.seeFromFront,
    limited: const Phrase(
      'Lying down, the camera sees your arms but not your back.',
      'लेटे हुए कैमरा आपके हाथ देखता है, पीठ नहीं।',
    ),
    driver: const Driver(_wristSpread, workIsLower: false, minRange: 80, reversal: 15),
    checks: [
      FormCheck(
        id: 'too_low',
        cue: const Phrase('Stop when your arms are level with your chest', 'हाथ छाती के स्तर पर आते ही रुकें'),
        label: const Phrase('Arms stop at chest level', 'हाथ छाती के स्तर पर रुके'),
        priority: Priority.safety,
        timing: CheckTiming.atPeak,
        test: (p, _) => eachSide((s) => faultIf(_handDrop(p, s) > 25, {s.wrist, s.elbow})),
        measure: (p, _) => measureIf(
          p,
          const [...wrists, ...shoulders],
          () => math.max(_handDrop(p, SideJoints.left), _handDrop(p, SideJoints.right)),
          MeasureUnit.percent,
        ),
        target: const CheckTarget(atMost: 25),
      ),
      _softElbowsCheck(110),
      evenArms(maxGap: 0.3),
    ],
  ),

  FormProgram(
    exercise: 'Cable Crossover',
    analysis: raisePreset(
      point: TrackedPoints.wrist,
      main: Lives.handsApart,
      slowerCue: SlowerCues.returnSlower,
      phases: phaseNames(
        const Phrase('Open', 'खुले'),
        const Phrase('Bring together', 'पास लाना'),
        const Phrase('Squeeze', 'दबाव'),
        const Phrase('Return', 'वापस'),
      ),
    ),
    view: CameraView.front,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip},
    setup: Setups.standFront,
    limited: const Phrase(
      'Facing the phone, the coach checks your arms and shoulders, not how far you lean.',
      'सामने से कोच हाथ और कंधे चेक करता है, आप कितना झुके हैं यह नहीं।',
    ),
    driver: const Driver(_wristSpread, workIsLower: true, minRange: 80, reversal: 15),
    checks: [noShrug(), _softElbowsCheck(120), evenArms()],
  ),

  FormProgram(
    exercise: 'Pec Deck',
    analysis: raisePreset(
      point: TrackedPoints.wrist,
      main: Lives.handsApart,
      slowerCue: SlowerCues.returnSlower,
      phases: phaseNames(
        const Phrase('Open', 'खुले'),
        const Phrase('Bring together', 'पास लाना'),
        const Phrase('Squeeze', 'दबाव'),
        const Phrase('Return', 'वापस'),
      ),
    ),
    view: CameraView.front,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist},
    setup: Setups.machineFront,
    viewCue: Setups.seeFromFront,
    limited: const Phrase(
      'The machine hides part of your body. Shoulders, evenness and range are checked.',
      'मशीन शरीर का कुछ हिस्सा छुपा देती है। कंधे, बराबरी और रेंज चेक होते हैं।',
    ),
    driver: const Driver(_elbowSpread, workIsLower: true, minRange: 60, reversal: 12),
    checks: [
      noShrug(),
      rangeCheck(
        label: const Phrase('Pads together', 'पैड्स पास'),
        unit: MeasureUnit.percent,
        unitScale: 100,
        id: 'squeeze',
        cue: const Phrase('Bring the pads all the way together', 'पैड्स को पूरा पास लाएँ'),
        timing: CheckTiming.atPeak,
        value: (p) => p.spread(Joint.leftWrist, Joint.rightWrist),
        atMost: 1.6,
        joints: (_) => wrists,
      ),
      evenArms(),
      tempo(
        maxSpeed: 220,
        direction: -1,
        cue: const Phrase('Let the weight back slowly', 'वज़न धीरे से वापस जाने दें'),
        joints: (_) => elbows,
      ),
    ],
  ),

  FormProgram(
    exercise: 'Push-up',
    analysis: pressDownPreset(point: TrackedPoints.shoulder),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.floorSide,
    viewCue: const Phrase('Get into position side-on to the phone', 'फ़ोन की ओर साइड करके पोज़िशन लें'),
    driver: Driver((p) => p.elbowAngle(), workIsLower: true, minRange: 35),
    goodRep: const Phrase('Good push-up', 'बढ़िया पुश-अप'),
    checks: [
      hipSag(),
      hipPike(),
      rangeCheck(
        label: const Phrase('Chest close to the floor', 'छाती ज़मीन के पास'),
        id: 'depth',
        cue: const Phrase('Go lower, chest close to the floor', 'और नीचे जाएँ, छाती ज़मीन के पास'),
        timing: CheckTiming.atPeak,
        value: (p) => p.elbowAngle(),
        atMost: 105,
        joints: (p) => {p.near.elbow, p.near.shoulder},
      ),
      rangeCheck(
        label: const Phrase('Arms straight at the top', 'ऊपर हाथ सीधे'),
        id: 'lockout',
        cue: const Phrase('Push all the way up', 'पूरा ऊपर तक धक्का दें'),
        timing: CheckTiming.atRest,
        value: (p) => p.elbowAngle(),
        atLeast: 150,
        joints: (p) => {p.near.elbow},
      ),
      headInLine(minAngle: 145),
      rangeCheck(
        label: const Phrase('Hands under shoulders', 'हाथ कंधों के नीचे'),
        unit: MeasureUnit.torso,
        id: 'hands_under_shoulders',
        cue: const Phrase('Place your hands under your shoulders', 'हाथ कंधों के ठीक नीचे रखें'),
        timing: CheckTiming.atRest,
        value: (p) => p.across(p.near.wrist, p.near.shoulder),
        atMost: 0.35,
        joints: (p) => {p.near.wrist},
        priority: Priority.detail,
      ),
    ],
  ),

  // --- Back -----------------------------------------------------------------
  FormProgram(
    exercise: 'Lat Pulldown',
    analysis: pullPreset(slowerCue: SlowerCues.controlReturn),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip},
    setup: Setups.machineSide,
    viewCue: Setups.seeFromSide,
    limited: const Phrase(
      'The machine may hide your legs, so only your upper body is checked.',
      'मशीन से पैर छुप सकते हैं, इसलिए सिर्फ़ ऊपरी शरीर चेक होता है।',
    ),
    driver: Driver((p) => p.elbowAngle(), workIsLower: true, minRange: 40),
    metrics: {'lean': (p) => p.torsoLean},
    checks: [
      leanBack(
        maxLean: 30,
        cue: const Phrase('Lean back only a little, keep your chest up', 'बस थोड़ा पीछे झुकें, छाती ऊपर रखें'),
      ),
      noSwing(maxRange: 20, cue: const Phrase("Don't swing, pull with your back", 'झूलें नहीं, पीठ से खींचें')),
      rangeCheck(
        label: const Phrase('Bar to the upper chest', 'बार ऊपरी छाती तक'),
        unit: MeasureUnit.torso,
        id: 'depth',
        cue: const Phrase('Pull the bar down to your upper chest', 'बार को ऊपरी छाती तक नीचे खींचें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.above(p.near.wrist, p.near.shoulder),
        atMost: 0.5,
        joints: (p) => {p.near.wrist, p.near.elbow},
      ),
      rangeCheck(
        label: const Phrase('Full stretch at the top', 'ऊपर पूरा खिंचाव'),
        id: 'stretch',
        cue: const Phrase('Let your arms straighten at the top', 'ऊपर हाथ पूरे सीधे होने दें'),
        timing: CheckTiming.atRest,
        value: (p) => p.elbowAngle(),
        atLeast: 150,
        joints: (p) => {p.near.elbow},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Seated Cable Row',
    analysis: pullPreset(slowerCue: SlowerCues.controlReturn),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip},
    setup: Setups.machineSide,
    viewCue: Setups.seeFromSide,
    driver: Driver((p) => p.elbowAngle(), workIsLower: true, minRange: 40),
    metrics: {'lean': (p) => p.torsoLean},
    checks: [
      leanBack(
        maxLean: 20,
        cue: const Phrase("Sit tall, don't lean back to pull", 'सीधे बैठें, खींचने के लिए पीछे न झुकें'),
      ),
      leanForward(
        maxLean: 30,
        cue: const Phrase("Keep your chest up, don't round forward", 'छाती ऊपर रखें, आगे न झुकें'),
      ),
      noSwing(
        maxRange: 25,
        cue: const Phrase('Keep your body still, pull with your back', 'शरीर स्थिर रखें, पीठ से खींचें'),
      ),
      rangeCheck(
        label: const Phrase('Elbows back past the body', 'कोहनियाँ शरीर से पीछे'),
        unit: MeasureUnit.torso,
        id: 'depth',
        cue: const Phrase('Pull the handle to your belly, elbows back', 'हैंडल को पेट तक खींचें, कोहनियाँ पीछे'),
        timing: CheckTiming.atPeak,
        value: (p) => p.ahead(p.near.elbow, p.near.shoulder),
        atMost: 0.05,
        joints: (p) => {p.near.elbow},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Barbell Row',
    analysis: pullPreset(),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.standSide,
    driver: Driver((p) => p.elbowAngle(), workIsLower: true, minRange: 35),
    metrics: {'lean': (p) => p.torsoLean},
    checks: [
      backFlat(),
      FormCheck(
        id: 'bend_over',
        cue: const Phrase('Bend forward more, chest towards the floor', 'आगे और झुकें, छाती ज़मीन की ओर'),
        label: const Phrase('Bent over', 'आगे झुके'),
        // Judged during the row, not while standing between sets.
        timing: CheckTiming.atPeak,
        test: (p, _) => faultIf(p.torsoLean < 30, {p.near.shoulder, p.near.hip}),
        measure: (p, _) => measureIf(p, [p.near.shoulder, p.near.hip], () => p.torsoLean, MeasureUnit.degrees),
        target: const CheckTarget(atLeast: 30),
      ),
      noSwing(
        maxRange: 15,
        cue: const Phrase("Keep your back still, don't jerk the weight", 'पीठ स्थिर रखें, झटके से न उठाएँ'),
      ),
      rangeCheck(
        label: const Phrase('Bar to the lower chest', 'बार निचली छाती तक'),
        id: 'depth',
        cue: const Phrase('Pull the bar up to your lower chest', 'बार को निचली छाती तक खींचें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.elbowAngle(),
        atMost: 100,
        joints: (p) => {p.near.elbow},
      ),
    ],
  ),

  FormProgram(
    exercise: 'One-Arm Dumbbell Row',
    analysis: pullPreset(point: TrackedPoints.workingWrist, main: Lives.workingElbow),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip},
    setup: Setups.benchSide,
    viewCue: Setups.seeFromSide,
    driver: Driver((p) => p.elbowAngle(workingArm(p)), workIsLower: true, minRange: 35),
    checks: [
      FormCheck(
        id: 'no_twist',
        cue: const Phrase("Keep your shoulders square, don't twist", 'कंधे सीधे रखें, शरीर न घुमाएँ'),
        label: const Phrase('Shoulders square', 'कंधे सीधे'),
        test: (p, _) {
          final base = p.baseline.shoulderTurn;
          if (base == null) return null;
          return faultIf(p.shoulderWidth > base + 0.3, shoulders);
        },
        measure: (p, _) {
          final base = p.baseline.shoulderTurn;
          if (base == null) return null;
          return measureIf(p, shoulders, () => p.shoulderWidth - base, MeasureUnit.torso);
        },
        target: const CheckTarget(atMost: 0.3),
      ),
      FormCheck(
        id: 'flat_back',
        cue: const Phrase('Keep your back flat, close to parallel', 'पीठ सीधी, लगभग ज़मीन के समानांतर रखें'),
        label: const Phrase('Back near parallel', 'पीठ लगभग समानांतर'),
        timing: CheckTiming.atPeak,
        test: (p, _) => faultIf(p.fromLevel(p.near.hip, p.near.shoulder) > 35, {p.near.shoulder, p.near.hip}),
        measure: (p, _) => measureIf(
          p,
          [p.near.hip, p.near.shoulder],
          () => p.fromLevel(p.near.hip, p.near.shoulder),
          MeasureUnit.degrees,
        ),
        target: const CheckTarget(atMost: 35),
      ),
      rangeCheck(
        label: const Phrase('Dumbbell to the hip', 'डम्बल कूल्हे तक'),
        id: 'depth',
        cue: const Phrase('Pull the dumbbell up to your hip', 'डम्बल को कूल्हे तक ऊपर खींचें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.elbowAngle(workingArm(p)),
        atMost: 100,
        joints: (p) => {workingArm(p).elbow},
      ),
      tempo(maxSpeed: 300, direction: -1, joints: (p) => {workingArm(p).elbow}),
    ],
  ),

  FormProgram(
    exercise: 'Pull-up',
    analysis: pullPreset(point: TrackedPoints.shoulder),
    view: CameraView.front,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip},
    setup: const Phrase(
      'Put the phone in front of the bar, far enough to see you hanging and at the top',
      'फ़ोन को बार के सामने इतनी दूर रखें कि लटकते और ऊपर पहुँचते दोनों समय दिखें',
    ),
    viewCue: Setups.seeFromFront,
    driver: Driver(
      (p) => (p.elbowAngle(SideJoints.left) + p.elbowAngle(SideJoints.right)) / 2,
      workIsLower: true,
      minRange: 50,
    ),
    goodRep: const Phrase('Strong pull-up', 'बढ़िया पुल-अप'),
    checks: [
      FormCheck(
        id: 'even',
        cue: const Phrase('Pull evenly with both arms', 'दोनों हाथों से बराबर खींचें'),
        label: const Phrase('Shoulders level', 'कंधे बराबर'),
        timing: CheckTiming.whileMoving,
        test: (p, _) => faultIf(p.fromLevel(Joint.leftShoulder, Joint.rightShoulder) > 12, shoulders),
        measure: (p, _) =>
            measureIf(p, shoulders, () => p.fromLevel(Joint.leftShoulder, Joint.rightShoulder), MeasureUnit.degrees),
        target: const CheckTarget(atMost: 12),
      ),
      FormCheck(
        id: 'chin_over',
        cue: const Phrase('Pull until your chin is over the bar', 'ठोड़ी बार के ऊपर तक खींचें'),
        label: const Phrase('Chin over the bar', 'ठोड़ी बार के ऊपर'),
        timing: CheckTiming.atPeak,
        priority: Priority.range,
        test: (p, _) => faultIf(p[Joint.nose].dy > p.midWrist.dy, {Joint.nose, ...wrists}),
        // Nose height above the hands.
        measure: (p, _) => measureIf(
          p,
          const [Joint.nose, ...wrists],
          () => (p.midWrist.dy - p[Joint.nose].dy) / p.torsoLength,
          MeasureUnit.torso,
        ),
        target: const CheckTarget(atLeast: 0),
      ),
      rangeCheck(
        label: const Phrase('Full hang at the bottom', 'नीचे पूरा लटकना'),
        id: 'full_hang',
        cue: const Phrase('Lower all the way until your arms are straight', 'हाथ पूरे सीधे होने तक नीचे आएँ'),
        timing: CheckTiming.atRest,
        value: (p) => (p.elbowAngle(SideJoints.left) + p.elbowAngle(SideJoints.right)) / 2,
        atLeast: 150,
        joints: (_) => elbows,
      ),
      tempo(
        maxSpeed: 250,
        direction: -1,
        cue: const Phrase('Lower yourself slowly', 'धीरे-धीरे नीचे आएँ'),
        joints: (_) => elbows,
      ),
    ],
  ),

  FormProgram(
    exercise: 'Deadlift',
    analysis: hingePreset(tempo: const TempoTarget(1, 3)),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.wrist, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.standSide,
    driver: Driver((p) => p.hipAngle(), workIsLower: true, minRange: 35),
    goodRep: const Phrase('Good lift', 'बढ़िया लिफ़्ट'),
    checks: [
      backFlat(),
      FormCheck(
        id: 'bar_close',
        cue: Cues.barClose,
        label: const Phrase('Bar close to the legs', 'बार पैरों के पास'),
        timing: CheckTiming.whileMoving,
        test: (p, _) => faultIf(p.ahead(p.near.wrist, p.near.ankle) > 0.3, {p.near.wrist}),
        measure: (p, _) =>
            measureIf(p, [p.near.wrist, p.near.ankle], () => p.ahead(p.near.wrist, p.near.ankle), MeasureUnit.torso),
        target: const CheckTarget(atMost: 0.3),
      ),
      leanBack(
        timing: CheckTiming.atRest,
        cue: const Phrase("Stand tall at the top, don't lean back", 'ऊपर सीधे खड़े हों, पीछे न झुकें'),
        priority: Priority.safety,
      ),
      rangeCheck(
        label: const Phrase('Standing tall at the top', 'ऊपर पूरा सीधा'),
        id: 'lockout',
        cue: const Phrase('Stand all the way up and squeeze your glutes', 'पूरा सीधा खड़े हों, कूल्हे टाइट करें'),
        timing: CheckTiming.atRest,
        value: (p) => p.hipAngle(),
        atLeast: 165,
        joints: (p) => {p.near.hip},
      ),
      rangeCheck(
        label: const Phrase('Hips above the knees', 'कूल्हे घुटनों से ऊपर'),
        id: 'hips_too_low',
        cue: const Phrase('Hips too low, hinge more at the hips', 'कूल्हे बहुत नीचे हैं, कूल्हों से ज़्यादा झुकें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.kneeAngle(),
        atLeast: 75,
        joints: (p) => {p.near.hip, p.near.knee},
        priority: Priority.detail,
      ),
    ],
  ),
];
