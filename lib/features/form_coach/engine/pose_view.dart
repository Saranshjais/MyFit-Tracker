import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'pose.dart';

/// Measurements of the person taken while they stand still at the start, for
/// checks that compare against their own normal position (shrugging, heels).
class Baseline {
  Baseline({this.neck, this.footTilt, this.shoulderTurn});

  /// Ear-to-shoulder height in torso lengths (front view).
  final double? neck;

  /// Heel-to-toe tilt in degrees, heel up positive (side view).
  final double? footTilt;

  /// Shoulder width in torso lengths (side view; grows when the torso twists).
  final double? shoulderTurn;
}

/// Geometry on one pose. All distances are in torso lengths so they don't
/// depend on how far the person is from the phone.
class PoseView {
  PoseView(this.frame, {Baseline? baseline, this.view, this.nearSide}) : baseline = baseline ?? Baseline();

  /// The near side chosen by the analyzer, or null to work it out from this
  /// frame alone.
  final BodySide? nearSide;

  final PoseFrame frame;
  final Baseline baseline;

  /// How the phone sees the person, once known.
  final CameraView? view;

  bool get isFront => view == CameraView.front;

  /// [f] averaged over both sides when facing the phone; the near side when
  /// side-on.
  double sides(double Function(SideJoints s) f) => isFront ? (f(SideJoints.left) + f(SideJoints.right)) / 2 : f(near);

  Map<Joint, Landmark> get landmarks => frame.landmarks;

  Offset operator [](Joint j) => frame.landmarks[j]?.offset ?? Offset.zero;

  double likelihood(Joint j) => frame.landmarks[j]?.likelihood ?? 0;

  /// The point is detected with confidence and lies inside the picture.
  bool sees(Joint j, {double minLikelihood = 0.5}) {
    final l = frame.landmarks[j];
    if (l == null || l.likelihood < minLikelihood) return false;
    final w = frame.imageSize.width, h = frame.imageSize.height;
    final mx = w * 0.01, my = h * 0.01;
    return l.x >= -mx && l.x <= w + mx && l.y >= -my && l.y <= h + my;
  }

  // ---------------------------------------------------------------------------
  // Which side faces the camera, and which way the person faces.

  /// The side of the body nearer the camera. The analyzer holds this steady
  /// between frames; on its own a pose uses [naturalNear].
  late final SideJoints near = switch (nearSide) {
    BodySide.left => SideJoints.left,
    BodySide.right => SideJoints.right,
    null => naturalNear,
  };

  /// The side that looks nearer in this frame alone: by depth when the
  /// detector gives a clear difference, otherwise by which side it is more
  /// sure of.
  late final SideJoints naturalNear = () {
    double sum(SideJoints s, double Function(Joint j) f) =>
        [s.shoulder, s.hip, s.knee, s.ankle].fold(0.0, (total, j) => total + f(j));
    double z(Joint j) => frame.landmarks[j]?.z ?? 0;
    final depthGap = (sum(SideJoints.left, z) - sum(SideJoints.right, z)) / 4;
    if (depthGap.abs() > torsoLength * 0.05) return depthGap < 0 ? SideJoints.left : SideJoints.right;
    return sum(SideJoints.left, likelihood) >= sum(SideJoints.right, likelihood) ? SideJoints.left : SideJoints.right;
  }();

  SideJoints get far => near.other;

  /// +1 when the person faces towards +x in the image, −1 towards −x. Read
  /// from the nose relative to the ears, or the toes relative to the heels.
  late final double facing = () {
    final ears = mid(Joint.leftEar, Joint.rightEar);
    final noseAhead = this[Joint.nose].dx - ears.dx;
    if (frame.landmarks.containsKey(Joint.nose) && noseAhead.abs() > torsoLength * 0.04) {
      return noseAhead.sign;
    }
    final toes = this[near.toe].dx - this[near.heel].dx;
    if (toes.abs() > 1) return toes.sign;
    return 1.0;
  }();

  // ---------------------------------------------------------------------------
  // Sizes

  Offset mid(Joint a, Joint b) => (this[a] + this[b]) / 2;
  Offset get midShoulder => mid(Joint.leftShoulder, Joint.rightShoulder);
  Offset get midHip => mid(Joint.leftHip, Joint.rightHip);
  Offset get midKnee => mid(Joint.leftKnee, Joint.rightKnee);
  Offset get midAnkle => mid(Joint.leftAnkle, Joint.rightAnkle);
  Offset get midWrist => mid(Joint.leftWrist, Joint.rightWrist);

  /// Shoulder-centre to hip-centre distance in pixels (never below 1).
  late final double torsoLength = math.max(1, (midShoulder - midHip).distance);

  double dist(Joint a, Joint b) => (this[a] - this[b]).distance / torsoLength;

