import 'package:flutter/material.dart';

import '../engine/pose.dart';
import '../engine/pose_view.dart';

/// Draws the body as joints joined by lines over the camera picture. Joints
/// the coach is talking about, and the lines touching them, are drawn in the
/// fault colour.
class SkeletonPainter extends CustomPainter {
  SkeletonPainter({
    required this.pose,
    required this.faultJoints,
    required this.mirrored,
    required this.good,
    required this.fault,
  });

  /// In picture coordinates; the painter is the same size as the picture.
  final PoseView? pose;
  final Set<Joint> faultJoints;
  final bool mirrored;
  final Color good;
  final Color fault;

  static const bones = [
    (Joint.leftShoulder, Joint.rightShoulder),
    (Joint.leftShoulder, Joint.leftElbow),
    (Joint.leftElbow, Joint.leftWrist),
    (Joint.rightShoulder, Joint.rightElbow),
    (Joint.rightElbow, Joint.rightWrist),
    (Joint.leftShoulder, Joint.leftHip),
    (Joint.rightShoulder, Joint.rightHip),
    (Joint.leftHip, Joint.rightHip),
    (Joint.leftHip, Joint.leftKnee),
    (Joint.leftKnee, Joint.leftAnkle),
    (Joint.rightHip, Joint.rightKnee),
    (Joint.rightKnee, Joint.rightAnkle),
    (Joint.leftAnkle, Joint.leftHeel),
    (Joint.leftHeel, Joint.leftToe),
    (Joint.leftAnkle, Joint.leftToe),
    (Joint.rightAnkle, Joint.rightHeel),
    (Joint.rightHeel, Joint.rightToe),
    (Joint.rightAnkle, Joint.rightToe),
    (Joint.leftEar, Joint.nose),
    (Joint.rightEar, Joint.nose),
  ];

  static const _minLikelihood = 0.5;

  @override
  void paint(Canvas canvas, Size size) {
    final p = pose;
    if (p == null) return;
    Offset at(Joint j) {
      final o = p[j];
      return mirrored ? Offset(size.width - o.dx, o.dy) : o;
    }

    bool seen(Joint j) => p.likelihood(j) >= _minLikelihood;
    // Line widths follow the picture size, which is scaled to the screen.
    final unit = size.shortestSide / 100;

    final line = Paint()
      ..strokeWidth = unit * 0.9
      ..strokeCap = StrokeCap.round;
    for (final (a, b) in bones) {
      if (!seen(a) || !seen(b)) continue;
      final bad = faultJoints.contains(a) || faultJoints.contains(b);
      final confidence = ((p.likelihood(a) + p.likelihood(b)) / 2).clamp(0.5, 1.0);
      line
        ..color = (bad ? fault : good).withValues(alpha: bad ? 1 : confidence)
        ..strokeWidth = unit * (bad ? 1.3 : 0.9);
      canvas.drawLine(at(a), at(b), line);
    }

    final dot = Paint();
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = unit * 0.5;
    for (final j in Joint.values) {
      if (!seen(j)) continue;
      final c = at(j);
      if (faultJoints.contains(j)) {
        canvas.drawCircle(c, unit * 4.2, dot..color = fault.withValues(alpha: 0.25));
        canvas.drawCircle(c, unit * 4.2, ring..color = fault);
        canvas.drawCircle(c, unit * 1.8, dot..color = fault);
      } else {
        canvas.drawCircle(c, unit * 1.3, dot..color = Colors.white);
        canvas.drawCircle(c, unit * 0.9, dot..color = good);
      }
    }
  }

  @override
  bool shouldRepaint(SkeletonPainter old) =>
      old.pose != pose || old.faultJoints != faultJoints || old.mirrored != mirrored || old.good != good;
}
