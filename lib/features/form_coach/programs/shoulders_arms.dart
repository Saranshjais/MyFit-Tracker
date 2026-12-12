import 'dart:math' as math;

import '../engine/form_program.dart';
import '../engine/phrases.dart';
import '../engine/pose.dart';
import '../engine/pose_view.dart';
import 'analysis_presets.dart';
import 'common_checks.dart';

/// Wrist height above the shoulder in torso lengths × 100.
double _pressHeight(PoseView p) => 100 * p.sides((s) => p.above(s.wrist, s.shoulder));

double _elbows(PoseView p) => p.sides((s) => p.elbowAngle(s));

/// The more bent of the two elbows, when both arms are seen.
Measure? _minElbowAngle(PoseView p) => measureIf(
  p,
  const [...shoulders, ...elbows, ...wrists],
  () => math.min(p.elbowAngle(SideJoints.left), p.elbowAngle(SideJoints.right)),
  MeasureUnit.degrees,
);

const _pressEvenly = Phrase('Press both arms evenly', 'दोनों हाथ बराबर ऊपर दबाएँ');
const _pressUp = Phrase('Press all the way up', 'पूरा ऊपर तक दबाएँ');

const _curlUp = Phrase('Curl all the way up', 'पूरा ऊपर तक मोड़ें');
const _curlDown = Phrase('Lower all the way down until your arms are straight', 'हाथ पूरे सीधे होने तक नीचे लाएँ');

FormProgram _curl(String name) => FormProgram(
  exercise: name,
  analysis: curlPreset(),
  view: CameraView.side,
  needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip},
  setup: Setups.standSide,
  driver: Driver((p) => p.elbowAngle(), workIsLower: true, minRange: 45),
  metrics: {'lean': (p) => p.torsoLean},
  goodRep: const Phrase('Good curl', 'बढ़िया'),
  checks: [
    leanBack(),
    elbowsPinned(),
    noSwing(),
    rangeCheck(
      label: const Phrase('Full curl at the top', 'ऊपर पूरा मोड़'),
      id: 'top',
      cue: _curlUp,
      timing: CheckTiming.atPeak,
      value: (p) => p.elbowAngle(),
      atMost: 75,
      joints: (p) => {p.near.elbow, p.near.wrist},
    ),
    rangeCheck(
      label: const Phrase('Full stretch at the bottom', 'नीचे पूरा खिंचाव'),
      id: 'bottom',
      cue: _curlDown,
      timing: CheckTiming.atRest,
      value: (p) => p.elbowAngle(),
      atLeast: 145,
      joints: (p) => {p.near.elbow},
    ),
    tempo(maxSpeed: 300, direction: -1, joints: (p) => {p.near.elbow, p.near.wrist}),
  ],
);