  /// Shoulder width in torso lengths: about 0.7–0.9 facing the camera, near 0
  /// side-on.
  double get shoulderWidth => dist(Joint.leftShoulder, Joint.rightShoulder);

  // ---------------------------------------------------------------------------
  // Angles (degrees)

  /// Inner angle at [b] between [a] and [c]: 180 = straight.
  double angle(Joint a, Joint b, Joint c) => angleBetween(this[a], this[b], this[c]);

  static double angleBetween(Offset a, Offset b, Offset c) {
    final v1 = a - b, v2 = c - b;
    final m = v1.distance * v2.distance;
    if (m == 0) return 180;
    final cos = ((v1.dx * v2.dx + v1.dy * v2.dy) / m).clamp(-1.0, 1.0);
    return math.acos(cos) * 180 / math.pi;
  }

  /// Angle of the line [from]→[to] away from pointing straight down (0 =
  /// [to] directly below [from], 90 = level, 180 = straight up).
  double fromDown(Joint from, Joint to) {
    final v = this[to] - this[from];
    if (v.distance == 0) return 0;
    return math.acos((v.dy / v.distance).clamp(-1.0, 1.0)) * 180 / math.pi;
  }

  /// Angle of the line [from]→[to] away from pointing straight up.
  double fromUp(Joint from, Joint to) => 180 - fromDown(from, to);

  /// How far the line between two points is tilted from level (0–90).
  double fromLevel(Joint a, Joint b) {
    final v = this[b] - this[a];
    if (v.distance == 0) return 0;
    return math.asin((v.dy.abs() / v.distance).clamp(0.0, 1.0)) * 180 / math.pi;
  }

  /// Forward lean of the torso from upright in degrees, measured on the near
  /// side: positive = shoulders ahead of hips (in the facing direction),
  /// negative = leaning back.
  double get torsoLean => leanOf(near.hip, near.shoulder);

  /// Lean of the line [base]→[top] from upright, positive towards the facing
  /// direction.
  double leanOf(Joint base, Joint top) {
    final v = this[top] - this[base];
    return math.atan2(facing * v.dx, -v.dy) * 180 / math.pi;
  }

  // ---------------------------------------------------------------------------
  // Positions (torso lengths)

  /// How far [j] lies below the straight line through [a] and [b] (towards
  /// the bottom of the picture). Negative when above the line.
  double belowLine(Joint j, Joint a, Joint b) => belowLineOf(this[j], this[a], this[b]);

  double belowLineOf(Offset p, Offset pa, Offset pb) {
    final v = pb - pa, w = p - pa;
    final len = v.distance;
    if (len == 0) return 0;
    final cross = (v.dx * w.dy - v.dy * w.dx) / len;
    return (v.dx < 0 ? -cross : cross) / torsoLength;
  }

  /// How far [j] is ahead of [ref] in the direction the person faces.
  double ahead(Joint j, Joint ref) => facing * (this[j].dx - this[ref].dx) / torsoLength;

  /// How far [j] is above [ref] on screen.
  double above(Joint j, Joint ref) => (this[ref].dy - this[j].dy) / torsoLength;

  /// Horizontal distance between two points.
  double across(Joint a, Joint b) => (this[a].dx - this[b].dx).abs() / torsoLength;

  /// Horizontal distance between two points compared with the distance
  /// between the shoulders (front view: 1 = as wide as the shoulders).
  double spread(Joint a, Joint b) =>
      (this[a].dx - this[b].dx).abs() / math.max(1, (this[Joint.leftShoulder].dx - this[Joint.rightShoulder].dx).abs());

  /// Ear height above the shoulder, averaged over both sides (front view).
  double get neck => (above(Joint.leftEar, Joint.leftShoulder) + above(Joint.rightEar, Joint.rightShoulder)) / 2;

  /// Heel lift on the near side: positive when the heel is higher than the toe.
  double get footTilt {
    final v = this[near.toe] - this[near.heel];
    if (v.distance == 0) return 0;
    return math.atan2(v.dy, v.dx.abs()) * 180 / math.pi;
  }

  // Common joint angles on the near side.
  double elbowAngle([SideJoints? s]) {
    s ??= near;
    return angle(s.shoulder, s.elbow, s.wrist);
  }

  double kneeAngle([SideJoints? s]) {
    s ??= near;
    return angle(s.hip, s.knee, s.ankle);
  }

  double hipAngle([SideJoints? s]) {
    s ??= near;
    return angle(s.shoulder, s.hip, s.knee);
  }

  /// Arm raised away from the body: 0 = hanging down, 90 = level, 180 = overhead.
  double armRaise([SideJoints? s]) {
    s ??= near;
    return angle(s.hip, s.shoulder, s.elbow);
  }
}
