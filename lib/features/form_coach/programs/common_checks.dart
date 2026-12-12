import '../engine/form_program.dart';
import '../engine/phrases.dart';
import '../engine/pose.dart';
import '../engine/pose_view.dart';

/// The joints when [fault] is true, otherwise null (check passed).
Set<Joint>? faultIf(bool fault, Set<Joint> joints) => fault ? joints : null;

/// Runs [test] on each side; returns the joints of every side at fault.
Set<Joint>? eachSide(Set<Joint>? Function(SideJoints s) test) {
  final out = <Joint>{};
  for (final s in SideJoints.both) {
    final r = test(s);
    if (r != null) out.addAll(r);
  }
  return out.isEmpty ? null : out;
}

const shoulders = {Joint.leftShoulder, Joint.rightShoulder};
const wrists = {Joint.leftWrist, Joint.rightWrist};
const elbows = {Joint.leftElbow, Joint.rightElbow};
const hips = {Joint.leftHip, Joint.rightHip};
const knees = {Joint.leftKnee, Joint.rightKnee};

/// Common fixes, in English and Hindi.
abstract final class Cues {
  static const hipsSag = Phrase('Hips are sagging. Tighten your core', 'कमर नीचे गिर रही है, पेट टाइट करें');
  static const hipsHigh = Phrase(
    'Lower your hips into one straight line',
    'कूल्हे नीचे करें, शरीर एक सीधी लाइन में रखें',
  );
  static const headInLine = Phrase('Keep your head in line with your back', 'सिर को पीठ की सीध में रखें');
  static const chestUp = Phrase("Chest up, don't lean so far forward", 'छाती ऊपर, आगे इतना न झुकें');
  static const noLeanBack = Phrase("Stand tall, don't lean back", 'सीधे खड़े रहें, पीछे न झुकें');
  static const noSwing = Phrase("Don't swing your body, move only your arms", 'शरीर को न झुलाएँ, सिर्फ़ हाथ चलाएँ');
  static const elbowsPinned = Phrase('Keep your elbows by your sides', 'कोहनियाँ शरीर के पास रखें');
  static const lowerSlowly = Phrase('Lower the weight slowly', 'वज़न धीरे-धीरे नीचे लाएँ');
  static const straightenArms = Phrase('Straighten your arms fully', 'हाथ पूरे सीधे करें');
  static const shouldersDown = Phrase('Keep your shoulders down, away from your ears', 'कंधे नीचे रखें, कानों से दूर');
  static const evenArms = Phrase('Move both arms evenly', 'दोनों हाथ बराबर चलाएँ');
  static const wristsOverElbows = Phrase('Keep your wrists right above your elbows', 'कलाई को कोहनी के ठीक ऊपर रखें');
  static const heelsDown = Phrase('Keep your heels on the floor', 'एड़ियाँ ज़मीन पर टिकाए रखें');
  static const kneesOut = Phrase(
    'Push your knees out, in line with your toes',
    'घुटने बाहर की ओर, पंजों की सीध में रखें',
  );
  static const evenWeight = Phrase('Keep your weight even on both legs', 'दोनों पैरों पर बराबर वज़न रखें');
  static const barClose = Phrase('Keep the weight close to your legs', 'वज़न को पैरों के पास रखें');
  static const backFlat = Phrase('Chest up, keep your back flat', 'छाती ऊपर, पीठ सीधी रखें');
  static const armsAlmostStraight = Phrase('Keep your arms almost straight', 'हाथ लगभग सीधे रखें');
  static const stopAtShoulder = Phrase('Stop at shoulder height', 'कंधे की ऊँचाई पर रुकें');
  static const raiseToShoulder = Phrase('Raise your arms up to shoulder height', 'हाथ कंधे की ऊँचाई तक उठाएँ');
  static const standTallTop = Phrase('Stand all the way up', 'पूरा सीधा खड़े हों');
  static const archBack = Phrase("Brace your core, don't arch your back", 'पेट टाइट रखें, कमर पीछे न मोड़ें');
}

