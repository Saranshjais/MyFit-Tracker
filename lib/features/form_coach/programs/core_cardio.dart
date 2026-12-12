import 'dart:math' as math;

import '../engine/analysis_profile.dart';
import '../engine/form_program.dart';
import '../engine/phrases.dart';
import '../engine/pose.dart';
import '../engine/pose_view.dart';
import 'analysis_presets.dart';
import 'common_checks.dart';

/// Hands to one side of the hips (Russian twist), torso lengths × 100.
double _twist(PoseView p) => 100 * (p.midWrist.dx - p.midHip.dx) / p.torsoLength;

/// Hip drop below the shoulder–ankle line, both sides together (side plank,
/// facing the phone).
Measure? _sideLine(PoseView p) => measureIf(
  p,
  const [...hips, ...shoulders, Joint.leftAnkle, Joint.rightAnkle],
  () => p.belowLineOf(p.midHip, p.midShoulder, p.midAnkle),
  MeasureUnit.torso,
);

/// The side lower on screen when lying on one side facing the phone.
SideJoints _lowerSide(PoseView p) =>
    p[Joint.leftShoulder].dy >= p[Joint.rightShoulder].dy ? SideJoints.left : SideJoints.right;

const _postureOnly = Phrase(
  'The coach checks your posture: torso and head. Foot strike is too quick to judge.',
  'कोच आपका पोस्चर देखता है: धड़ और सिर। पैर कैसे पड़ते हैं, यह बहुत तेज़ होता है।',
);

