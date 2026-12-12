import 'dart:math' as math;

import '../engine/analysis_profile.dart';
import '../engine/form_program.dart';
import '../engine/phrases.dart';
import '../engine/pose.dart';
import '../engine/pose_view.dart';
import '../programs/analysis_presets.dart';

/// A breakdown set-up worked out from the video itself, for exercises the
/// app has no rules for.
class AutoProfile {
  AutoProfile({required this.profile, required this.driver, required this.joints});
  final AnalysisProfile profile;
  final Driver driver;

  /// The three joints of the angle that moves.
  final Set<Joint> joints;
}

typedef _Angle = ({Phrase label, JointRole a, JointRole b, JointRole c, JointRole end});

const _angles = <_Angle>[
  (
    label: Phrase('Elbow', 'कोहनी'),
    a: JointRole.shoulder,
    b: JointRole.elbow,
    c: JointRole.wrist,
    end: JointRole.wrist,
  ),
  (label: Phrase('Knee', 'घुटना'), a: JointRole.hip, b: JointRole.knee, c: JointRole.ankle, end: JointRole.ankle),
  (label: Phrase('Hip', 'कूल्हा'), a: JointRole.shoulder, b: JointRole.hip, c: JointRole.knee, end: JointRole.shoulder),
  (
    label: Phrase('Shoulder', 'कंधा'),
    a: JointRole.hip,
    b: JointRole.shoulder,
    c: JointRole.elbow,
    end: JointRole.wrist,
  ),
];

/// Picks the joint angle that moves most through the set (on either side) as
/// the main movement. Null when nothing moves more than 20°.
AutoProfile? autoProfile(List<PoseView?> poses) {
  ({_Angle angle, SideJoints side, double range, bool workIsLower})? best;
  for (final angle in _angles) {
    for (final side in SideJoints.both) {
      final ja = side.role(angle.a), jb = side.role(angle.b), jc = side.role(angle.c);
      final values = <double>[];
      for (final p in poses) {
        if (p == null || !p.sees(ja) || !p.sees(jb) || !p.sees(jc)) continue;
        values.add(p.angle(ja, jb, jc));
      }
      final seen = poses.where((p) => p != null).length;
      if (values.length < 10 || values.length < seen / 2) continue;
      final sorted = [...values]..sort();
      final lo = sorted[(sorted.length * 0.05).floor()];
      final hi = sorted[math.min(sorted.length - 1, (sorted.length * 0.95).floor())];
      final range = hi - lo;
      if (best != null && range <= best.range) continue;
      // The person starts at rest: work lies on the far side of the middle.
      final startCount = math.max(1, math.min(values.length, 15));
      final start = ([...values.take(startCount)]..sort())[startCount ~/ 2];
      best = (angle: angle, side: side, range: range, workIsLower: start > (lo + hi) / 2);
    }
  }
  if (best == null || best.range < 20) return null;
  final a = best.angle, s = best.side;
  final ja = s.role(a.a), jb = s.role(a.b), jc = s.role(a.c), end = s.role(a.end);
  final main = LiveValue(
    a.label,
    MeasureUnit.degrees,
    (p, _) => p.sees(ja) && p.sees(jb) && p.sees(jc) ? p.angle(ja, jb, jc) : null,
    (_) => {jb},
  );
  return AutoProfile(
    driver: Driver((p) => p.angle(ja, jb, jc), workIsLower: best.workIsLower, minRange: math.max(25, 0.5 * best.range)),
    joints: {ja, jb, jc},
    profile: AnalysisProfile(
      kind: AnalysisKind.reps,
      phases: phaseNames(
        const Phrase('Start', 'शुरुआत'),
        const Phrase('Move', 'चलना'),
        const Phrase('Turn', 'मोड़'),
        const Phrase('Return', 'वापसी'),
      ),
      point: TrackedPoint(
        Phrase(
          a.end == JointRole.wrist ? 'Hand' : (a.end == JointRole.ankle ? 'Foot' : 'Shoulder'),
          a.end == JointRole.wrist ? 'हाथ' : (a.end == JointRole.ankle ? 'पैर' : 'कंधा'),
        ),
        (p) => p[end],
        (_) => {end},
      ),
      live: [main, Lives.torsoVsStart, Lives.hipsMoved],
    ),
  );
}

/// Said with every custom-exercise breakdown.
const customNote = Phrase(
  "MyFit doesn't know this exercise's form rules, so it checks range, pace and control.",
  'MyFit इस एक्सरसाइज़ के फ़ॉर्म नियम नहीं जानता, इसलिए रेंज, रफ़्तार और कंट्रोल जाँचता है।',
);