/// Where to put the phone.
abstract final class Setups {
  static const standSide = Phrase(
    'Stand side-on to the phone, about 2.5 m away, phone at waist height',
    'फ़ोन से लगभग 2.5 मीटर दूर साइड से खड़े हों, फ़ोन कमर की ऊँचाई पर',
  );
  static const standFront = Phrase(
    'Face the phone from about 2.5 m away, phone at chest height',
    'फ़ोन से लगभग 2.5 मीटर दूर उसकी ओर मुँह करके खड़े हों, फ़ोन छाती की ऊँचाई पर',
  );
  static const floorSide = Phrase(
    'Put the phone on the floor, side-on to you, about 2 m away',
    'फ़ोन को ज़मीन पर, आपके साइड में, लगभग 2 मीटर दूर रखें',
  );
  static const benchSide = Phrase(
    'Put the phone level with the bench, side-on, about 2 m away',
    'फ़ोन को बेंच के बराबर ऊँचाई पर, साइड में, लगभग 2 मीटर दूर रखें',
  );
  static const machineSide = Phrase(
    'Put the phone side-on to the machine, about 2 m away, so your arms and legs are in view',
    'फ़ोन को मशीन के साइड में लगभग 2 मीटर दूर रखें ताकि हाथ-पैर दिखें',
  );
  static const machineFront = Phrase(
    'Put the phone in front of the machine, about 2 m away',
    'फ़ोन को मशीन के सामने लगभग 2 मीटर दूर रखें',
  );

  /// For exercises done lying or seated, where "turn sideways" makes no sense.
  static const seeFromSide = Phrase(
    'Set up so the phone sees you from the side',
    'ऐसे पोज़िशन लें कि फ़ोन आपको साइड से देखे',
  );
  static const seeFromFront = Phrase(
    'Set up so the phone sees you from the front',
    'ऐसे पोज़िशन लें कि फ़ोन आपको सामने से देखे',
  );
}

// -----------------------------------------------------------------------------
// Reusable checks. Thresholds are deliberately forgiving: a missed small
// fault is better than nagging about good form. Each one also says what it
// measures, for set breakdowns.

/// The value from [value] when every joint in [needs] is seen, else null.
Measure? measureIf(PoseView p, Iterable<Joint> needs, double Function() value, MeasureUnit unit) {
  for (final j in needs) {
    if (!p.sees(j)) return null;
  }
  return Measure(value(), unit);
}

/// Plank line: hips dropping below the shoulder–ankle line.
FormCheck hipSag({double limit = 0.15, String id = 'hip_sag', Set<CameraView>? views, Phrase? label}) => FormCheck(
  id: id,
  cue: Cues.hipsSag,
  label: label ?? const Phrase('Hips in line', 'कूल्हे सीध में'),
  priority: Priority.safety,
  views: views,
  test: (p, _) => faultIf(p.belowLine(p.near.hip, p.near.shoulder, p.near.ankle) > limit, {p.near.hip}),
  measure: (p, _) => measureIf(
    p,
    [p.near.hip, p.near.shoulder, p.near.ankle],
    () => p.belowLine(p.near.hip, p.near.shoulder, p.near.ankle),
    MeasureUnit.torso,
  ),
  target: CheckTarget(atMost: limit),
);

/// Plank line: hips piked up above the shoulder–ankle line.
FormCheck hipPike({double limit = 0.25, Set<CameraView>? views, Phrase? label}) => FormCheck(
  id: 'hip_pike',
  cue: Cues.hipsHigh,
  label: label ?? const Phrase('Hips not piked', 'कूल्हे ज़्यादा ऊपर नहीं'),
  views: views,
  test: (p, _) => faultIf(p.belowLine(p.near.hip, p.near.shoulder, p.near.ankle) < -limit, {p.near.hip}),
  measure: (p, _) => measureIf(
    p,
    [p.near.hip, p.near.shoulder, p.near.ankle],
    () => -p.belowLine(p.near.hip, p.near.shoulder, p.near.ankle),
    MeasureUnit.torso,
  ),
  target: CheckTarget(atMost: limit),
);

/// Head dropping or craning out of line with the back (side view).
FormCheck headInLine({double minAngle = 140, Phrase cue = Cues.headInLine, Phrase? label}) => FormCheck(
  id: 'head',
  cue: cue,
  label: label ?? const Phrase('Head in line', 'सिर सीध में'),
  priority: Priority.detail,
  views: const {CameraView.side},
  test: (p, _) {
    final s = p.near;
    if (!p.sees(s.ear)) return null;
    return faultIf(p.angle(s.ear, s.shoulder, s.hip) < minAngle, {s.ear, s.shoulder});
  },
  measure: (p, _) => measureIf(
    p,
    [p.near.ear, p.near.shoulder, p.near.hip],
    () => p.angle(p.near.ear, p.near.shoulder, p.near.hip),
    MeasureUnit.degrees,
  ),
  target: CheckTarget(atLeast: minAngle),
);

