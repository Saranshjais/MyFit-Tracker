import 'dart:math' as math;

import '../engine/form_program.dart';
import '../engine/phrases.dart';
import '../engine/pose.dart';
import '../engine/pose_view.dart';
import 'analysis_presets.dart';
import 'common_checks.dart';

/// Squat depth: hip height above the knee, in shin lengths. About 1 standing,
/// 0 with thighs parallel to the floor, below 0 deeper. Works side-on and
/// facing the phone.
double squatDepth(PoseView p) => p.sides((s) {
  final shin = math.max(1.0, p[s.ankle].dy - p[s.knee].dy);
  return (p[s.knee].dy - p[s.hip].dy) / shin;
});

const _goLower = Phrase('Go lower, thighs at least parallel', 'और नीचे जाएँ, जांघें ज़मीन के समानांतर हों');
const _niceDepth = Phrase('Nice depth', 'बढ़िया गहराई');

FormProgram _squat(String name, {required double maxLean}) => FormProgram(
  exercise: name,
  analysis: squatPreset(),
  view: CameraView.side,
  otherViews: const {CameraView.front},
  needs: const {JointRole.shoulder, JointRole.hip, JointRole.knee, JointRole.ankle},
  setup: const Phrase(
    'Stand side-on to the phone, about 2.5 m away, phone at hip height. Face the phone instead to check your knees.',
    'फ़ोन से लगभग 2.5 मीटर दूर साइड से खड़े हों, फ़ोन कूल्हे की ऊँचाई पर। घुटने चेक करवाने हों तो फ़ोन की ओर मुँह करें।',
  ),
  driver: Driver((p) => 100 * squatDepth(p), workIsLower: true, minRange: 35),
  goodRep: _niceDepth,
  checks: [
    kneesOut(),
    evenWeight(),
    heelsDown(),
    leanForward(maxLean: maxLean, timing: CheckTiming.atPeak),
    rangeCheck(
      label: const Phrase('Hips down to knee height', 'कूल्हे घुटनों की ऊँचाई तक'),
      // Hip height above the knee, as a share of the shin.
      unit: MeasureUnit.percent,
      unitScale: 100,
      id: 'depth',
      cue: _goLower,
      timing: CheckTiming.atPeak,
      value: squatDepth,
      atMost: 0.3,
      joints: (p) => p.isFront ? {...hips, ...knees} : {p.near.hip, p.near.knee},
    ),
    rangeCheck(
      label: const Phrase('Standing tall at the top', 'ऊपर पूरा सीधा'),
      id: 'lockout',
      cue: Cues.standTallTop,
      timing: CheckTiming.atRest,
      value: (p) => p.kneeAngle(),
      atLeast: 160,
      joints: (p) => {p.near.knee, p.near.hip},
      priority: Priority.detail,
      views: const {CameraView.side},
    ),
  ],
);

/// Near knee angle when the leg is seen.
Measure? _knee(PoseView p) =>
    measureIf(p, [p.near.hip, p.near.knee, p.near.ankle], () => p.kneeAngle(), MeasureUnit.degrees);

const _lungeDepth = Phrase(
  'Lower until both knees are bent to 90 degrees',
  'नीचे जाएँ, दोनों घुटने 90 डिग्री तक मुड़ें',
);

