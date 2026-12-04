import 'dart:ui' show Offset, Size;

import 'package:flutter/foundation.dart';

/// Body points the form coach uses. Left and right are the person's own
/// left and right, whichever way they face the camera.
enum Joint {
  nose,
  leftEar,
  rightEar,
  leftShoulder,
  rightShoulder,
  leftElbow,
  rightElbow,
  leftWrist,
  rightWrist,
  leftHip,
  rightHip,
  leftKnee,
  rightKnee,
  leftAnkle,
  rightAnkle,
  leftHeel,
  rightHeel,
  leftToe,
  rightToe,
}

/// A body point without its side, used to say which points an exercise needs.
enum JointRole { ear, shoulder, elbow, wrist, hip, knee, ankle, heel, toe }

enum BodySide { left, right }

/// The joints of one side of the body.
@immutable
class SideJoints {
  const SideJoints._(
    this.side, {
    required this.ear,
    required this.shoulder,
    required this.elbow,
    required this.wrist,
    required this.hip,
    required this.knee,
    required this.ankle,
    required this.heel,
    required this.toe,
  });

  final BodySide side;
  final Joint ear;
  final Joint shoulder;
  final Joint elbow;
  final Joint wrist;
  final Joint hip;
  final Joint knee;
  final Joint ankle;
  final Joint heel;
  final Joint toe;

  static const left = SideJoints._(
    BodySide.left,
    ear: Joint.leftEar,
    shoulder: Joint.leftShoulder,
    elbow: Joint.leftElbow,
    wrist: Joint.leftWrist,
    hip: Joint.leftHip,
    knee: Joint.leftKnee,
    ankle: Joint.leftAnkle,
    heel: Joint.leftHeel,
    toe: Joint.leftToe,
  );

  static const right = SideJoints._(
    BodySide.right,
    ear: Joint.rightEar,
    shoulder: Joint.rightShoulder,
    elbow: Joint.rightElbow,
    wrist: Joint.rightWrist,
    hip: Joint.rightHip,
    knee: Joint.rightKnee,
    ankle: Joint.rightAnkle,
    heel: Joint.rightHeel,
    toe: Joint.rightToe,
  );

  static const both = [left, right];

  SideJoints get other => side == BodySide.left ? right : left;

  Joint role(JointRole r) => switch (r) {
    JointRole.ear => ear,
    JointRole.shoulder => shoulder,
    JointRole.elbow => elbow,
    JointRole.wrist => wrist,
    JointRole.hip => hip,
    JointRole.knee => knee,
    JointRole.ankle => ankle,
    JointRole.heel => heel,
    JointRole.toe => toe,
  };
}

/// One detected body point, in image pixels (y grows downwards).
@immutable
class Landmark {
  const Landmark(this.x, this.y, {this.z = 0, this.likelihood = 1});
  final double x;
  final double y;

  /// Depth on roughly the same scale as x, centred on the hips: smaller is
  /// nearer the camera.
  final double z;

  /// 0–1: how sure the detector is that this point is in the picture.
  final double likelihood;

  Offset get offset => Offset(x, y);
}

/// The body points found in one camera frame, already rotated upright.
@immutable
class PoseFrame {
  const PoseFrame({required this.landmarks, required this.imageSize, required this.time});
  final Map<Joint, Landmark> landmarks;
  final Size imageSize;

  /// When the frame was captured, from any fixed starting point.
  final Duration time;
}

/// Where the phone sees the person from.
enum CameraView { side, front }