/// Upper-back rounding, seen as the head and shoulders folding down off the
/// line of the back (side view). A rough guide, so kept lenient.
FormCheck backFlat({double minAngle = 130, CheckTiming timing = CheckTiming.whileMoving, Phrase? label}) => FormCheck(
  id: 'back_flat',
  cue: Cues.backFlat,
  label: label ?? const Phrase('Back flat', 'पीठ सीधी'),
  timing: timing,
  views: const {CameraView.side},
  test: (p, _) {
    final s = p.near;
    if (!p.sees(s.ear)) return null;
    return faultIf(p.angle(s.ear, s.shoulder, s.hip) < minAngle, {s.shoulder, s.ear});
  },
  measure: (p, _) => measureIf(
    p,
    [p.near.ear, p.near.shoulder, p.near.hip],
    () => p.angle(p.near.ear, p.near.shoulder, p.near.hip),
    MeasureUnit.degrees,
  ),
  target: CheckTarget(atLeast: minAngle),
);

/// Forward lean of the torso, measured only when shoulder and hip are seen.
Measure? _lean(PoseView p, {bool back = false}) =>
    measureIf(p, [p.near.shoulder, p.near.hip], () => back ? -p.torsoLean : p.torsoLean, MeasureUnit.degrees);

/// Torso leaning too far forward.
FormCheck leanForward({
  required double maxLean,
  Phrase cue = Cues.chestUp,
  CheckTiming timing = CheckTiming.always,
  int priority = Priority.technique,
  String id = 'lean_forward',
  Phrase? label,
}) => FormCheck(
  id: id,
  cue: cue,
  label: label ?? const Phrase('Chest up', 'छाती ऊपर'),
  timing: timing,
  priority: priority,
  views: const {CameraView.side},
  test: (p, _) => faultIf(p.torsoLean > maxLean, {p.near.shoulder, p.near.hip}),
  measure: (p, _) => _lean(p),
  target: CheckTarget(atMost: maxLean),
);

/// Torso leaning back.
FormCheck leanBack({
  double maxLean = 15,
  Phrase cue = Cues.noLeanBack,
  CheckTiming timing = CheckTiming.always,
  int priority = Priority.technique,
  String id = 'lean_back',
  Phrase? label,
}) => FormCheck(
  id: id,
  cue: cue,
  label: label ?? const Phrase('Not leaning back', 'पीछे नहीं झुके'),
  timing: timing,
  priority: priority,
  views: const {CameraView.side},
  test: (p, _) => faultIf(p.torsoLean < -maxLean, {p.near.shoulder, p.near.hip}),
  measure: (p, _) => _lean(p, back: true),
  target: CheckTarget(atMost: maxLean),
);

/// The torso rocked more than [maxRange] degrees during the rep. Needs a
/// `lean` metric on the program.
FormCheck noSwing({double maxRange = 12, Phrase cue = Cues.noSwing, Phrase? label}) => FormCheck(
  id: 'swing',
  cue: cue,
  label: label ?? const Phrase('Torso still', 'धड़ स्थिर'),
  timing: CheckTiming.perRep,
  views: const {CameraView.side},
  test: (p, m) => faultIf(m.range('lean') > maxRange, {p.near.shoulder, p.near.hip}),
  measure: (p, m) => m.stats.containsKey('lean') ? Measure(m.range('lean'), MeasureUnit.degrees) : null,
  target: CheckTarget(atMost: maxRange),
);

/// Upper arm drifting away from the side of the body (side view).
FormCheck elbowsPinned({double maxAngle = 35, Phrase? label}) => FormCheck(
  id: 'elbows_pinned',
  cue: Cues.elbowsPinned,
  label: label ?? const Phrase('Elbows by your sides', 'कोहनियाँ शरीर के पास'),
  views: const {CameraView.side},
  test: (p, _) => faultIf(p.fromDown(p.near.shoulder, p.near.elbow) > maxAngle, {p.near.elbow}),
  measure: (p, _) => measureIf(
    p,
    [p.near.shoulder, p.near.elbow],
    () => p.fromDown(p.near.shoulder, p.near.elbow),
    MeasureUnit.degrees,
  ),
  target: CheckTarget(atMost: maxAngle),
);