final legPrograms = <FormProgram>[
  _squat('Squat', maxLean: 55),
  _squat('Goblet Squat', maxLean: 45),

  FormProgram(
    exercise: 'Leg Press',
    analysis: squatPreset(point: TrackedPoints.ankle),
    view: CameraView.side,
    needs: const {JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.machineSide,
    viewCue: Setups.seeFromSide,
    limited: const Phrase(
      'The machine hides some joints. Knee bend and lockout are checked from the side.',
      'मशीन कुछ जोड़ छुपा देती है। साइड से घुटनों का मुड़ना और लॉक होना चेक होता है।',
    ),
    driver: Driver((p) => p.kneeAngle(), workIsLower: true, minRange: 30),
    checks: [
      rangeCheck(
        label: const Phrase('Knees soft at the top', 'ऊपर घुटने हल्के मुड़े'),
        id: 'locked_knees',
        cue: const Phrase("Don't lock your knees at the top", 'ऊपर घुटने लॉक न करें'),
        timing: CheckTiming.atRest,
        value: (p) => p.kneeAngle(),
        atMost: 176,
        joints: (p) => {p.near.knee},
        priority: Priority.safety,
      ),
      FormCheck(
        id: 'too_deep',
        cue: const Phrase("Don't go so deep that your hips lift", 'इतना नीचे न जाएँ कि कूल्हे उठ जाएँ'),
        label: const Phrase('Hips stay down', 'कूल्हे नीचे टिके'),
        timing: CheckTiming.atPeak,
        priority: Priority.safety,
        test: (p, _) {
          if (!p.sees(p.near.shoulder)) return null;
          return faultIf(p.hipAngle() < 50, {p.near.hip});
        },
        measure: (p, _) =>
            measureIf(p, [p.near.shoulder, p.near.hip, p.near.knee], () => p.hipAngle(), MeasureUnit.degrees),
        target: const CheckTarget(atLeast: 50),
      ),
      rangeCheck(
        label: const Phrase('Knees to 90 degrees', 'घुटने 90 डिग्री तक'),
        id: 'depth',
        cue: const Phrase('Lower the sled until your knees reach 90 degrees', 'घुटने 90 डिग्री तक मोड़ें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.kneeAngle(),
        atMost: 100,
        joints: (p) => {p.near.knee},
      ),
      tempo(maxSpeed: 250, direction: 1, joints: (p) => {p.near.knee}),
    ],
  ),

  FormProgram(
    exercise: 'Romanian Deadlift',
    analysis: hingePreset(),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.wrist, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.standSide,
    driver: Driver((p) => p.hipAngle(), workIsLower: true, minRange: 30),
    goodRep: const Phrase('Good hinge', 'बढ़िया'),
    checks: [
      backFlat(),
      FormCheck(
        id: 'knees_soft',
        cue: const Phrase(
          'Keep your knees only slightly bent, push your hips back',
          'घुटने बस हल्के मोड़ें, कूल्हे पीछे धकेलें',
        ),
        label: const Phrase('Knees only slightly bent', 'घुटने बस हल्के मुड़े'),
        timing: CheckTiming.whileMoving,
        test: (p, _) => faultIf(p.kneeAngle() < 140, {p.near.knee}),
        measure: (p, _) => _knee(p),
        target: const CheckTarget(atLeast: 140),
      ),
      FormCheck(
        id: 'bar_close',
        cue: Cues.barClose,
        label: const Phrase('Bar close to the legs', 'बार पैरों के पास'),
        timing: CheckTiming.whileMoving,
        test: (p, _) => faultIf(p.ahead(p.near.wrist, p.near.ankle) > 0.35, {p.near.wrist}),
        measure: (p, _) =>
            measureIf(p, [p.near.wrist, p.near.ankle], () => p.ahead(p.near.wrist, p.near.ankle), MeasureUnit.torso),
        target: const CheckTarget(atMost: 0.35),
      ),
      rangeCheck(
        label: const Phrase('Deep enough hinge', 'काफ़ी झुकाव'),
        id: 'depth',
        cue: const Phrase('Hinge further, push your hips back more', 'और झुकें, कूल्हे और पीछे करें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.hipAngle(),
        atMost: 125,
        joints: (p) => {p.near.hip},
      ),
      rangeCheck(
        label: const Phrase('Standing tall at the top', 'ऊपर पूरा सीधा'),
        id: 'lockout',
        cue: Cues.standTallTop,
        timing: CheckTiming.atRest,
        value: (p) => p.hipAngle(),
        atLeast: 160,
        joints: (p) => {p.near.hip},
        priority: Priority.detail,
      ),
    ],
  ),

  FormProgram(
    exercise: 'Walking Lunge',
    analysis: squatPreset(main: Lives.frontKnee),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: const Phrase(
      'Lunge in place, side-on to the phone, about 2.5 m away',
      'लंजेस एक ही जगह पर करें, फ़ोन के साइड में, लगभग 2.5 मीटर दूर',
    ),
    limited: const Phrase(
      'Walking out of the picture pauses the coach. Lunge in place for the best checks.',
      'तस्वीर से बाहर जाने पर कोच रुक जाता है। अच्छी जाँच के लिए एक ही जगह लंज करें।',
    ),
    driver: Driver(
      (p) => math.min(p.kneeAngle(SideJoints.left), p.kneeAngle(SideJoints.right)),
      workIsLower: true,
      minRange: 30,
    ),
    checks: [
      leanForward(maxLean: 25, cue: const Phrase('Keep your chest up and torso upright', 'छाती ऊपर, धड़ सीधा रखें')),
      rangeCheck(
        label: const Phrase('Front knee to 90 degrees', 'आगे का घुटना 90 डिग्री तक'),
        id: 'depth',
        cue: _lungeDepth,
        timing: CheckTiming.atPeak,
        value: (p) => p.kneeAngle(frontLeg(p)),
        atMost: 110,
        joints: (p) => {frontLeg(p).knee},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Bulgarian Split Squat',
    analysis: squatPreset(main: Lives.standingKnee),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.standSide,
    driver: Driver((p) => p.kneeAngle(standingLeg(p)), workIsLower: true, minRange: 30),
    goodRep: _niceDepth,
    checks: [
      leanForward(maxLean: 45),
      rangeCheck(
        label: const Phrase('Front thigh parallel', 'आगे की जांघ समानांतर'),
        id: 'depth',
        cue: const Phrase(
          'Lower until your front thigh is parallel',
          'आगे वाली जांघ ज़मीन के समानांतर होने तक नीचे जाएँ',
        ),
        timing: CheckTiming.atPeak,
        value: (p) => p.kneeAngle(standingLeg(p)),
        atMost: 110,
        joints: (p) => {standingLeg(p).knee},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Leg Extension',
    analysis: raisePreset(
      point: TrackedPoints.ankle,
      main: Lives.knee,
      phases: phaseNames(
        const Phrase('Bottom', 'नीचे'),
        const Phrase('Extend', 'सीधा करना'),
        const Phrase('Hold', 'रुकना'),
        const Phrase('Lower', 'नीचे लाना'),
      ),
    ),
    view: CameraView.side,
    needs: const {JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.machineSide,
    viewCue: Setups.seeFromSide,
    driver: Driver((p) => p.kneeAngle(), workIsLower: false, minRange: 35),
    checks: [
      FormCheck(
        id: 'stay_seated',
        cue: const Phrase('Sit back and keep your hips on the seat', 'पीछे टिककर बैठें, कूल्हे सीट पर रखें'),
        label: const Phrase('Hips on the seat', 'कूल्हे सीट पर'),
        test: (p, _) {
          if (!p.sees(p.near.shoulder)) return null;
          return faultIf(p.torsoLean < -35, {p.near.hip});
        },
        measure: (p, _) => measureIf(p, [p.near.shoulder, p.near.hip], () => -p.torsoLean, MeasureUnit.degrees),
        target: const CheckTarget(atMost: 35),
      ),
      rangeCheck(
        label: const Phrase('Legs straight at the top', 'ऊपर पैर सीधे'),
        id: 'full_extension',
        cue: const Phrase('Straighten your legs fully at the top', 'ऊपर पैर पूरे सीधे करें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.kneeAngle(),
        atLeast: 160,
        joints: (p) => {p.near.knee},
      ),
      tempo(maxSpeed: 250, direction: -1, joints: (p) => {p.near.knee}),
    ],
  ),

  FormProgram(
    exercise: 'Lying Leg Curl',
    analysis: curlPreset(point: TrackedPoints.ankle, main: Lives.knee),
    view: CameraView.side,
    needs: const {JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.machineSide,
    viewCue: Setups.seeFromSide,
    driver: Driver((p) => p.kneeAngle(), workIsLower: true, minRange: 35),
    checks: [
      FormCheck(
        id: 'hips_down',
        cue: const Phrase('Keep your hips pressed into the pad', 'कूल्हे पैड पर दबाए रखें'),
        label: const Phrase('Hips on the pad', 'कूल्हे पैड पर'),
        test: (p, _) {
          if (!p.sees(p.near.shoulder)) return null;
          return faultIf(p.hipAngle() < 140, {p.near.hip});
        },
        measure: (p, _) =>
            measureIf(p, [p.near.shoulder, p.near.hip, p.near.knee], () => p.hipAngle(), MeasureUnit.degrees),
        target: const CheckTarget(atLeast: 140),
      ),
      rangeCheck(
        label: const Phrase('Heels close to the hips', 'एड़ियाँ कूल्हों के पास'),
        id: 'full_curl',
        cue: const Phrase('Curl your heels closer to your hips', 'एड़ियों को कूल्हों के और पास लाएँ'),
        timing: CheckTiming.atPeak,
        value: (p) => p.kneeAngle(),
        atMost: 85,
        joints: (p) => {p.near.knee, p.near.ankle},
      ),
      tempo(maxSpeed: 250, direction: -1, joints: (p) => {p.near.knee}),
    ],
  ),

  FormProgram(
    exercise: 'Standing Calf Raise',
    analysis: raisePreset(
      point: TrackedPoints.heel,
      main: Lives.heelLift,
      phases: phaseNames(
        const Phrase('Bottom', 'नीचे'),
        const Phrase('Rise', 'उठना'),
        const Phrase('Hold', 'रुकना'),
        const Phrase('Lower', 'नीचे लाना'),
      ),
    ),
    view: CameraView.side,
    needs: const {JointRole.hip, JointRole.knee, JointRole.ankle, JointRole.heel, JointRole.toe},
    setup: const Phrase(
      'Put the phone side-on at ankle height, about 1.5 m away, so your feet are clear',
      'फ़ोन को टखने की ऊँचाई पर, साइड में, लगभग 1.5 मीटर दूर रखें ताकि पैर साफ़ दिखें',
    ),
    limited: const Phrase(
      'Foot points are small, so the camera must see your feet clearly.',
      'पैरों के पॉइंट छोटे होते हैं, इसलिए कैमरे को पैर साफ़ दिखने चाहिए।',
    ),
    driver: Driver((p) => p.footTilt, workIsLower: false, minRange: 10, reversal: 3),
    checks: [
      FormCheck(
        id: 'straight_knees',
        cue: const Phrase('Keep your knees straight', 'घुटने सीधे रखें'),
        label: const Phrase('Knees straight', 'घुटने सीधे'),
        test: (p, _) => faultIf(p.kneeAngle() < 155, {p.near.knee}),
        measure: (p, _) => _knee(p),
        target: const CheckTarget(atLeast: 155),
      ),
      rangeCheck(
        label: const Phrase('High on the toes', 'पंजों पर ऊपर'),
        id: 'height',
        cue: const Phrase('Rise higher onto your toes', 'पंजों पर और ऊपर उठें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.footTilt - (p.baseline.footTilt ?? 0),
        atLeast: 15,
        joints: (p) => {p.near.heel},
      ),
      tempo(
        maxSpeed: 120,
        direction: -1,
        cue: const Phrase('Lower your heels slowly', 'एड़ियाँ धीरे-धीरे नीचे लाएँ'),
        joints: (p) => {p.near.heel},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Hip Thrust',
    analysis: raisePreset(
      point: TrackedPoints.hip,
      main: Lives.hip,
      phases: phaseNames(
        const Phrase('Bottom', 'नीचे'),
        const Phrase('Drive up', 'ऊपर उठाना'),
        const Phrase('Squeeze', 'दबाव'),
        const Phrase('Lower', 'नीचे लाना'),
      ),
    ),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.benchSide,
    viewCue: Setups.seeFromSide,
    driver: Driver((p) => p.hipAngle(), workIsLower: false, minRange: 30),
    goodRep: const Phrase('Strong squeeze', 'बढ़िया'),
    checks: [
      FormCheck(
        id: 'no_arch',
        cue: const Phrase(
          "Don't arch your back, stop when your body is straight",
          'कमर को ज़्यादा न मोड़ें, शरीर सीधा होते ही रुकें',
        ),
        timing: CheckTiming.atPeak,
        label: const Phrase('Back not arched', 'कमर ज़्यादा नहीं मुड़ी'),
        priority: Priority.safety,
        test: (p, _) => faultIf(p.belowLine(p.near.hip, p.near.shoulder, p.near.knee) < -0.15, {p.near.hip}),
        measure: (p, _) => measureIf(
          p,
          [p.near.hip, p.near.shoulder, p.near.knee],
          () => -p.belowLine(p.near.hip, p.near.shoulder, p.near.knee),
          MeasureUnit.torso,
        ),
        target: const CheckTarget(atMost: 0.15),
      ),
      rangeCheck(
        label: const Phrase('Hips fully up', 'कूल्हे पूरे ऊपर'),
        id: 'full_extension',
        cue: const Phrase('Push your hips all the way up and squeeze', 'कूल्हे पूरे ऊपर उठाएँ और टाइट करें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.hipAngle(),
        atLeast: 160,
        joints: (p) => {p.near.hip},
      ),
      rangeCheck(
        label: const Phrase('Feet not too close', 'पैर ज़्यादा पास नहीं'),
        id: 'feet_far',
        cue: const Phrase('Move your feet a little further away', 'पैर थोड़ा आगे रखें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.kneeAngle(),
        atLeast: 70,
        joints: (p) => {p.near.knee, p.near.ankle},
        priority: Priority.detail,
      ),
      rangeCheck(
        label: const Phrase('Feet not too far', 'पैर ज़्यादा दूर नहीं'),
        id: 'feet_close',
        cue: const Phrase('Bring your feet a little closer', 'पैर थोड़ा पास रखें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.kneeAngle(),
        atMost: 115,
        joints: (p) => {p.near.knee, p.near.ankle},
        priority: Priority.detail,
      ),
    ],
  ),
];
