import 'dart:math' as math;
import 'dart:ui';

import 'package:myfit_tracker/features/form_coach/engine/pose.dart';

/// Picture size used by the test poses.
const poseImageSize = Size(1080, 1400);

/// About 30 frames a second.
const poseFrameGap = Duration(milliseconds: 33);

double _rad(double deg) => deg * math.pi / 180;

/// A stick figure seen side-on, facing +x. Angles in degrees:
/// [shin] forward lean of the shin, [thigh] thigh tilt backwards from
/// upright (90 = level), [torso] forward lean, [upperArm] forward swing from
/// hanging, [forearm] forearm angle forward from pointing down.
Map<Joint, Landmark> sideBody({
  double shin = 5,
  double thigh = 0,
  double torso = 5,
  double upperArm = 0,
  double forearm = 0,
  double heelLift = 0,
  BodySide nearSide = BodySide.left,
}) {
  const ankle = Offset(500, 1000);
  final knee = ankle + Offset(math.sin(_rad(shin)) * 200, -math.cos(_rad(shin)) * 200);
  final hip = knee + Offset(-math.sin(_rad(thigh)) * 220, -math.cos(_rad(thigh)) * 220);
  final shoulder = hip + Offset(math.sin(_rad(torso)) * 250, -math.cos(_rad(torso)) * 250);
  final ear = shoulder + Offset(math.sin(_rad(torso)) * 70, -math.cos(_rad(torso)) * 70);
  final elbow = shoulder + Offset(math.sin(_rad(upperArm)) * 150, math.cos(_rad(upperArm)) * 150);
  final wrist = elbow + Offset(math.sin(_rad(forearm)) * 140, math.cos(_rad(forearm)) * 140);
  return _bothSides(
    {
      JointRole.ankle: ankle,
      JointRole.knee: knee,
      JointRole.hip: hip,
      JointRole.shoulder: shoulder,
      JointRole.ear: ear,
      JointRole.elbow: elbow,
      JointRole.wrist: wrist,
      JointRole.heel: ankle + Offset(-25, 15 - heelLift),
      JointRole.toe: ankle + const Offset(60, 15),
    },
    nose: ear + const Offset(25, 5),
    nearSide: nearSide,
  );
}

/// Left side towards the camera, right side nearly behind it. Like ML Kit,
/// both sides are reported as in the picture; only depth ([Landmark.z])
/// tells them apart. [nearSide] picks which side faces the camera.
Map<Joint, Landmark> _bothSides(
  Map<JointRole, Offset> near, {
  required Offset nose,
  double farShift = 4,
  BodySide nearSide = BodySide.left,
}) {
  final nearJoints = nearSide == BodySide.left ? SideJoints.left : SideJoints.right;
  return {
    Joint.nose: Landmark(nose.dx, nose.dy, z: -40, likelihood: 0.95),
    for (final e in near.entries) ...{
      nearJoints.role(e.key): Landmark(e.value.dx, e.value.dy, z: -30, likelihood: 0.95),
      nearJoints.other.role(e.key): Landmark(e.value.dx + farShift, e.value.dy, z: 30, likelihood: 0.95),
    },
  };
}

/// A push-up / plank seen side-on with the head towards +x.
Map<Joint, Landmark> plankBody({double hipDrop = 0, double elbowBend = 0}) {
  final shoulder = const Offset(850, 880);
  final elbow = shoulder + Offset(-math.sin(_rad(elbowBend)) * 80, 80);
  return _bothSides({
    JointRole.ankle: const Offset(200, 900),
    JointRole.heel: const Offset(185, 890),
    JointRole.toe: const Offset(215, 915),
    JointRole.knee: const Offset(400, 895),
    JointRole.hip: Offset(600, 888 + hipDrop),
    JointRole.shoulder: shoulder,
    JointRole.ear: const Offset(920, 870),
    JointRole.elbow: elbow,
    JointRole.wrist: const Offset(850, 1040),
  }, nose: const Offset(945, 880));
}

/// Facing the phone. [drop] lowers the hips (squat), [cave] pulls the knees
/// in from the hip–ankle line (negative pushes them out), [stance] widens the
/// feet.
Map<Joint, Landmark> frontBody({double drop = 0, double cave = 0, double stance = 0}) {
  Map<Joint, Landmark> side(SideJoints s, double dir) {
    const hipX = 60.0;
    final ankleX = 80 + stance, hipY = 650 + drop, kneeY = 850 + drop * 0.3;
    final along = (kneeY - hipY) / (1050 - hipY);
    final kneeX = hipX + (ankleX - hipX) * along - cave;
    return {
      s.ear: Landmark(540 + dir * 40, 300),
      s.shoulder: Landmark(540 + dir * 100, 400),
      s.elbow: Landmark(540 + dir * 120, 520),
      s.wrist: Landmark(540 + dir * 130, 630),
      s.hip: Landmark(540 + dir * hipX, hipY),
      s.knee: Landmark(540 + dir * kneeX, kneeY),
      s.ankle: Landmark(540 + dir * ankleX, 1050),
      s.heel: Landmark(540 + dir * ankleX, 1065),
      s.toe: Landmark(540 + dir * (ankleX + 5), 1080),
    };
  }

  return {...side(SideJoints.left, 1), ...side(SideJoints.right, -1), Joint.nose: const Landmark(540, 310)};
}

double lerp(double a, double b, double f) => a + (b - a) * f;