/// Moving too fast in one direction. [direction] +1 = into the work, −1 = on
/// the way back. Live coach only: set breakdowns time each phase instead.
FormCheck tempo({
  String id = 'tempo',
  required double maxSpeed,
  required int direction,
  Phrase cue = Cues.lowerSlowly,
  int priority = Priority.detail,
  required Set<Joint> Function(PoseView p) joints,
  Phrase? label,
}) => FormCheck(
  id: id,
  cue: cue,
  label: label ?? const Phrase('Controlled speed', 'कंट्रोल वाली रफ़्तार'),
  timing: CheckTiming.whileMoving,
  priority: priority,
  isTempo: true,
  test: (p, m) => faultIf(m.direction == direction && m.speed > maxSpeed, joints(p)),
  measure: (p, m) => Measure(m.speed, MeasureUnit.degrees),
  target: CheckTarget(atMost: maxSpeed),
);

/// Shoulders shrugging up towards the ears compared with the start (front
/// view). [keep] is the share of the starting neck height that must remain.
FormCheck noShrug({double keep = 0.72, Phrase? label}) => FormCheck(
  id: 'shrug',
  cue: Cues.shouldersDown,
  label: label ?? const Phrase('Shoulders down', 'कंधे नीचे'),
  views: const {CameraView.front},
  test: (p, _) {
    final base = p.baseline.neck;
    if (base == null || base <= 0) return null;
    return faultIf(p.neck < base * keep, shoulders);
  },
  measure: (p, _) {
    final base = p.baseline.neck;
    if (base == null || base <= 0) return null;
    return measureIf(
      p,
      const [Joint.leftEar, Joint.rightEar, ...shoulders],
      () => 100 * p.neck / base,
      MeasureUnit.percent,
    );
  },
  target: CheckTarget(atLeast: keep * 100),
);

/// Wrists at different heights (front view).
FormCheck evenArms({
  double maxGap = 0.2,
  Phrase cue = Cues.evenArms,
  CheckTiming timing = CheckTiming.whileMoving,
  Phrase? label,
}) => FormCheck(
  id: 'even_arms',
  cue: cue,
  label: label ?? const Phrase('Arms even', 'दोनों हाथ बराबर'),
  timing: timing,
  views: const {CameraView.front},
  test: (p, _) => faultIf(p.above(Joint.leftWrist, Joint.rightWrist).abs() > maxGap, wrists),
  measure: (p, _) => measureIf(p, wrists, () => p.above(Joint.leftWrist, Joint.rightWrist).abs(), MeasureUnit.torso),
  target: CheckTarget(atMost: maxGap),
);

/// Forearm tilt from vertical on each side where the wrist is above the
/// elbow (pressing), or null when neither is pressing.
double? _worstForearmTilt(PoseView p) {
  double? worst;
  for (final s in SideJoints.both) {
    if (!p.sees(s.wrist) || !p.sees(s.elbow) || p[s.wrist].dy >= p[s.elbow].dy) continue;
    final tilt = p.fromUp(s.elbow, s.wrist);
    if (worst == null || tilt > worst) worst = tilt;
  }
  return worst;
}

/// Forearms tilting away from vertical while pressing (front view).
FormCheck wristsOverElbows({double maxTilt = 25, Phrase? label}) => FormCheck(
  id: 'wrists_over_elbows',
  cue: Cues.wristsOverElbows,
  label: label ?? const Phrase('Wrists over elbows', 'कलाई कोहनी के ऊपर'),
  timing: CheckTiming.whileMoving,
  views: const {CameraView.front},
  test: (p, _) => eachSide(
    (s) => faultIf(p[s.wrist].dy < p[s.elbow].dy && p.fromUp(s.elbow, s.wrist) > maxTilt, {s.wrist, s.elbow}),
  ),
  measure: (p, _) {
    final tilt = _worstForearmTilt(p);
    return tilt == null ? null : Measure(tilt, MeasureUnit.degrees);
  },
  target: CheckTarget(atMost: maxTilt),
);

/// Heels coming off the floor compared with the start (side view).
FormCheck heelsDown({double maxLift = 12, Phrase? label}) => FormCheck(
  id: 'heels_down',
  cue: Cues.heelsDown,
  label: label ?? const Phrase('Heels down', 'एड़ियाँ ज़मीन पर'),
  views: const {CameraView.side},
  test: (p, _) {
    final base = p.baseline.footTilt;
    final s = p.near;
    if (base == null || !p.sees(s.heel) || !p.sees(s.toe)) return null;
    return faultIf(p.footTilt - base > maxLift, {s.heel});
  },
  measure: (p, _) {
    final base = p.baseline.footTilt;
    if (base == null) return null;
    return measureIf(p, [p.near.heel, p.near.toe], () => p.footTilt - base, MeasureUnit.degrees);
  },
  target: CheckTarget(atMost: maxLift),
);