final shoulderArmPrograms = <FormProgram>[
  FormProgram(
    exercise: 'Shoulder Press',
    analysis: pressPreset(),
    view: CameraView.front,
    otherViews: const {CameraView.side},
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist},
    setup: const Phrase(
      'Face the phone from about 2 m away, phone at chest height. Stand side-on to check your back.',
      'फ़ोन से लगभग 2 मीटर दूर उसकी ओर मुँह करें, फ़ोन छाती की ऊँचाई पर। पीठ चेक करवानी हो तो साइड से खड़े हों।',
    ),
    driver: const Driver(_pressHeight, workIsLower: false, minRange: 35),
    checks: [
      leanBack(cue: Cues.archBack, priority: Priority.safety),
      wristsOverElbows(),
      evenArms(cue: _pressEvenly),
      rangeCheck(
        label: const Phrase('Arms straight overhead', 'सिर के ऊपर हाथ सीधे'),
        id: 'lockout',
        cue: _pressUp,
        timing: CheckTiming.atPeak,
        value: _elbows,
        atLeast: 155,
        joints: (p) => p.isFront ? elbows : {p.near.elbow},
      ),
      rangeCheck(
        label: const Phrase('Elbows down to shoulder height', 'कोहनियाँ कंधे की ऊँचाई तक'),
        unit: MeasureUnit.torso,
        id: 'depth',
        cue: const Phrase('Lower until your elbows reach shoulder height', 'कोहनियाँ कंधे की ऊँचाई तक नीचे लाएँ'),
        timing: CheckTiming.atRest,
        value: (p) => p.sides((s) => p.above(s.elbow, s.shoulder)),
        atMost: 0.15,
        joints: (p) => p.isFront ? elbows : {p.near.elbow},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Overhead Press',
    analysis: pressPreset(),
    view: CameraView.side,
    otherViews: const {CameraView.front},
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip},
    setup: const Phrase(
      'Stand side-on to the phone, about 2.5 m away. Face the phone to check both arms are even.',
      'फ़ोन से लगभग 2.5 मीटर दूर साइड से खड़े हों। दोनों हाथ बराबर हैं यह देखना हो तो फ़ोन की ओर मुँह करें।',
    ),
    driver: const Driver(_pressHeight, workIsLower: false, minRange: 35),
    checks: [
      leanBack(
        cue: const Phrase("Squeeze your glutes, don't lean back", 'कूल्हे टाइट करें, पीछे न झुकें'),
        priority: Priority.safety,
      ),
      FormCheck(
        id: 'legs_straight',
        cue: const Phrase('Keep your legs straight, press with your shoulders', 'पैर सीधे रखें, कंधों से दबाएँ'),
        label: const Phrase('Legs straight', 'पैर सीधे'),
        views: const {CameraView.side},
        test: (p, _) {
          if (!p.sees(p.near.knee) || !p.sees(p.near.ankle)) return null;
          return faultIf(p.kneeAngle() < 160, {p.near.knee});
        },
        measure: (p, _) =>
            measureIf(p, [p.near.hip, p.near.knee, p.near.ankle], () => p.kneeAngle(), MeasureUnit.degrees),
        target: const CheckTarget(atLeast: 160),
      ),
      wristsOverElbows(),
      evenArms(cue: _pressEvenly),
      FormCheck(
        id: 'bar_over_head',
        cue: const Phrase(
          'Finish with the bar over your head, not in front',
          'बार को सिर के ठीक ऊपर ले जाएँ, आगे नहीं',
        ),
        label: const Phrase('Bar over the head', 'बार सिर के ऊपर'),
        timing: CheckTiming.atPeak,
        views: const {CameraView.side},
        test: (p, _) => faultIf(p.ahead(p.near.wrist, p.near.shoulder) > 0.25, {p.near.wrist}),
        measure: (p, _) => measureIf(
          p,
          [p.near.wrist, p.near.shoulder],
          () => p.ahead(p.near.wrist, p.near.shoulder),
          MeasureUnit.torso,
        ),
        target: const CheckTarget(atMost: 0.25),
      ),
      rangeCheck(
        label: const Phrase('Arms locked out overhead', 'सिर के ऊपर हाथ पूरे सीधे'),
        id: 'lockout',
        cue: const Phrase('Lock your arms out overhead', 'हाथ सिर के ऊपर पूरे सीधे करें'),
        timing: CheckTiming.atPeak,
        value: _elbows,
        atLeast: 160,
        joints: (p) => p.isFront ? elbows : {p.near.elbow},
      ),
      rangeCheck(
        label: const Phrase('Bar down to the collarbone', 'बार कॉलरबोन तक'),
        unit: MeasureUnit.torso,
        id: 'depth',
        cue: const Phrase('Lower the bar to your collarbone', 'बार को हंसली (कॉलरबोन) तक नीचे लाएँ'),
        timing: CheckTiming.atRest,
        value: (p) => p.sides((s) => p.above(s.wrist, s.shoulder)),
        atMost: 0.25,
        joints: (p) => p.isFront ? wrists : {p.near.wrist},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Lateral Raise',
    analysis: raisePreset(point: TrackedPoints.wrist, main: Lives.shoulder),
    view: CameraView.front,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip},
    setup: Setups.standFront,
    driver: Driver((p) => p.sides((s) => p.armRaise(s)), workIsLower: false, minRange: 35),
    goodRep: const Phrase('Good raise', 'बढ़िया'),
    checks: [
      // Shoulder points rise a little as the arms lift, so allow more here.
      noShrug(keep: 0.6),
      FormCheck(
        id: 'too_high',
        cue: Cues.stopAtShoulder,
        label: const Phrase('No higher than the shoulders', 'कंधों से ऊपर नहीं'),
        test: (p, _) => eachSide((s) => faultIf(p.armRaise(s) > 110, {s.elbow, s.wrist})),
        measure: (p, _) => measureIf(
          p,
          const [...shoulders, ...elbows, Joint.leftHip, Joint.rightHip],
          () => math.max(p.armRaise(SideJoints.left), p.armRaise(SideJoints.right)),
          MeasureUnit.degrees,
        ),
        target: const CheckTarget(atMost: 110),
      ),
      FormCheck(
        id: 'even',
        cue: const Phrase('Raise both arms evenly', 'दोनों हाथ बराबर उठाएँ'),
        label: const Phrase('Arms even', 'दोनों हाथ बराबर'),
        timing: CheckTiming.whileMoving,
        test: (p, _) => faultIf((p.armRaise(SideJoints.left) - p.armRaise(SideJoints.right)).abs() > 20, wrists),
        measure: (p, _) => measureIf(
          p,
          const [...shoulders, ...elbows, Joint.leftHip, Joint.rightHip],
          () => (p.armRaise(SideJoints.left) - p.armRaise(SideJoints.right)).abs(),
          MeasureUnit.degrees,
        ),
        target: const CheckTarget(atMost: 20),
      ),
      FormCheck(
        id: 'straight_arms',
        cue: Cues.armsAlmostStraight,
        label: const Phrase('Arms almost straight', 'हाथ लगभग सीधे'),
        priority: Priority.detail,
        test: (p, _) => eachSide((s) => faultIf(p.elbowAngle(s) < 130, {s.elbow})),
        measure: (p, _) => _minElbowAngle(p),
        target: const CheckTarget(atLeast: 130),
      ),
      rangeCheck(
        label: const Phrase('Arms up to shoulder height', 'हाथ कंधे की ऊँचाई तक'),
        id: 'height',
        cue: Cues.raiseToShoulder,
        timing: CheckTiming.atPeak,
        value: (p) => p.sides((s) => p.armRaise(s)),
        atLeast: 70,
        joints: (_) => elbows,
      ),
    ],
  ),

  FormProgram(
    exercise: 'Front Raise',
    analysis: raisePreset(point: TrackedPoints.wrist, main: Lives.shoulder),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip},
    setup: Setups.standSide,
    driver: Driver((p) => p.armRaise(), workIsLower: false, minRange: 35),
    metrics: {'lean': (p) => p.torsoLean},
    checks: [
      leanBack(maxLean: 12, cue: const Phrase("Don't lean back to lift", 'उठाने के लिए पीछे न झुकें')),
      noSwing(maxRange: 10),
      FormCheck(
        id: 'too_high',
        cue: Cues.stopAtShoulder,
        label: const Phrase('No higher than the shoulders', 'कंधों से ऊपर नहीं'),
        test: (p, _) => faultIf(p.armRaise() > 110, {p.near.elbow, p.near.wrist}),
        measure: (p, _) =>
            measureIf(p, [p.near.hip, p.near.shoulder, p.near.elbow], () => p.armRaise(), MeasureUnit.degrees),
        target: const CheckTarget(atMost: 110),
      ),
      FormCheck(
        id: 'straight_arms',
        cue: Cues.armsAlmostStraight,
        label: const Phrase('Arms almost straight', 'हाथ लगभग सीधे'),
        priority: Priority.detail,
        test: (p, _) => faultIf(p.elbowAngle() < 140, {p.near.elbow}),
        measure: (p, _) =>
            measureIf(p, [p.near.shoulder, p.near.elbow, p.near.wrist], () => p.elbowAngle(), MeasureUnit.degrees),
        target: const CheckTarget(atLeast: 140),
      ),
      rangeCheck(
        label: const Phrase('Arms up to shoulder height', 'हाथ कंधे की ऊँचाई तक'),
        id: 'height',
        cue: Cues.raiseToShoulder,
        timing: CheckTiming.atPeak,
        value: (p) => p.armRaise(),
        atLeast: 70,
        joints: (p) => {p.near.wrist},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Rear Delt Fly',
    analysis: raisePreset(
      point: TrackedPoints.wrist,
      main: Lives.shoulder,
      phases: phaseNames(
        const Phrase('Start', 'शुरुआत'),
        const Phrase('Raise', 'उठाना'),
        const Phrase('Squeeze', 'दबाव'),
        const Phrase('Lower', 'नीचे लाना'),
      ),
    ),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip, JointRole.knee},
    setup: Setups.standSide,
    limited: const Phrase(
      'From the side the coach sees your back angle well and your arm path only roughly.',
      'साइड से कोच पीठ का कोण अच्छी तरह देखता है, हाथों का रास्ता मोटे तौर पर।',
    ),
    driver: Driver((p) => 100 * p.above(p.near.wrist, p.near.shoulder), workIsLower: false, minRange: 25),
    metrics: {'lean': (p) => p.torsoLean},
    checks: [
      FormCheck(
        id: 'bend_over',
        cue: const Phrase('Bend forward more, chest towards the floor', 'आगे और झुकें, छाती ज़मीन की ओर'),
        label: const Phrase('Bent over', 'आगे झुके'),
        timing: CheckTiming.atPeak,
        test: (p, _) => faultIf(p.torsoLean < 45, {p.near.shoulder, p.near.hip}),
        measure: (p, _) => measureIf(p, [p.near.shoulder, p.near.hip], () => p.torsoLean, MeasureUnit.degrees),
        target: const CheckTarget(atLeast: 45),
      ),
      noSwing(
        maxRange: 15,
        cue: const Phrase('Keep your body still, move only your arms', 'शरीर स्थिर रखें, सिर्फ़ हाथ चलाएँ'),
      ),
      rangeCheck(
        label: const Phrase('Arms out to shoulder level', 'हाथ कंधे के स्तर तक'),
        unit: MeasureUnit.torso,
        id: 'height',
        cue: const Phrase('Raise your arms out to shoulder level', 'हाथ बगल से कंधे के स्तर तक उठाएँ'),
        timing: CheckTiming.atPeak,
        value: (p) => p.above(p.near.wrist, p.near.shoulder),
        atLeast: -0.25,
        joints: (p) => {p.near.wrist, p.near.elbow},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Face Pull',
    analysis: pullPreset(slowerCue: SlowerCues.controlReturn),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip},
    setup: Setups.machineSide,
    driver: Driver((p) => p.elbowAngle(), workIsLower: true, minRange: 40),
    checks: [
      leanBack(),
      FormCheck(
        id: 'hands_high',
        cue: const Phrase('Pull towards your face, hands high', 'चेहरे की ओर खींचें, हाथ ऊँचे रखें'),
        label: const Phrase('Hands up by the face', 'हाथ चेहरे के पास ऊपर'),
        timing: CheckTiming.atPeak,
        test: (p, _) => faultIf(p.above(p.near.wrist, p.near.shoulder) < 0.1, {p.near.wrist}),
        measure: (p, _) => measureIf(
          p,
          [p.near.wrist, p.near.shoulder],
          () => p.above(p.near.wrist, p.near.shoulder),
          MeasureUnit.torso,
        ),
        target: const CheckTarget(atLeast: 0.1),
      ),
      rangeCheck(
        label: const Phrase('Elbows back past the shoulders', 'कोहनियाँ कंधों से पीछे'),
        unit: MeasureUnit.torso,
        id: 'depth',
        cue: const Phrase('Pull further, elbows back past your shoulders', 'और खींचें, कोहनियाँ कंधों से पीछे'),
        timing: CheckTiming.atPeak,
        value: (p) => p.ahead(p.near.elbow, p.near.shoulder),
        atMost: 0.1,
        joints: (p) => {p.near.elbow},
      ),
      tempo(
        maxSpeed: 300,
        direction: -1,
        cue: const Phrase('Let the rope back slowly', 'रस्सी को धीरे से वापस जाने दें'),
        joints: (p) => {p.near.elbow},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Dumbbell Shrug',
    analysis: raisePreset(
      point: TrackedPoints.shoulder,
      main: Lives.shoulderLift,
      phases: phaseNames(
        const Phrase('Start', 'शुरुआत'),
        const Phrase('Shrug', 'कंधे उठाना'),
        const Phrase('Hold', 'रुकना'),
        const Phrase('Lower', 'नीचे लाना'),
      ),
    ),
    view: CameraView.front,
    needs: const {JointRole.ear, JointRole.shoulder, JointRole.elbow, JointRole.wrist},
    setup: const Phrase(
      'Face the phone from about 1.5 m away, phone at shoulder height',
      'फ़ोन से लगभग 1.5 मीटर दूर उसकी ओर मुँह करें, फ़ोन कंधे की ऊँचाई पर',
    ),
    limited: const Phrase(
      'Shrugs are a small movement. Stand still at the start so the coach can measure your normal shoulder height.',
      'श्रग छोटी हरकत है। शुरू में स्थिर खड़े हों ताकि कोच कंधों की सामान्य ऊँचाई नाप सके।',
    ),
    driver: Driver((p) => 100 * p.neck, workIsLower: true, minRange: 6, reversal: 2.5, movingSpeed: 3),
    checks: [
      FormCheck(
        id: 'straight_arms',
        cue: const Phrase('Keep your arms straight, lift with your shoulders', 'हाथ सीधे रखें, कंधों से उठाएँ'),
        label: const Phrase('Arms straight', 'हाथ सीधे'),
        test: (p, _) => eachSide((s) => faultIf(p.elbowAngle(s) < 150, {s.elbow})),
        measure: (p, _) => _minElbowAngle(p),
        target: const CheckTarget(atLeast: 150),
      ),
      FormCheck(
        id: 'even',
        cue: const Phrase('Lift both shoulders evenly', 'दोनों कंधे बराबर उठाएँ'),
        label: const Phrase('Shoulders level', 'कंधे बराबर'),
        timing: CheckTiming.whileMoving,
        test: (p, _) => faultIf(p.fromLevel(Joint.leftShoulder, Joint.rightShoulder) > 8, shoulders),
        measure: (p, _) =>
            measureIf(p, shoulders, () => p.fromLevel(Joint.leftShoulder, Joint.rightShoulder), MeasureUnit.degrees),
        target: const CheckTarget(atMost: 8),
      ),
      FormCheck(
        id: 'height',
        cue: const Phrase('Lift your shoulders higher, towards your ears', 'कंधे और ऊपर, कानों की ओर उठाएँ'),
        label: const Phrase('Shoulders up to the ears', 'कंधे कानों की ओर'),
        timing: CheckTiming.atPeak,
        priority: Priority.range,
        test: (p, _) {
          final base = p.baseline.neck;
          if (base == null) return null;
          return faultIf(base - p.neck < 0.07, shoulders);
        },
        measure: (p, _) {
          final base = p.baseline.neck;
          if (base == null) return null;
          return measureIf(
            p,
            const [Joint.leftEar, Joint.rightEar, ...shoulders],
            () => base - p.neck,
            MeasureUnit.torso,
          );
        },
        target: const CheckTarget(atLeast: 0.07),
      ),
    ],
  ),

  // --- Arms -----------------------------------------------------------------
  _curl('Biceps Curl'),
  _curl('Barbell Curl'),
  _curl('Hammer Curl'),

  FormProgram(
    exercise: 'Preacher Curl',
    analysis: curlPreset(),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist},
    setup: Setups.benchSide,
    viewCue: Setups.seeFromSide,
    limited: const Phrase(
      'The pad hides part of your arm. Range and speed are checked.',
      'पैड हाथ का कुछ हिस्सा छुपा देता है। रेंज और रफ़्तार चेक होती है।',
    ),
    driver: Driver((p) => p.elbowAngle(), workIsLower: true, minRange: 40),
    checks: [
      rangeCheck(
        label: const Phrase('Full curl at the top', 'ऊपर पूरा मोड़'),
        id: 'top',
        cue: _curlUp,
        timing: CheckTiming.atPeak,
        value: (p) => p.elbowAngle(),
        atMost: 70,
        joints: (p) => {p.near.elbow},
      ),
      rangeCheck(
        label: const Phrase('Stretch at the bottom', 'नीचे खिंचाव'),
        id: 'bottom',
        cue: const Phrase('Lower until your arms are nearly straight', 'हाथ लगभग सीधे होने तक नीचे लाएँ'),
        timing: CheckTiming.atRest,
        value: (p) => p.elbowAngle(),
        atLeast: 140,
        joints: (p) => {p.near.elbow},
      ),
      tempo(
        maxSpeed: 250,
        direction: -1,
        cue: const Phrase("Lower slowly, don't drop the weight", 'धीरे नीचे लाएँ, वज़न गिराएँ नहीं'),
        priority: Priority.technique,
        joints: (p) => {p.near.elbow, p.near.wrist},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Triceps Pushdown',
    analysis: raisePreset(
      point: TrackedPoints.wrist,
      main: Lives.elbow,
      slowerCue: SlowerCues.returnSlower,
      phases: phaseNames(
        const Phrase('Top', 'ऊपर'),
        const Phrase('Push down', 'नीचे दबाना'),
        const Phrase('Lockout', 'सीधे'),
        const Phrase('Return', 'वापस'),
      ),
    ),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip},
    setup: Setups.machineSide,
    driver: Driver((p) => p.elbowAngle(), workIsLower: false, minRange: 40),
    metrics: {'lean': (p) => p.torsoLean},
    checks: [
      elbowsPinned(maxAngle: 30),
      leanForward(maxLean: 30, cue: const Phrase('Stand more upright', 'थोड़ा और सीधे खड़े हों')),
      noSwing(
        cue: const Phrase('Keep your body still, bend only at the elbows', 'शरीर स्थिर रखें, सिर्फ़ कोहनी मोड़ें'),
      ),
      rangeCheck(
        label: const Phrase('Arms straight at the bottom', 'नीचे हाथ सीधे'),
        id: 'lockout',
        cue: const Phrase('Straighten your arms fully at the bottom', 'नीचे हाथ पूरे सीधे करें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.elbowAngle(),
        atLeast: 155,
        joints: (p) => {p.near.elbow},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Overhead Triceps Extension',
    analysis: raisePreset(
      point: TrackedPoints.wrist,
      main: Lives.elbow,
      phases: phaseNames(
        const Phrase('Stretch', 'खिंचाव'),
        const Phrase('Extend', 'सीधा करना'),
        const Phrase('Lockout', 'सीधे'),
        const Phrase('Lower', 'नीचे लाना'),
      ),
    ),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip},
    setup: Setups.standSide,
    driver: Driver((p) => p.elbowAngle(), workIsLower: false, minRange: 40),
    checks: [
      leanBack(cue: Cues.archBack, priority: Priority.safety),
      FormCheck(
        id: 'elbows_up',
        cue: const Phrase('Keep your elbows pointing up', 'कोहनियाँ ऊपर की ओर रखें'),
        label: const Phrase('Elbows pointing up', 'कोहनियाँ ऊपर की ओर'),
        // At the bottom of each rep, not while getting the weight overhead.
        timing: CheckTiming.atRest,
        test: (p, _) => faultIf(p.fromUp(p.near.shoulder, p.near.elbow) > 35, {p.near.elbow}),
        measure: (p, _) => measureIf(
          p,
          [p.near.shoulder, p.near.elbow],
          () => p.fromUp(p.near.shoulder, p.near.elbow),
          MeasureUnit.degrees,
        ),
        target: const CheckTarget(atMost: 35),
      ),
      rangeCheck(
        label: const Phrase('Arms straight overhead', 'सिर के ऊपर हाथ सीधे'),
        id: 'lockout',
        cue: Cues.straightenArms,
        timing: CheckTiming.atPeak,
        value: (p) => p.elbowAngle(),
        atLeast: 150,
        joints: (p) => {p.near.elbow},
      ),
      rangeCheck(
        label: const Phrase('Deep stretch behind the head', 'सिर के पीछे गहरा खिंचाव'),
        id: 'depth',
        cue: const Phrase('Lower the weight further behind your head', 'वज़न सिर के पीछे और नीचे ले जाएँ'),
        timing: CheckTiming.atRest,
        value: (p) => p.elbowAngle(),
        atMost: 100,
        joints: (p) => {p.near.elbow},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Skull Crusher',
    analysis: pressDownPreset(
      point: TrackedPoints.wrist,
      phases: phaseNames(
        const Phrase('Lockout', 'ऊपर सीधे'),
        const Phrase('Lower', 'नीचे लाना'),
        const Phrase('Bottom', 'नीचे'),
        const Phrase('Extend', 'सीधा करना'),
      ),
    ),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist},
    setup: Setups.benchSide,
    viewCue: Setups.seeFromSide,
    driver: Driver((p) => p.elbowAngle(), workIsLower: true, minRange: 40),
    metrics: {'upper_arm': (p) => p.fromUp(p.near.shoulder, p.near.elbow)},
    checks: [
      tempo(
        maxSpeed: 250,
        direction: 1,
        cue: const Phrase('Lower the bar slowly, it is near your face', 'बार धीरे नीचे लाएँ, यह चेहरे के पास है'),
        priority: Priority.safety,
        joints: (p) => {p.near.wrist},
      ),
      FormCheck(
        id: 'upper_arm_still',
        cue: const Phrase(
          'Keep your upper arms still, bend only at the elbows',
          'बाजू का ऊपरी हिस्सा स्थिर रखें, सिर्फ़ कोहनी मोड़ें',
        ),
        label: const Phrase('Upper arms still', 'बाजू स्थिर'),
        timing: CheckTiming.perRep,
        test: (p, m) => faultIf(m.range('upper_arm') > 25, {p.near.shoulder, p.near.elbow}),
        measure: (p, m) => m.stats.containsKey('upper_arm') ? Measure(m.range('upper_arm'), MeasureUnit.degrees) : null,
        target: const CheckTarget(atMost: 25),
      ),
      rangeCheck(
        label: const Phrase('Bar down to the forehead', 'बार माथे तक'),
        id: 'depth',
        cue: const Phrase('Lower the bar closer to your forehead', 'बार को माथे के और पास लाएँ'),
        timing: CheckTiming.atPeak,
        value: (p) => p.elbowAngle(),
        atMost: 100,
        joints: (p) => {p.near.elbow},
      ),
      rangeCheck(
        label: const Phrase('Arms straight at the top', 'ऊपर हाथ सीधे'),
        id: 'lockout',
        cue: Cues.straightenArms,
        timing: CheckTiming.atRest,
        value: (p) => p.elbowAngle(),
        atLeast: 150,
        joints: (p) => {p.near.elbow},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Bench Dips',
    analysis: pressDownPreset(point: TrackedPoints.shoulder),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip},
    setup: Setups.benchSide,
    viewCue: Setups.seeFromSide,
    driver: Driver((p) => p.elbowAngle(), workIsLower: true, minRange: 35),
    checks: [
      rangeCheck(
        label: const Phrase('Not too deep', 'ज़्यादा नीचे नहीं'),
        id: 'too_deep',
        cue: const Phrase("Don't go too deep, stop at 90 degrees", 'बहुत नीचे न जाएँ, 90 डिग्री पर रुकें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.elbowAngle(),
        atLeast: 70,
        joints: (p) => {p.near.shoulder, p.near.elbow},
        priority: Priority.safety,
      ),
      FormCheck(
        id: 'close_to_bench',
        cue: const Phrase('Keep your back close to the bench', 'पीठ बेंच के पास रखें'),
        label: const Phrase('Back close to the bench', 'पीठ बेंच के पास'),
        test: (p, _) => faultIf(p.across(p.near.hip, p.near.wrist) > 0.4, {p.near.hip}),
        measure: (p, _) =>
            measureIf(p, [p.near.hip, p.near.wrist], () => p.across(p.near.hip, p.near.wrist), MeasureUnit.torso),
        target: const CheckTarget(atMost: 0.4),
      ),
      rangeCheck(
        label: const Phrase('Elbows to 90 degrees', 'कोहनियाँ 90 डिग्री तक'),
        id: 'depth',
        cue: const Phrase(
          'Lower until your elbows are bent to 90 degrees',
          'कोहनियाँ 90 डिग्री तक मोड़ते हुए नीचे जाएँ',
        ),
        timing: CheckTiming.atPeak,
        value: (p) => p.elbowAngle(),
        atMost: 105,
        joints: (p) => {p.near.elbow},
      ),
      rangeCheck(
        label: const Phrase('Arms straight at the top', 'ऊपर हाथ सीधे'),
        id: 'lockout',
        cue: const Phrase('Push up until your arms are straight', 'हाथ सीधे होने तक ऊपर उठें'),
        timing: CheckTiming.atRest,
        value: (p) => p.elbowAngle(),
        atLeast: 150,
        joints: (p) => {p.near.elbow},
      ),
    ],
  ),
];