final coreCardioPrograms = <FormProgram>[
  FormProgram(
    exercise: 'Plank',
    analysis: holdPreset(),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.floorSide,
    viewCue: const Phrase('Get into position side-on to the phone', 'फ़ोन की ओर साइड करके पोज़िशन लें'),
    isHold: true,
    checks: [
      hipSag(),
      hipPike(),
      headInLine(minAngle: 145),
      FormCheck(
        id: 'elbows_under',
        cue: const Phrase('Put your elbows right under your shoulders', 'कोहनियाँ कंधों के ठीक नीचे रखें'),
        label: const Phrase('Elbows under shoulders', 'कोहनियाँ कंधों के नीचे'),
        priority: Priority.detail,
        test: (p, _) => faultIf(p.across(p.near.elbow, p.near.shoulder) > 0.4, {p.near.elbow}),
        measure: (p, _) => measureIf(
          p,
          [p.near.elbow, p.near.shoulder],
          () => p.across(p.near.elbow, p.near.shoulder),
          MeasureUnit.torso,
        ),
        target: const CheckTarget(atMost: 0.4),
      ),
    ],
  ),

  FormProgram(
    exercise: 'Side Plank',
    analysis: holdPreset(),
    view: CameraView.front,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: const Phrase(
      'Put the phone on the floor about 2 m away, with your chest facing it',
      'फ़ोन को ज़मीन पर लगभग 2 मीटर दूर रखें, आपकी छाती उसकी ओर हो',
    ),
    viewCue: const Phrase('Turn so your chest faces the phone', 'ऐसे मुड़ें कि छाती फ़ोन की ओर हो'),
    isHold: true,
    checks: [
      FormCheck(
        id: 'hip_sag',
        cue: const Phrase('Lift your hips up, keep a straight line', 'कूल्हे ऊपर उठाएँ, शरीर सीधा रखें'),
        label: const Phrase('Hips in line', 'कूल्हे सीध में'),
        priority: Priority.safety,
        test: (p, _) => faultIf(p.belowLineOf(p.midHip, p.midShoulder, p.midAnkle) > 0.15, hips),
        measure: (p, _) => _sideLine(p),
        target: const CheckTarget(atMost: 0.15),
      ),
      FormCheck(
        id: 'hip_pike',
        cue: Cues.hipsHigh,
        label: const Phrase('Hips not piked', 'कूल्हे ज़्यादा ऊपर नहीं'),
        test: (p, _) => faultIf(p.belowLineOf(p.midHip, p.midShoulder, p.midAnkle) < -0.3, hips),
        measure: (p, _) {
          final m = _sideLine(p);
          return m == null ? null : Measure(-m.value, m.unit);
        },
        target: const CheckTarget(atMost: 0.3),
      ),
      FormCheck(
        id: 'elbow_under',
        cue: const Phrase('Put your elbow right under your shoulder', 'कोहनी को कंधे के ठीक नीचे रखें'),
        label: const Phrase('Elbow under the shoulder', 'कोहनी कंधे के नीचे'),
        priority: Priority.detail,
        test: (p, _) {
          final s = _lowerSide(p);
          return faultIf(p.across(s.elbow, s.shoulder) > 0.35, {s.elbow});
        },
        measure: (p, _) {
          final s = _lowerSide(p);
          return measureIf(p, [s.elbow, s.shoulder], () => p.across(s.elbow, s.shoulder), MeasureUnit.torso);
        },
        target: const CheckTarget(atMost: 0.35),
      ),
    ],
  ),

  FormProgram(
    exercise: 'Crunch',
    analysis: crunchPreset(main: Lives.torsoLift),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.hip, JointRole.knee},
    setup: Setups.floorSide,
    viewCue: Setups.seeFromSide,
    driver: Driver((p) => p.fromLevel(p.near.hip, p.near.shoulder), workIsLower: false, minRange: 12, reversal: 4),
    checks: [
      headInLine(
        minAngle: 130,
        cue: const Phrase(
          "Don't pull on your head. Keep a gap under your chin",
          'सिर को हाथों से न खींचें, ठोड़ी के नीचे जगह रखें',
        ),
      ),
      rangeCheck(
        label: const Phrase('Shoulder blades off the floor', 'कंधे ज़मीन से ऊपर'),
        id: 'lift',
        cue: const Phrase('Lift your shoulder blades off the floor', 'कंधों को ज़मीन से थोड़ा ऊपर उठाएँ'),
        timing: CheckTiming.atPeak,
        value: (p) => p.fromLevel(p.near.hip, p.near.shoulder),
        atLeast: 18,
        joints: (p) => {p.near.shoulder},
      ),
      rangeCheck(
        label: const Phrase('Partial curl only', 'बस आधा ऊपर'),
        id: 'not_situp',
        cue: const Phrase("Curl up only partway, this isn't a sit-up", 'बस आधा ऊपर उठें, यह सिट-अप नहीं है'),
        timing: CheckTiming.atPeak,
        value: (p) => p.fromLevel(p.near.hip, p.near.shoulder),
        atMost: 60,
        joints: (p) => {p.near.shoulder, p.near.hip},
        priority: Priority.detail,
      ),
      tempo(
        maxSpeed: 150,
        direction: -1,
        cue: const Phrase('Lower down slowly', 'धीरे-धीरे नीचे आएँ'),
        joints: (p) => {p.near.shoulder},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Hanging Leg Raise',
    analysis: crunchPreset(
      point: TrackedPoints.knee,
      main: Lives.hip,
      tempo: const TempoTarget(1.5, 3),
      slowerCue: SlowerCues.lower,
      phases: phaseNames(
        const Phrase('Hang', 'लटकना'),
        const Phrase('Raise', 'उठाना'),
        const Phrase('Hold', 'रुकना'),
        const Phrase('Lower', 'नीचे लाना'),
      ),
    ),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.hip, JointRole.knee},
    setup: const Phrase(
      'Put the phone side-on to the bar, far enough to see you from hands to feet',
      'फ़ोन को बार के साइड में इतनी दूर रखें कि हाथ से पैर तक दिखें',
    ),
    viewCue: Setups.seeFromSide,
    driver: Driver((p) => p.hipAngle(), workIsLower: true, minRange: 40),
    metrics: {'lean': (p) => p.torsoLean},
    checks: [
      // The body tilts a little as the legs rise; only a big rock is a swing.
      FormCheck(
        id: 'swing',
        cue: const Phrase('Stop swinging, control the movement', 'झूलना बंद करें, कंट्रोल से करें'),
        label: const Phrase('No swinging', 'झूलना नहीं'),
        timing: CheckTiming.perRep,
        test: (p, m) => faultIf(m.range('lean') > 30, {p.near.shoulder, p.near.hip}),
        measure: (p, m) => m.stats.containsKey('lean') ? Measure(m.range('lean'), MeasureUnit.degrees) : null,
        target: const CheckTarget(atMost: 30),
      ),
      rangeCheck(
        label: const Phrase('Knees up to hip height', 'घुटने कूल्हे की ऊँचाई तक'),
        id: 'height',
        cue: const Phrase('Raise your knees up to hip height', 'घुटनों को कूल्हे की ऊँचाई तक उठाएँ'),
        timing: CheckTiming.atPeak,
        value: (p) => p.hipAngle(),
        atMost: 100,
        joints: (p) => {p.near.knee, p.near.hip},
      ),
      tempo(
        maxSpeed: 250,
        direction: -1,
        cue: const Phrase('Lower your legs slowly', 'पैर धीरे-धीरे नीचे लाएँ'),
        joints: (p) => {p.near.knee},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Russian Twist',
    analysis: crunchPreset(
      point: TrackedPoints.wrist,
      main: Lives.handsToSide,
      timed: false,
      phases: phaseNames(
        const Phrase('One side', 'एक तरफ़'),
        const Phrase('Twist', 'घुमाना'),
        const Phrase('Other side', 'दूसरी तरफ़'),
        const Phrase('Twist back', 'वापस घुमाना'),
      ),
    ),
    view: CameraView.front,
    needs: const {JointRole.shoulder, JointRole.wrist, JointRole.hip, JointRole.knee},
    setup: const Phrase(
      'Sit facing the phone, about 2 m away, phone on the floor',
      'फ़ोन की ओर मुँह करके बैठें, लगभग 2 मीटर दूर, फ़ोन ज़मीन पर',
    ),
    viewCue: const Phrase('Sit facing the phone', 'फ़ोन की ओर मुँह करके बैठें'),
    limited: const Phrase(
      'Facing the phone, the coach checks how far and how evenly you twist, not your back angle.',
      'सामने से कोच देखता है कि आप कितना और कितना बराबर घूमते हैं, पीठ का कोण नहीं।',
    ),
    driver: const Driver(_twist, workIsLower: false, minRange: 40, reversal: 10),
    metrics: const {'twist': _twist},
    checks: [
      rangeCheck(
        label: const Phrase('Full twist to one side', 'एक तरफ़ पूरा घुमाव'),
        unit: MeasureUnit.torso,
        unitScale: 0.01,
        id: 'reach_one',
        cue: _twistFurther,
        timing: CheckTiming.atPeak,
        value: _twist,
        atLeast: 35,
        joints: (_) => wrists,
      ),
      rangeCheck(
        label: const Phrase('Full twist to the other side', 'दूसरी तरफ़ पूरा घुमाव'),
        unit: MeasureUnit.torso,
        unitScale: 0.01,
        id: 'reach_other',
        cue: _twistFurther,
        timing: CheckTiming.atRest,
        value: (p) => -_twist(p),
        atLeast: 35,
        joints: (_) => wrists,
      ),
      FormCheck(
        id: 'even',
        cue: const Phrase('Twist equally to both sides', 'दोनों तरफ़ बराबर घुमाएँ'),
        label: const Phrase('Even twist', 'बराबर घुमाव'),
        timing: CheckTiming.perRep,
        test: (p, m) {
          final s = m.stats['twist'];
          if (s == null) return null;
          return faultIf((s.max + s.min).abs() > 25, wrists);
        },
        // How much further one side goes than the other.
        measure: (p, m) {
          final s = m.stats['twist'];
          return s == null ? null : Measure((s.max + s.min).abs() / 100, MeasureUnit.torso);
        },
        target: const CheckTarget(atMost: 0.25),
      ),
    ],
  ),

  FormProgram(
    exercise: 'Cable Crunch',
    analysis: crunchPreset(main: Lives.torsoLean),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.hip, JointRole.knee},
    setup: Setups.machineSide,
    viewCue: Setups.seeFromSide,
    limited: const Phrase(
      'The coach checks that your hips stay still and how far you crunch.',
      'कोच देखता है कि कूल्हे स्थिर रहें और आप कितना मुड़ते हैं।',
    ),
    driver: Driver((p) => p.torsoLean, workIsLower: false, minRange: 15, reversal: 5),
    metrics: {'lean': (p) => p.torsoLean, 'hip_x': (p) => p.ahead(p.near.hip, p.near.knee)},
    checks: [
      FormCheck(
        id: 'hips_still',
        cue: const Phrase('Keep your hips still, crunch with your abs', 'कूल्हे स्थिर रखें, पेट से मोड़ें'),
        label: const Phrase('Hips still', 'कूल्हे स्थिर'),
        timing: CheckTiming.perRep,
        test: (p, m) => faultIf(m.range('hip_x') > 0.2, {p.near.hip}),
        measure: (p, m) => m.stats.containsKey('hip_x') ? Measure(m.range('hip_x'), MeasureUnit.torso) : null,
        target: const CheckTarget(atMost: 0.2),
      ),
      FormCheck(
        id: 'range',
        cue: const Phrase(
          'Crunch further, bring your elbows towards your knees',
          'और मोड़ें, कोहनियाँ घुटनों की ओर लाएँ',
        ),
        label: const Phrase('Deep crunch', 'पूरा मोड़'),
        timing: CheckTiming.perRep,
        priority: Priority.range,
        test: (p, m) => faultIf(m.range('lean') < 25, {p.near.shoulder}),
        measure: (p, m) => m.stats.containsKey('lean') ? Measure(m.range('lean'), MeasureUnit.degrees) : null,
        target: const CheckTarget(atLeast: 25),
      ),
      tempo(
        maxSpeed: 150,
        direction: -1,
        cue: const Phrase('Come back up slowly', 'धीरे-धीरे ऊपर आएँ'),
        joints: (p) => {p.near.shoulder},
      ),
    ],
  ),

  // --- Cardio ---------------------------------------------------------------
  FormProgram(
    exercise: 'Treadmill Run',
    analysis: cyclicPreset(point: TrackedPoints.ankle, main: Lives.stride, cycle: stepCycle, countPivots: true),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: const Phrase(
      'Put the phone beside the treadmill, side-on, so it sees your whole body',
      'फ़ोन को ट्रेडमिल के बगल में रखें ताकि पूरा शरीर साइड से दिखे',
    ),
    limited: _postureOnly,
    checks: [
      leanForward(
        maxLean: 20,
        cue: const Phrase('Run tall, lean only slightly forward', 'सीधे होकर दौड़ें, बस थोड़ा आगे झुकें'),
      ),
      leanBack(maxLean: 10, cue: const Phrase('Lean slightly forward, not back', 'थोड़ा आगे झुकें, पीछे नहीं')),
      headInLine(minAngle: 145, cue: _lookAhead),
    ],
  ),

  FormProgram(
    exercise: 'Brisk Walk',
    analysis: cyclicPreset(point: TrackedPoints.ankle, main: Lives.stride, cycle: stepCycle, countPivots: true),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: const Phrase(
      'Walk on a treadmill side-on to the phone, or back and forth across its view',
      'फ़ोन के साइड में ट्रेडमिल पर चलें, या उसके सामने से आगे-पीछे चलें',
    ),
    limited: _postureOnly,
    checks: [
      leanForward(maxLean: 15, cue: const Phrase('Walk tall, keep your chest up', 'सीधे होकर चलें, छाती ऊपर')),
      leanBack(maxLean: 8),
      headInLine(minAngle: 145, cue: _lookAhead),
    ],
  ),

  FormProgram(
    exercise: 'Cycling',
    analysis: cyclicPreset(point: TrackedPoints.knee, main: Lives.knee),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: const Phrase(
      'Put the phone side-on to the bike, about 2 m away, level with the seat',
      'फ़ोन को साइकिल के साइड में, लगभग 2 मीटर दूर, सीट की ऊँचाई पर रखें',
    ),
    viewCue: Setups.seeFromSide,
    limited: const Phrase(
      'The coach checks your seat height from your knee bend at the bottom of each pedal stroke.',
      'कोच हर पैडल के सबसे नीचे घुटने के मोड़ से सीट की ऊँचाई जाँचता है।',
    ),
    driver: Driver((p) => p.kneeAngle(), workIsLower: false, minRange: 30),
    checks: [
      rangeCheck(
        label: const Phrase('Seat not too high', 'सीट ज़्यादा ऊँची नहीं'),
        id: 'seat_high',
        cue: const Phrase(
          'Seat looks too high, your knee nearly locks',
          'सीट ज़्यादा ऊँची लग रही है, घुटना लगभग लॉक हो रहा है',
        ),
        timing: CheckTiming.atPeak,
        value: (p) => p.kneeAngle(),
        atMost: 160,
        joints: (p) => {p.near.knee},
        priority: Priority.technique,
      ),
      rangeCheck(
        label: const Phrase('Seat not too low', 'सीट ज़्यादा नीची नहीं'),
        id: 'seat_low',
        cue: const Phrase('Seat looks too low, raise it a little', 'सीट नीची लग रही है, थोड़ा ऊपर करें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.kneeAngle(),
        atLeast: 135,
        joints: (p) => {p.near.knee},
        priority: Priority.technique,
      ),
      headInLine(minAngle: 130, cue: const Phrase('Relax your neck and look ahead', 'गर्दन ढीली रखें और सामने देखें')),
    ],
  ),

  FormProgram(
    exercise: 'Rowing Machine',
    analysis: cyclicPreset(point: TrackedPoints.hip, main: Lives.knee),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.machineSide,
    viewCue: Setups.seeFromSide,
    driver: Driver((p) => p.kneeAngle(), workIsLower: false, minRange: 40),
    // The finish and catch are judged over the whole stroke: the legs
    // straighten before the arms finish pulling.
    metrics: {'lean': (p) => p.torsoLean, 'elbow': (p) => p.elbowAngle()},
    checks: [
      FormCheck(
        id: 'layback',
        cue: const Phrase("Don't lean back too far at the finish", 'फ़िनिश पर ज़्यादा पीछे न झुकें'),
        label: const Phrase('Small lean back at the finish', 'फ़िनिश पर थोड़ा पीछे'),
        timing: CheckTiming.perRep,
        test: (p, m) => faultIf((m.stats['lean']?.min ?? 0) < -35, {p.near.shoulder, p.near.hip}),
        measure: (p, m) {
          final lean = m.stats['lean'];
          return lean == null ? null : Measure(-lean.min, MeasureUnit.degrees);
        },
        target: const CheckTarget(atMost: 35),
      ),
      FormCheck(
        id: 'overreach',
        cue: const Phrase("Don't reach too far forward at the catch", 'कैच पर ज़्यादा आगे न झुकें'),
        label: const Phrase('Small reach at the catch', 'कैच पर थोड़ा आगे'),
        timing: CheckTiming.perRep,
        test: (p, m) => faultIf((m.stats['lean']?.max ?? 0) > 35, {p.near.shoulder, p.near.hip}),
        measure: (p, m) {
          final lean = m.stats['lean'];
          return lean == null ? null : Measure(lean.max, MeasureUnit.degrees);
        },
        target: const CheckTarget(atMost: 35),
      ),
      FormCheck(
        id: 'legs_first',
        cue: const Phrase(
          'Push with your legs first, then pull with your arms',
          'पहले पैरों से धक्का दें, फिर हाथों से खींचें',
        ),
        label: const Phrase('Legs push first', 'पहले पैरों से धक्का'),
        timing: CheckTiming.whileMoving,
        test: (p, m) =>
            faultIf(m.direction == 1 && p.kneeAngle() < 120 && p.elbowAngle() < 150, {p.near.elbow, p.near.knee}),
      ),
      FormCheck(
        id: 'finish',
        cue: const Phrase('Finish the pull, handle to your lower ribs', 'हैंडल को निचली पसलियों तक खींचें'),
        label: const Phrase('Handle to the ribs', 'हैंडल पसलियों तक'),
        timing: CheckTiming.perRep,
        priority: Priority.detail,
        test: (p, m) => faultIf((m.stats['elbow']?.min ?? 0) > 140, {p.near.elbow}),
        measure: (p, m) {
          final elbow = m.stats['elbow'];
          return elbow == null ? null : Measure(elbow.min, MeasureUnit.degrees);
        },
        target: const CheckTarget(atMost: 140),
      ),
    ],
  ),

  FormProgram(
    exercise: 'Jump Rope',
    analysis: cyclicPreset(point: TrackedPoints.hip, main: Lives.jump, cycle: jumpCycle),
    view: CameraView.front,
    needs: const {JointRole.shoulder, JointRole.elbow, JointRole.wrist, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.standFront,
    limited: const Phrase(
      'The coach checks your arms. Jump height and landing are too quick to judge.',
      'कोच आपके हाथ देखता है। कूदने की ऊँचाई और लैंडिंग बहुत तेज़ होती है।',
    ),
    checks: [
      FormCheck(
        id: 'elbows_close',
        cue: const Phrase(
          'Keep your elbows close, turn the rope with your wrists',
          'कोहनियाँ पास रखें, रस्सी कलाई से घुमाएँ',
        ),
        label: const Phrase('Elbows close', 'कोहनियाँ पास'),
        test: (p, _) => eachSide((s) => faultIf(p.across(s.elbow, s.shoulder) > 0.35, {s.elbow})),
        measure: (p, _) => measureIf(
          p,
          const [...elbows, ...shoulders],
          () =>
              math.max(p.across(Joint.leftElbow, Joint.leftShoulder), p.across(Joint.rightElbow, Joint.rightShoulder)),
          MeasureUnit.torso,
        ),
        target: const CheckTarget(atMost: 0.35),
      ),
      FormCheck(
        id: 'hands_low',
        cue: const Phrase('Keep your hands at hip height', 'हाथ कूल्हे की ऊँचाई पर रखें'),
        label: const Phrase('Hands at hip height', 'हाथ कूल्हे की ऊँचाई पर'),
        test: (p, _) => eachSide((s) => faultIf(p.above(s.wrist, s.hip) > 0.5, {s.wrist})),
        measure: (p, _) => measureIf(
          p,
          const [...wrists, ...hips],
          () => math.max(p.above(Joint.leftWrist, Joint.leftHip), p.above(Joint.rightWrist, Joint.rightHip)),
          MeasureUnit.torso,
        ),
        target: const CheckTarget(atMost: 0.5),
      ),
    ],
  ),

  // --- Full body ------------------------------------------------------------
  FormProgram(
    exercise: 'Kettlebell Swing',
    analysis: ballisticPreset(
      point: TrackedPoints.wrist,
      main: Lives.hip,
      phases: phaseNames(
        const Phrase('Top', 'ऊपर'),
        const Phrase('Swing back', 'पीछे झुलाना'),
        const Phrase('Bottom', 'नीचे'),
        const Phrase('Drive', 'आगे धकेलना'),
      ),
    ),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.wrist, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.standSide,
    driver: Driver((p) => p.hipAngle(), workIsLower: true, minRange: 40),
    goodRep: const Phrase('Powerful swing', 'बढ़िया स्विंग'),
    checks: [
      leanBack(
        maxLean: 10,
        timing: CheckTiming.atRest,
        cue: const Phrase("Stand tall at the top, don't lean back", 'ऊपर सीधे खड़े हों, पीछे न झुकें'),
        priority: Priority.safety,
      ),
      backFlat(),
      rangeCheck(
        label: const Phrase('Hinge, not squat', 'झुकाव, स्क्वाट नहीं'),
        id: 'hinge',
        cue: const Phrase("Hinge at your hips, don't squat the swing", 'कूल्हों से झुकें, स्क्वाट न करें'),
        timing: CheckTiming.atPeak,
        value: (p) => p.kneeAngle(),
        atLeast: 120,
        joints: (p) => {p.near.knee},
        priority: Priority.technique,
      ),
      FormCheck(
        id: 'arms_relaxed',
        cue: const Phrase(
          'Let the bell float to chest height, drive with your hips',
          'केटलबेल को छाती तक ही आने दें, ताकत कूल्हों से लगाएँ',
        ),
        label: const Phrase('Bell to chest height', 'केटलबेल छाती तक'),
        timing: CheckTiming.atRest,
        test: (p, _) => faultIf(p.above(p.near.wrist, p.near.shoulder) > 0.1, {p.near.wrist, p.near.shoulder}),
        measure: (p, _) => measureIf(
          p,
          [p.near.wrist, p.near.shoulder],
          () => p.above(p.near.wrist, p.near.shoulder),
          MeasureUnit.torso,
        ),
        target: const CheckTarget(atMost: 0.1),
      ),
      rangeCheck(
        label: const Phrase('Hips snapped through', 'कूल्हे पूरे आगे'),
        id: 'hip_snap',
        cue: const Phrase('Snap your hips forward and stand tall', 'कूल्हे आगे धकेलें और सीधे खड़े हों'),
        timing: CheckTiming.atRest,
        value: (p) => p.hipAngle(),
        atLeast: 160,
        joints: (p) => {p.near.hip},
      ),
    ],
  ),

  FormProgram(
    exercise: 'Burpee',
    analysis: ballisticPreset(
      point: TrackedPoints.hip,
      main: Lives.bodyAngle,
      phases: phaseNames(
        const Phrase('Stand', 'खड़े'),
        const Phrase('Drop', 'नीचे जाना'),
        const Phrase('Plank', 'प्लैंक'),
        const Phrase('Jump up', 'ऊपर कूदना'),
      ),
    ),
    view: CameraView.side,
    needs: const {JointRole.shoulder, JointRole.wrist, JointRole.hip, JointRole.knee, JointRole.ankle},
    setup: Setups.floorSide,
    limited: const Phrase(
      'Burpees are fast. The coach checks your plank and that you stand up fully.',
      'बर्पी तेज़ होती है। कोच आपका प्लैंक और पूरा खड़ा होना चेक करता है।',
    ),
    driver: Driver((p) => 90 - p.fromLevel(p.near.hip, p.near.shoulder), workIsLower: false, minRange: 50),
    checks: [
      FormCheck(
        id: 'plank_line',
        cue: const Phrase('Keep your body straight in the plank', 'प्लैंक में शरीर सीधा रखें'),
        label: const Phrase('Straight plank', 'सीधा प्लैंक'),
        priority: Priority.safety,
        test: (p, _) {
          final s = p.near;
          final inPlank = p.fromLevel(s.shoulder, s.ankle) < 25;
          return faultIf(inPlank && p.belowLine(s.hip, s.shoulder, s.ankle) > 0.18, {s.hip});
        },
        // Only judged while in the plank part of the burpee.
        measure: (p, _) {
          final s = p.near;
          if (p.fromLevel(s.shoulder, s.ankle) >= 25) return null;
          return measureIf(
            p,
            [s.hip, s.shoulder, s.ankle],
            () => p.belowLine(s.hip, s.shoulder, s.ankle),
            MeasureUnit.torso,
          );
        },
        target: const CheckTarget(atMost: 0.18),
      ),
      rangeCheck(
        label: const Phrase('Standing tall at the top', 'ऊपर पूरा सीधा'),
        id: 'stand_tall',
        cue: const Phrase('Stand up fully at the top', 'ऊपर पूरा सीधा खड़े हों'),
        timing: CheckTiming.atRest,
        value: (p) => p.hipAngle(),
        atLeast: 160,
        joints: (p) => {p.near.hip},
      ),
    ],
  ),
];

const _twistFurther = Phrase(
  'Twist further, take your hands beside your hip',
  'और घुमाएँ, हाथ कूल्हे के बगल तक ले जाएँ',
);
const _lookAhead = Phrase('Look ahead, not down at your feet', 'सामने देखें, पैरों की ओर नहीं');