/// How far the knee on side [s] sits inside the hip–ankle line, in torso
/// lengths (front view), or null when the leg is too short on screen.
double? _kneeInward(PoseView p, SideJoints s) {
  final mid = p.midAnkle.dx;
  final hip = p[s.hip], knee = p[s.knee], ankle = p[s.ankle];
  final span = ankle.dy - hip.dy;
  if (span.abs() < 1) return null;
  final along = ((knee.dy - hip.dy) / span).clamp(0.0, 1.0);
  final lineX = hip.dx + (ankle.dx - hip.dx) * along;
  return ((lineX - mid).abs() - (knee.dx - mid).abs()) / p.torsoLength;
}

/// Knees falling inwards (front view): the knee sits inside the straight
/// line from hip to ankle. Measuring against that line, not the ankle alone,
/// keeps a correct wide-stance squat from being flagged.
FormCheck kneesOut({double maxInward = 0.08, CheckTiming timing = CheckTiming.whileMoving, Phrase? label}) => FormCheck(
  id: 'knees_out',
  cue: Cues.kneesOut,
  label: label ?? const Phrase('Knees over toes', 'घुटने पंजों की सीध में'),
  timing: timing,
  priority: Priority.technique,
  views: const {CameraView.front},
  test: (p, _) => eachSide((s) {
    final inward = _kneeInward(p, s);
    return faultIf(inward != null && inward > maxInward, {s.knee});
  }),
  measure: (p, _) {
    double? worst;
    for (final s in SideJoints.both) {
      if (!p.sees(s.hip) || !p.sees(s.knee) || !p.sees(s.ankle)) return null;
      final v = _kneeInward(p, s);
      if (v != null && (worst == null || v > worst)) worst = v;
    }
    return worst == null ? null : Measure(worst, MeasureUnit.torso);
  },
  target: CheckTarget(atMost: maxInward),
);

/// Hips shifted to one side (front view).
FormCheck evenWeight({double maxShift = 0.18, Phrase? label}) => FormCheck(
  id: 'even_weight',
  cue: Cues.evenWeight,
  label: label ?? const Phrase('Weight even', 'वज़न बराबर'),
  timing: CheckTiming.whileMoving,
  views: const {CameraView.front},
  test: (p, _) => faultIf((p.midHip.dx - p.midAnkle.dx).abs() / p.torsoLength > maxShift, hips),
  measure: (p, _) => measureIf(
    p,
    const [...hips, Joint.leftAnkle, Joint.rightAnkle],
    () => (p.midHip.dx - p.midAnkle.dx).abs() / p.torsoLength,
    MeasureUnit.torso,
  ),
  target: CheckTarget(atMost: maxShift),
);

/// Generic "angle at the turn" check: [value] compared with [atLeast] /
/// [atMost]. The measure is `value × unitScale` in [unit], so a value kept as
/// "100 × torso lengths" can be shown in centimetres.
FormCheck rangeCheck({
  required String id,
  required Phrase label,
  required Phrase cue,
  required CheckTiming timing,
  required double Function(PoseView p) value,
  double? atLeast,
  double? atMost,
  required Set<Joint> Function(PoseView p) joints,
  int priority = Priority.range,
  Set<CameraView>? views,
  MeasureUnit unit = MeasureUnit.degrees,
  double unitScale = 1,
}) => FormCheck(
  id: id,
  cue: cue,
  label: label,
  timing: timing,
  priority: priority,
  views: views,
  test: (p, _) {
    final v = value(p);
    final bad = (atLeast != null && v < atLeast) || (atMost != null && v > atMost);
    return faultIf(bad, joints(p));
  },
  measure: (p, _) => measureIf(p, joints(p), () => value(p) * unitScale, unit),
  target: CheckTarget(
    atLeast: atLeast == null ? null : atLeast * unitScale,
    atMost: atMost == null ? null : atMost * unitScale,
  ),
);

/// The leg further forward (lunges), by ankle position.
SideJoints frontLeg(PoseView p) => p.ahead(Joint.leftAnkle, Joint.rightAnkle) >= 0 ? SideJoints.left : SideJoints.right;

/// The leg standing on the floor when the back foot is raised (split squat).
SideJoints standingLeg(PoseView p) =>
    p[Joint.leftAnkle].dy >= p[Joint.rightAnkle].dy ? SideJoints.left : SideJoints.right;

/// The arm bending more (one-arm exercises).
SideJoints workingArm(PoseView p) =>
    p.elbowAngle(SideJoints.left) <= p.elbowAngle(SideJoints.right) ? SideJoints.left : SideJoints.right;
